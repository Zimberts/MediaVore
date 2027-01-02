import 'dart:convert';

import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/app_language.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/l10n/locale_service.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_planner.dart';
import 'package:mediavore/core/services/release_notifications/release_notifier.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the device's pending release notifications in sync with the app's
/// tracked releases and with the user's settings.
///
/// Resyncs are serialized: concurrent callers (the debounced item watcher, the
/// settings toggle, the startup warm-up, the daily background sync) share a
/// single queue and cannot interleave.
class ReleaseNotificationService {
  /// SharedPreferences key of the settings switch (defaults ON).
  static const String releaseNotificationsKey = 'releaseNotifications';

  /// SharedPreferences key of the delivery-history map (`key → fireAtMillis`).
  static const String historyKey = 'releaseNotificationHistory';

  /// SharedPreferences flag set once the user has been asked for the
  /// notification permission (bell path); the ask is never repeated.
  static const String permissionAskedKey = 'releaseNotificationPermissionAsked';

  /// History entries whose fire time is older than this are forgotten.
  static const Duration historyRetention = Duration(days: 30);

  final ReleaseNotifier _notifier;
  final SharedPreferences _prefs;
  final LocaleService? _localeService;
  final Future<List<NotifiedItem>> Function() _notifiedItemsLoader;
  final ReleaseNotificationPlanner _planner;
  final DateTime Function() _now;

  /// Queues pending [resync] calls so they run one after another.
  Future<void> _queue = Future<void>.value();

  ReleaseNotificationService({
    required ReleaseNotifier notifier,
    required SharedPreferences prefs,
    required Future<List<NotifiedItem>> Function() notifiedItemsLoader,
    LocaleService? localeService,
    int Function(int tmdbId)? earlyReleaseDays,
    DateTime Function()? now,
  }) : _notifier = notifier,
       _prefs = prefs,
       _localeService = localeService,
       _notifiedItemsLoader = notifiedItemsLoader,
       _planner = ReleaseNotificationPlanner(
         earlyReleaseDays: earlyReleaseDays,
       ),
       _now = now ?? DateTime.now;

  /// Initializes the backend and wires [onTap], called when the user taps a
  /// notification. Safe to call again (idempotent).
  Future<void> initialize({Future<void> Function(String payload)? onTap}) =>
      _notifier.initialize(onTap: onTap);

  /// Current permission status; `null` when the platform cannot answer.
  Future<bool?> permissionStatus() async {
    await _notifier.initialize();
    return _notifier.permissionStatus();
  }

  /// Whether the app already asked for the permission (bell, watchlist add or
  /// Settings switch). Until then a "not allowed" status only means "never
  /// asked", not "refused".
  bool get permissionAsked => _prefs.getBool(permissionAskedKey) ?? false;

  /// Asks the platform for permission; returns the resulting status.
  Future<bool?> requestPermission() async {
    await _notifier.initialize();
    await _prefs.setBool(permissionAskedKey, true);
    return _notifier.requestPermission();
  }

  /// Asks the platform for permission only the first time ever, and only when
  /// the release setting is on (bell and watchlist paths: never nag again).
  /// Later calls just report the current status.
  ///
  /// The Settings switch uses [requestPermission] instead, which always asks
  /// on an explicit turn-on.
  Future<bool?> requestPermissionOnce() async {
    await _notifier.initialize();
    final enabled = _prefs.getBool(releaseNotificationsKey) ?? true;
    if (!enabled || permissionAsked) return _notifier.permissionStatus();
    return requestPermission();
  }

  /// The payload that launched the app, consumed once (cold-start routing).
  Future<String?> consumeLaunchPayload() => _notifier.consumeLaunchPayload();

  /// Reconciles the platform's pending notifications with the current plan.
  ///
  ///  * setting off → cancel everything;
  ///  * otherwise schedule new reminders, update changed ones, cancel the ones
  ///    gone from the plan, show the today-after-9 exceptions once, and persist
  ///    the delivery history (pruned past [historyRetention]).
  Future<void> resync() {
    final run = _queue.then((_) => _resync());
    // A failed run must not wedge the queue for later callers.
    _queue = run.catchError((Object _) {});
    return run;
  }

  Future<void> _resync() async {
    await _notifier.initialize();

    if (!(_prefs.getBool(releaseNotificationsKey) ?? true)) {
      await _notifier.cancelAll();
      // The cancelled reminders were never delivered: forget them, or turning
      // the setting back on after their fire time would count them as shown
      // and the today-after-9 exception would never announce them.
      final history = _readHistory();
      final nowMillis = _now().millisecondsSinceEpoch;
      final before = history.length;
      history.removeWhere((_, fireAt) => fireAt > nowMillis);
      if (history.length != before) {
        await _prefs.setString(historyKey, jsonEncode(history));
      }
      return;
    }

    final items = await _notifiedItemsLoader();
    final history = _readHistory();
    final current = _now();
    final deliveredKeys = <String>{
      for (final entry in history.entries)
        if (entry.value <= current.millisecondsSinceEpoch) entry.key,
    };
    final plan = _planner.buildPlan(
      items: items,
      now: current,
      deliveredKeys: deliveredKeys,
    );
    // Releases due today: a still-pending notification of one of them is left
    // alone even after its 09:00 fire time passed (an inexact Android alarm
    // may deliver it late).
    final todayKeys = _planner.keysDueToday(items: items, now: current);

    final pending = await _notifier.pending();
    final pendingById = <int, String>{
      for (final request in pending) request.id: request.payload,
    };

    final plannedIds = <int>{};
    final nextHistory = Map<String, int>.from(history);

    for (final entry in plan.upcoming) {
      plannedIds.add(entry.id);
      nextHistory[entry.key] = entry.fireAt.millisecondsSinceEpoch;
      // Payload embeds the fire time: an unchanged one is left untouched,
      // a moved release replaces the pending notification.
      if (pendingById[entry.id] == entry.payload) continue;
      if (pendingById.containsKey(entry.id)) {
        await _notifier.cancel(entry.id);
      }
      await _notifier.schedule(_toNotification(entry));
    }

    for (final id in pendingById.keys) {
      if (plannedIds.contains(id)) continue;
      final key = _releaseKeyFromPayload(pendingById[id]);
      if (key != null && todayKeys.contains(key)) {
        // The item is still tracked, its release day is today and the pending
        // notification still carries its current key: let it fire instead of
        // cancelling the reminder the user is waiting for.
        plannedIds.add(id);
        continue;
      }
      await _notifier.cancel(id);
    }

    for (final entry in plan.immediate) {
      plannedIds.add(entry.id);
      nextHistory[entry.key] = entry.fireAt.millisecondsSinceEpoch;
      await _notifier.showNow(_toNotification(entry));
    }

    _prune(nextHistory, current);
    await _prefs.setString(historyKey, jsonEncode(nextHistory));
  }

  /// The `key` field of a release-notification [payload], or `null` when the
  /// payload has none (legacy payloads, foreign notifications).
  String? _releaseKeyFromPayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    final key = decoded['key'];
    return key is String ? key : null;
  }

  Map<String, int> _readHistory() {
    final raw = _prefs.getString(historyKey);
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, int>{};
      final history = <String, int>{};
      decoded.forEach((key, value) {
        if (key is String && value is num) {
          history[key] = value.toInt();
        }
      });
      return history;
    } catch (_) {
      return <String, int>{};
    }
  }

  void _prune(Map<String, int> history, DateTime now) {
    final cutoff = now.millisecondsSinceEpoch - historyRetention.inMilliseconds;
    history.removeWhere((_, fireAt) => fireAt < cutoff);
  }

  ReleaseNotification _toNotification(ReleaseNotificationPlanEntry entry) {
    final l10n = lookupAppLocalizations(
      (_localeService?.current ?? fallbackAppLanguage).locale,
    );
    final isEpisode =
        entry.mediaType == MediaType.tv &&
        (entry.seasonNumber != null || entry.episodeNumber != null);
    return ReleaseNotification(
      id: entry.id,
      title: entry.title,
      body: isEpisode
          ? l10n.releaseNotificationNewEpisode(
              entry.seasonNumber ?? 0,
              entry.episodeNumber ?? 0,
            )
          : l10n.releaseNotificationNewMovie,
      payload: entry.payload,
      fireAt: entry.fireAt,
      channelName: l10n.releaseNotificationChannelName,
    );
  }
}

import 'dart:convert';

import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:timezone/timezone.dart' as tz;

/// One release reminder to schedule (or, for the today-after-9 exception, to
/// display right away).
class ReleaseNotificationPlanEntry {
  /// Stable 31-bit id derived from `"<type>:<tmdbId>"` — see
  /// [ReleaseNotificationPlanner._notificationId].
  final int id;

  /// History key of this release: `"<type>:<tmdbId>:<S>x<E>:<yyyy-mm-dd>"`
  /// (`<S>x<E>` empty for movies). Persisted in the delivery-history map so a
  /// release is never announced twice.
  final String key;

  /// JSON payload of the notification
  /// (`{"id":…,"type":"movie|tv","at":…,"key":…,"title":…,"posterPath":…}`),
  /// tapped to open the item.
  final String payload;

  /// When the notification fires, in the planner's timezone.
  final DateTime fireAt;

  /// True for the release-day-after-9 exception: the reminder is past its
  /// 09:00 slot, so it is shown immediately (once, by the service).
  final bool showImmediately;

  /// Display data.
  final String title;
  final MediaType mediaType;
  final int? seasonNumber;
  final int? episodeNumber;

  const ReleaseNotificationPlanEntry({
    required this.id,
    required this.key,
    required this.payload,
    required this.fireAt,
    required this.showImmediately,
    required this.title,
    required this.mediaType,
    this.seasonNumber,
    this.episodeNumber,
  });
}

/// The outcome of [ReleaseNotificationPlanner.buildPlan].
class ReleaseNotificationPlan {
  /// Reminders whose fire time is still to come, soonest first, capped at
  /// [ReleaseNotificationPlanner.maxNotifications].
  final List<ReleaseNotificationPlanEntry> upcoming;

  /// Today-after-9 exceptions to show right away, capped at
  /// [ReleaseNotificationPlanner.maxNotifications].
  final List<ReleaseNotificationPlanEntry> immediate;

  const ReleaseNotificationPlan({
    required this.upcoming,
    required this.immediate,
  });

  static const ReleaseNotificationPlan empty = ReleaseNotificationPlan(
    upcoming: [],
    immediate: [],
  );
}

/// Decides, per tracked release, whether to schedule a local notification at
/// 09:00 on the release day — or, when that slot already passed today, to show
/// it at once.
///
/// Pure and deterministic: every decision flows from its inputs ([now],
/// [location], the set of keys already in the delivery history and
/// [earlyReleaseDays]), so the DST and cap rules are unit-testable.
class ReleaseNotificationPlanner {
  /// Local hour of release-day reminders.
  static const int releaseNotificationHour = 9;

  /// Upper bound on how many notifications a single plan produces.
  static const int maxNotifications = 50;

  /// FNV-1a 32-bit offset basis and prime.
  static const int _fnvOffsetBasis = 0x811c9dc5;
  static const int _fnvPrime = 0x01000193;

  /// Per-series hook for the number of days a TV reminder fires *before* the
  /// release date; `null` zero. Movies always fire on the release day itself.
  final int Function(int tmdbId)? earlyReleaseDays;

  const ReleaseNotificationPlanner({this.earlyReleaseDays});

  /// Builds the plan for [items] against the wall clock [now] (defaults to
  /// `DateTime.now()`) in [location] (defaults to the device [`tz.local`]).
  ///
  /// [deliveredKeys] is the set of history keys already recorded with a fire
  /// time in the past: those releases must never fire again.
  ///
  /// Rules, per item:
  ///  * skip a manual item (`tmdbId < 0`) or one without a
  ///    [NotifiedItem.releaseDate];
  ///  * fire at 09:00 local on the release day (TV: [earlyReleaseDays] days
  ///    earlier);
  ///  * a release day already over is dropped;
  ///  * only fire times strictly after [now] are scheduled;
  ///  * when the fire day is today but the 09:00 slot already passed, and the
  ///    release was never delivered before, show it immediately ([immediate]);
  ///  * at most [maxNotifications] soonest reminders in each bucket.
  ReleaseNotificationPlan buildPlan({
    required List<NotifiedItem> items,
    DateTime? now,
    tz.Location? location,
    Set<String> deliveredKeys = const {},
  }) {
    final current = now ?? DateTime.now();
    final zone = location ?? tz.local;
    final upcoming = <ReleaseNotificationPlanEntry>[];
    final immediate = <ReleaseNotificationPlanEntry>[];

    final nowInZone = tz.TZDateTime.from(current, zone);
    final today = DateTime(nowInZone.year, nowInZone.month, nowInZone.day);

    for (final item in items) {
      final releaseDate = item.releaseDate;
      if (releaseDate == null || item.tmdbId < 0) continue;

      final fireDay = _fireDay(item, releaseDate);

      // A release day already over is never announced.
      if (fireDay.isBefore(today)) continue;

      final fireAt = tz.TZDateTime(
        zone,
        fireDay.year,
        fireDay.month,
        fireDay.day,
        releaseNotificationHour,
      );

      final key = _releaseKey(item, releaseDate);
      final payload = jsonEncode({
        'id': item.tmdbId,
        'type': item.type.name,
        'at': fireAt.millisecondsSinceEpoch,
        'key': key,
        'title': item.title,
        'posterPath': item.posterPath,
      });
      final id = _notificationId('${item.type.name}:${item.tmdbId}');

      if (fireAt.isAfter(current)) {
        upcoming.add(
          ReleaseNotificationPlanEntry(
            id: id,
            key: key,
            payload: payload,
            fireAt: fireAt,
            showImmediately: false,
            title: item.title,
            mediaType: item.type,
            seasonNumber: item.seasonNumber,
            episodeNumber: item.episodeNumber,
          ),
        );
      } else if (fireDay == today && !deliveredKeys.contains(key)) {
        // The 09:00 slot is gone but the release is today: announce it once,
        // right now, unless this exact release was already delivered.
        immediate.add(
          ReleaseNotificationPlanEntry(
            id: id,
            key: key,
            payload: payload,
            fireAt: current,
            showImmediately: true,
            title: item.title,
            mediaType: item.type,
            seasonNumber: item.seasonNumber,
            episodeNumber: item.episodeNumber,
          ),
        );
      }
    }

    upcoming.sort((a, b) => a.fireAt.compareTo(b.fireAt));
    immediate.sort((a, b) => a.fireAt.compareTo(b.fireAt));
    return ReleaseNotificationPlan(
      upcoming: upcoming.take(maxNotifications).toList(),
      immediate: immediate.take(maxNotifications).toList(),
    );
  }

  /// Keys of releases whose fire day is the local calendar day of [now] —
  /// that is, releases that are "due" today.
  ///
  /// The service uses this to keep a still-pending notification of a today
  /// release alive across resyncs: with an inexact Android alarm the 09:00
  /// notification may still be pending at 09:05, and must not be cancelled
  /// just because its fire time is no longer in the future.
  Set<String> keysDueToday({
    required List<NotifiedItem> items,
    DateTime? now,
    tz.Location? location,
  }) {
    final current = now ?? DateTime.now();
    final zone = location ?? tz.local;
    final nowInZone = tz.TZDateTime.from(current, zone);
    final today = DateTime(nowInZone.year, nowInZone.month, nowInZone.day);
    final keys = <String>{};

    for (final item in items) {
      final releaseDate = item.releaseDate;
      if (releaseDate == null || item.tmdbId < 0) continue;
      final fireDay = _fireDay(item, releaseDate);
      if (fireDay == today) keys.add(_releaseKey(item, releaseDate));
    }
    return keys;
  }

  /// Calendar day the reminder of [item] fires on: the day stored on the item
  /// (TMDB sends a date, not an instant), moved [earlyReleaseDays] days earlier
  /// for a series. Day arithmetic goes through the constructor, not a
  /// `Duration`, so a DST change in between never shifts it by an hour into
  /// the wrong day.
  DateTime _fireDay(NotifiedItem item, DateTime releaseDate) {
    final earlyDays = item.type == MediaType.tv
        ? (earlyReleaseDays?.call(item.tmdbId) ?? 0)
        : 0;
    return DateTime(
      releaseDate.year,
      releaseDate.month,
      releaseDate.day - earlyDays,
    );
  }

  /// Stable 31-bit FNV-1a hash of [seed], always positive so it fits the
  /// platform notification ids.
  static int _notificationId(String seed) {
    var hash = _fnvOffsetBasis;
    for (final byte in utf8.encode(seed)) {
      hash ^= byte;
      hash = (hash * _fnvPrime) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }

  /// `"<type>:<tmdbId>:<S>x<E>:<yyyy-mm-dd>"` — `<S>x<E>` is empty for movies.
  static String _releaseKey(NotifiedItem item, DateTime releaseDate) {
    final yyyy = releaseDate.year.toString().padLeft(4, '0');
    final mm = releaseDate.month.toString().padLeft(2, '0');
    final dd = releaseDate.day.toString().padLeft(2, '0');
    final season = item.seasonNumber?.toString() ?? '';
    final episode = item.episodeNumber?.toString() ?? '';
    return '${item.type.name}:${item.tmdbId}:${season}x$episode:$yyyy-$mm-$dd';
  }
}

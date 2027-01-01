import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:mediavore/core/services/release_notifications/release_notifier.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// [ReleaseNotifier] backed by `flutter_local_notifications` + `timezone`.
///
/// Only ever constructed on Android/iOS (see the DI registration); on other
/// platforms the no-op notifier is used instead.
class FlutterLocalNotificationsNotifier implements ReleaseNotifier {
  /// Android channel id of release reminders (name is localized at schedule
  /// time via [ReleaseNotification.channelName]).
  static const String androidChannelId = 'releases';

  /// Status bar icon of the reminder (alpha-only vector drawable).
  static const String _icon = 'ic_stat_mediavore';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  Future<void> Function(String payload)? _onTap;
  String? _launchPayload;

  FlutterLocalNotificationsNotifier({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  @override
  Future<void> initialize({
    Future<void> Function(String payload)? onTap,
  }) async {
    // A provided [onTap] replaces the handler; an omitted one (lazy resyncs)
    // keeps the router configured at startup.
    _onTap = onTap ?? _onTap;
    if (_initialized) return;
    _initialized = true;

    await _setupTimeZone();

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings(_icon),
        iOS: DarwinInitializationSettings(),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) {
          unawaited(_onTap?.call(payload) ?? Future<void>.value());
        }
      },
    );

    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if ((launch?.didNotificationLaunchApp ?? false)) {
        _launchPayload = launch?.notificationResponse?.payload;
      }
    } catch (e, stackTrace) {
      debugPrint('Failed to read notification launch details: $e');
      debugPrint(stackTrace.toString());
    }
  }

  Future<void> _setupTimeZone() async {
    // The embedded tzdata (2026e) covers every IANA name the OS can return.
    tz.initializeTimeZones();
    try {
      final identifier = (await FlutterTimezone.getLocalTimezone()).identifier;
      tz.setLocalLocation(tz.getLocation(identifier));
    } catch (e) {
      // Fall back to UTC so scheduling never crashes on an unknown name.
      debugPrint('Could not resolve the local timezone, using UTC: $e');
      tz.setLocalLocation(tz.UTC);
    }
  }

  @override
  Future<bool?> permissionStatus() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        final status = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        return status?.isEnabled;
      default:
        return true;
    }
  }

  @override
  Future<bool?> requestPermission() async {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true);
      default:
        return true;
    }
  }

  @override
  Future<List<PendingReleaseNotification>> pending() async {
    final requests = await _plugin.pendingNotificationRequests();
    return [
      for (final request in requests)
        PendingReleaseNotification(
          id: request.id,
          payload: request.payload ?? '',
        ),
    ];
  }

  @override
  Future<void> schedule(ReleaseNotification notification) async {
    final scheduledDate = tz.TZDateTime.from(notification.fireAt, tz.local);
    if (scheduledDate.isBefore(DateTime.now())) return;
    await _plugin.zonedSchedule(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      scheduledDate: scheduledDate,
      notificationDetails: _details(notification.channelName),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: notification.payload,
    );
  }

  @override
  Future<void> showNow(ReleaseNotification notification) async {
    await _plugin.show(
      id: notification.id,
      title: notification.title,
      body: notification.body,
      notificationDetails: _details(notification.channelName),
      payload: notification.payload,
    );
  }

  NotificationDetails _details(String channelName) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        androidChannelId,
        channelName,
        channelDescription: channelName,
        // Default importance and priority (the plugin defaults): a release
        // reminder is not urgent.
        icon: _icon,
      ),
      iOS: const DarwinNotificationDetails(),
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<String?> consumeLaunchPayload() async {
    final payload = _launchPayload;
    _launchPayload = null;
    return payload;
  }
}

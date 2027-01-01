/// The data a notification displays, ready to hand to a [ReleaseNotifier].
class ReleaseNotification {
  final int id;
  final String title;
  final String body;

  /// Never empty: equals the plan entry's JSON payload (tap routing).
  final String payload;

  /// When the notification is scheduled to fire (ignored by [showNow]).
  final DateTime fireAt;

  /// Localized channel name shown under the notification (Android).
  final String channelName;

  const ReleaseNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
    required this.fireAt,
    required this.channelName,
  });
}

/// A notification currently pending on the platform.
class PendingReleaseNotification {
  final int id;

  /// The payload it was scheduled with; `''` when the platform has none.
  final String payload;

  const PendingReleaseNotification({required this.id, required this.payload});
}

/// Thin, swappable wrapper around the platform notification backend.
///
/// The production implementation talks to `flutter_local_notifications`; a
/// no-op implementation is used on web/desktop and in tests so the plugin is
/// never instantiated there.
abstract class ReleaseNotifier {
  /// Initializes the backend (timezone + plugin) and wires [onTap], called
  /// whenever the user taps one of our notifications. Idempotent.
  Future<void> initialize({Future<void> Function(String payload)? onTap});

  /// Whether the app may currently post notifications. `null` when the
  /// platform cannot answer.
  Future<bool?> permissionStatus();

  /// Asks the platform for permission; returns the resulting status.
  Future<bool?> requestPermission();

  /// The notifications currently scheduled on the platform.
  Future<List<PendingReleaseNotification>> pending();

  /// Schedules [notification] to fire at its [ReleaseNotification.fireAt].
  Future<void> schedule(ReleaseNotification notification);

  /// Shows [notification] immediately (today-after-9 exception).
  Future<void> showNow(ReleaseNotification notification);

  /// Cancels the notification with [id]. Safe when it does not exist.
  Future<void> cancel(int id);

  /// Cancels every pending notification of the app.
  Future<void> cancelAll();

  /// The payload that launched the app from a notification, once; `null` when
  /// the app was not launched that way or the call already happened.
  Future<String?> consumeLaunchPayload();
}

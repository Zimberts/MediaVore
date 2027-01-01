import 'package:mediavore/core/services/release_notifications/release_notifier.dart';

/// [ReleaseNotifier] that does nothing: used on web, desktop and in tests so
/// the `flutter_local_notifications` plugin is never instantiated there.
class NoOpReleaseNotifier implements ReleaseNotifier {
  @override
  Future<void> initialize({
    Future<void> Function(String payload)? onTap,
  }) async {}

  @override
  Future<bool?> permissionStatus() async => true;

  @override
  Future<bool?> requestPermission() async => true;

  @override
  Future<List<PendingReleaseNotification>> pending() async => const [];

  @override
  Future<void> schedule(ReleaseNotification notification) async {}

  @override
  Future<void> showNow(ReleaseNotification notification) async {}

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<String?> consumeLaunchPayload() async => null;
}

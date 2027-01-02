import 'package:flutter/foundation.dart';
import 'package:mediavore/core/di/locator_lookup.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_service.dart';

/// Asks for the notification permission the first time a user action starts
/// following a release (the detail-page bell, or a watchlist add that tracks
/// the release). Only ever called from such an action: never at startup and
/// never from an automatic refresh.
///
/// [ReleaseNotificationService.requestPermissionOnce] keeps the one-time flag,
/// so later calls do not ask again. No-op when the service is not registered
/// (bare widget tests); a platform failure is logged, never thrown.
Future<void> askReleasePermissionOnce() async {
  final service = locateOrNull<ReleaseNotificationService>();
  if (service == null) return;
  try {
    await service.requestPermissionOnce();
  } catch (e) {
    debugPrint('Release notification permission request failed: $e');
  }
}

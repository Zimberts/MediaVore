import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mediavore/core/di/locator_lookup.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_service.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/features/search/presentation/providers/search_provider.dart';
import 'package:provider/provider.dart';

class NotifyButton extends StatelessWidget {
  final MediaItem item;

  const NotifyButton({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final notifProvider = context.watch<NotificationProvider?>();
    final searchProvider = notifProvider == null
        ? context.watch<SearchProvider>()
        : null;
    final isNotified = notifProvider != null
        ? notifProvider.isNotified(item)
        : searchProvider!.isNotified(item);
    final shouldShow = item.canBeNotified;

    if (!shouldShow && !isNotified) return const SizedBox.shrink();

    return IconButton(
      icon: Icon(
        isNotified ? Icons.notifications_active : Icons.notifications_none,
        color: isNotified ? context.appColors.warning : null,
      ),
      onPressed: () {
        final enabling = !isNotified;
        if (notifProvider != null) {
          notifProvider.toggleNotification(item);
        } else {
          context.read<SearchProvider>().toggleNotification(item);
        }
        if (enabling) {
          _ensureReleaseNotificationPermission();
        }
      },
      tooltip: isNotified
          ? context.l10n.notifyDisable
          : context.l10n.notifyEnable,
    );
  }

  /// The first time the user enables a reminder, ask for the platform
  /// permission — but only once ever, and only while the release setting is
  /// on (never at startup). Resolves through [locateOrNull] so bare widget
  /// tests without DI keep working.
  void _ensureReleaseNotificationPermission() {
    final service = locateOrNull<ReleaseNotificationService>();
    if (service == null) return;
    unawaited(service.requestPermissionOnce());
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/di/injection.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_service.dart';
import 'package:mediavore/features/settings/presentation/pages/settings_page.dart';
import 'package:mediavore/features/settings/presentation/providers/settings_provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/mocks.dart';

void main() {
  late MockSharedPreferences mockPrefs;
  late SettingsProvider settings;

  setUp(() {
    mockPrefs = MockSharedPreferences();
    when(() => mockPrefs.getInt(any())).thenReturn(null);
    when(() => mockPrefs.getDouble(any())).thenReturn(null);
    when(() => mockPrefs.getBool(any())).thenReturn(null);
    when(() => mockPrefs.getString(any())).thenReturn(null);
    when(() => mockPrefs.setBool(any(), any())).thenAnswer((_) async => true);

    settings = SettingsProvider(mockPrefs, FakeTmdbCredentialStore('key'));
  });

  /// In bare widget tests the release-notification service is not registered,
  /// so the tile behaves as a pure settings toggle.
  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settings,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'SettingsPage shows the release-notifications switch, on by default',
    (WidgetTester tester) async {
      await pumpSettings(tester);

      final switchFinder = find.byKey(
        const Key('settings_release_notifications'),
      );
      await tester.scrollUntilVisible(switchFinder, 200);
      expect(switchFinder, findsOneWidget);

      final switchWidget = tester.widget<SwitchListTile>(switchFinder);
      expect(switchWidget.value, true);
      expect(find.text('Release notifications'), findsOneWidget);
    },
  );

  testWidgets(
    'toggling the release-notifications switch off persists the setting',
    (WidgetTester tester) async {
      await pumpSettings(tester);

      final switchFinder = find.byKey(
        const Key('settings_release_notifications'),
      );
      await tester.scrollUntilVisible(switchFinder, 200);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(settings.releaseNotifications, false);
      final switchWidget = tester.widget<SwitchListTile>(switchFinder);
      expect(switchWidget.value, false);
      verify(
        () =>
            mockPrefs.setBool(SettingsProvider.releaseNotificationsKey, false),
      ).called(1);
    },
  );

  testWidgets(
    'turning the switch back on persists the setting and resets the hint',
    (WidgetTester tester) async {
      // Simulate a previously stored OFF value, before the provider loads it.
      when(
        () => mockPrefs.getBool(SettingsProvider.releaseNotificationsKey),
      ).thenReturn(false);
      settings = SettingsProvider(mockPrefs, FakeTmdbCredentialStore('key'));
      await pumpSettings(tester);

      final switchFinder = find.byKey(
        const Key('settings_release_notifications'),
      );
      await tester.scrollUntilVisible(switchFinder, 200);
      expect(tester.widget<SwitchListTile>(switchFinder).value, false);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(settings.releaseNotifications, true);
      verify(
        () => mockPrefs.setBool(SettingsProvider.releaseNotificationsKey, true),
      ).called(1);
    },
  );

  group('release-notifications subtitle', () {
    late MockReleaseNotificationService releaseService;

    setUp(() {
      releaseService = MockReleaseNotificationService();
      when(
        () => releaseService.permissionStatus(),
      ).thenAnswer((_) async => false);
      locator.registerSingleton<ReleaseNotificationService>(releaseService);
    });

    tearDown(() async {
      await locator.unregister<ReleaseNotificationService>();
    });

    Future<void> showTile(WidgetTester tester) async {
      await pumpSettings(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_release_notifications')),
        200,
      );
    }

    testWidgets(
      'should show the normal subtitle on a fresh install never asked',
      (WidgetTester tester) async {
        when(() => releaseService.permissionAsked).thenReturn(false);

        await showTile(tester);

        expect(
          find.text(
            'A notification at 9 AM on the day a tracked movie or episode comes out',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Notifications are blocked in the phone settings'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'should show the blocked subtitle once the permission was asked and denied',
      (WidgetTester tester) async {
        when(() => releaseService.permissionAsked).thenReturn(true);

        await showTile(tester);

        expect(
          find.text('Notifications are blocked in the phone settings'),
          findsOneWidget,
        );
      },
    );
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_service.dart';
import 'package:mediavore/core/services/release_notifications/release_notifier.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:mocktail/mocktail.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../../helpers/mocks.dart';

/// In-memory [ReleaseNotifier]: scheduling makes a notification *pending*,
/// like the real plugin (a shown one does not).
class FakeReleaseNotifier implements ReleaseNotifier {
  final Map<int, String> pendingById = {};
  final List<ReleaseNotification> scheduled = [];
  final List<ReleaseNotification> shownNow = [];
  final List<int> cancelledIds = [];
  bool cancelAllCalled = false;
  String? launchPayload;
  bool? permission = true;
  int requestPermissionCalls = 0;

  @override
  Future<void> initialize({
    Future<void> Function(String payload)? onTap,
  }) async {}

  @override
  Future<bool?> permissionStatus() async => permission;

  @override
  Future<bool?> requestPermission() async {
    requestPermissionCalls++;
    return permission;
  }

  @override
  Future<List<PendingReleaseNotification>> pending() async => [
    for (final entry in pendingById.entries)
      PendingReleaseNotification(id: entry.key, payload: entry.value),
  ];

  @override
  Future<void> schedule(ReleaseNotification notification) async {
    scheduled.add(notification);
    pendingById[notification.id] = notification.payload;
  }

  @override
  Future<void> showNow(ReleaseNotification notification) async {
    shownNow.add(notification);
  }

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
    pendingById.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalled = true;
    pendingById.clear();
  }

  @override
  Future<String?> consumeLaunchPayload() async {
    final payload = launchPayload;
    launchPayload = null;
    return payload;
  }
}

NotifiedItem _item({
  required int tmdbId,
  MediaType type = MediaType.movie,
  String title = 'Release',
  DateTime? releaseDate,
  int? season,
  int? episode,
}) => NotifiedItem(
  tmdbId: tmdbId,
  type: type,
  title: title,
  releaseDate: releaseDate,
  seasonNumber: season,
  episodeNumber: episode,
);

void main() {
  setUpAll(() {
    // The planner falls back to `tz.local`; pin it so `resync` is
    // deterministic (the production notifier resolves it on devices).
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.UTC);
  });

  group('ReleaseNotificationService', () {
    late MockSharedPreferences prefs;
    late FakeReleaseNotifier notifier;
    late Map<String, String> store;
    late Map<String, bool> boolStore;
    late List<NotifiedItem> items;
    late DateTime now;

    ReleaseNotificationService makeService() => ReleaseNotificationService(
      notifier: notifier,
      prefs: prefs,
      notifiedItemsLoader: () async => items,
      now: () => now,
    );

    setUp(() {
      prefs = MockSharedPreferences();
      store = <String, String>{};
      boolStore = <String, bool>{};
      notifier = FakeReleaseNotifier();
      items = [];
      now = DateTime(2025, 1, 15, 12);

      when(() => prefs.getBool(any())).thenAnswer((invocation) {
        final key = invocation.positionalArguments.first as String;
        if (boolStore.containsKey(key)) return boolStore[key];
        // The release setting defaults ON; the permission-ask flag defaults
        // to false (never asked).
        return key == ReleaseNotificationService.permissionAskedKey
            ? false
            : true;
      });
      when(() => prefs.setBool(any(), any())).thenAnswer((invocation) async {
        boolStore[invocation.positionalArguments[0] as String] =
            invocation.positionalArguments[1] as bool;
        return true;
      });
      when(() => prefs.getString(any())).thenAnswer(
        (invocation) => store[invocation.positionalArguments.first as String],
      );
      when(() => prefs.setString(any(), any())).thenAnswer((invocation) async {
        store[invocation.positionalArguments[0] as String] =
            invocation.positionalArguments[1] as String;
        return true;
      });
    });

    Map<String, dynamic> writtenHistory() =>
        jsonDecode(store[ReleaseNotificationService.historyKey]!)
            as Map<String, dynamic>;

    test('should cancel everything when the setting is off', () async {
      when(() => prefs.getBool(any())).thenReturn(false);
      items = [_item(tmdbId: 1, releaseDate: DateTime(2025, 2, 10))];
      notifier.pendingById[42] = 'leftover';

      await makeService().resync();

      expect(notifier.cancelAllCalled, true);
      expect(notifier.scheduled, isEmpty);
      expect(notifier.shownNow, isEmpty);
      expect(store.containsKey(ReleaseNotificationService.historyKey), false);
    });

    test(
      'should schedule upcoming releases at 09:00 and persist history',
      () async {
        items = [
          _item(
            tmdbId: 123,
            title: 'Bilbo',
            releaseDate: DateTime(2025, 2, 10),
          ),
          _item(
            tmdbId: 77,
            type: MediaType.tv,
            title: 'Severance',
            releaseDate: DateTime(2025, 2, 11),
            season: 2,
            episode: 4,
          ),
        ];

        await makeService().resync();

        expect(notifier.scheduled, hasLength(2));
        final movie = notifier.scheduled.singleWhere(
          (n) => (jsonDecode(n.payload) as Map<String, dynamic>)['id'] == 123,
          orElse: () => throw StateError('movie 123 not scheduled'),
        );
        expect(movie.title, 'Bilbo');
        expect(movie.body, 'Out today');
        // `tz.local` is UTC in this suite, so the fire time is 09:00 UTC.
        expect(
          movie.fireAt.millisecondsSinceEpoch,
          DateTime.utc(2025, 2, 10, 9).millisecondsSinceEpoch,
        );
        expect(movie.channelName, 'Releases');
        expect(jsonDecode(movie.payload), {
          'id': 123,
          'type': 'movie',
          'at': movie.fireAt.millisecondsSinceEpoch,
          'key': 'movie:123:x:2025-02-10',
          'title': 'Bilbo',
          'posterPath': null,
        });

        final tv = notifier.scheduled.singleWhere(
          (n) => (jsonDecode(n.payload) as Map<String, dynamic>)['id'] == 77,
        );
        expect(tv.body, 'Episode S2E4 available today');

        final history = writtenHistory();
        expect(
          history['movie:123:x:2025-02-10'],
          DateTime.utc(2025, 2, 10, 9).millisecondsSinceEpoch,
        );
        expect(
          history['tv:77:2x4:2025-02-11'],
          DateTime.utc(2025, 2, 11, 9).millisecondsSinceEpoch,
        );
        expect(notifier.cancelAllCalled, false);
      },
    );

    test('should leave an unchanged pending notification alone', () async {
      items = [_item(tmdbId: 123, releaseDate: DateTime(2025, 2, 10))];

      final service = makeService();
      await service.resync();
      expect(notifier.scheduled, hasLength(1));
      final id = notifier.scheduled.single.id;

      await service.resync();

      expect(notifier.scheduled, hasLength(1));
      expect(notifier.cancelledIds, isEmpty);
      expect(notifier.pendingById.containsKey(id), true);
    });

    test(
      'should cancel a pending notification whose payload changed',
      () async {
        items = [_item(tmdbId: 123, releaseDate: DateTime(2025, 2, 10))];

        final service = makeService();
        await service.resync();
        final id = notifier.scheduled.single.id;
        // The release moved: the payload (fire time) no longer matches.
        notifier.pendingById[id] = '{"id":123,"type":"movie","at":0,"key":"k"}';

        await service.resync();

        expect(notifier.cancelledIds, contains(id));
        expect(notifier.scheduled, hasLength(2));
        expect(notifier.pendingById[id], contains('"at":'));
        expect(
          notifier.pendingById[id],
          isNot('{"id":123,"type":"movie","at":0,"key":"k"}'),
        );
      },
    );

    test('should cancel pending notifications gone from the plan', () async {
      notifier.pendingById[999] = '{"id":999,"type":"movie","at":0,"key":"k"}';
      notifier.pendingById[1000] =
          '{"id":1000,"type":"movie","at":0,"key":"k"}';

      await makeService().resync();

      expect(notifier.cancelledIds, containsAll([999, 1000]));
      expect(notifier.pendingById, isEmpty);
    });

    test(
      'should keep a still-pending notification of a release due today',
      () async {
        // The 09:00 slot already passed, but with an inexact Android alarm the
        // notification may still be pending: a resync must neither cancel it
        // nor re-announce it.
        now = DateTime.utc(2025, 1, 15, 9, 5);
        items = [_item(tmdbId: 5, releaseDate: DateTime.utc(2025, 1, 15))];
        store[ReleaseNotificationService.historyKey] = jsonEncode({
          'movie:5:x:2025-01-15': DateTime.utc(
            2025,
            1,
            15,
            9,
          ).millisecondsSinceEpoch,
        });
        notifier.pendingById[777] = jsonEncode({
          'id': 5,
          'type': 'movie',
          'at': DateTime.utc(2025, 1, 15, 9).millisecondsSinceEpoch,
          'key': 'movie:5:x:2025-01-15',
          'title': 'Release',
          'posterPath': null,
        });

        await makeService().resync();

        expect(notifier.cancelledIds, isEmpty);
        expect(notifier.shownNow, isEmpty);
        expect(notifier.pendingById.containsKey(777), true);
      },
    );

    test('should show the today-after-9 release once and record it', () async {
      now = DateTime(2025, 1, 15, 18, 30);
      items = [_item(tmdbId: 5, releaseDate: DateTime(2025, 1, 15))];

      final service = makeService();
      await service.resync();

      expect(notifier.shownNow, hasLength(1));
      expect(notifier.scheduled, isEmpty);
      expect(
        (jsonDecode(notifier.shownNow.single.payload)
            as Map<String, dynamic>)['id'],
        5,
      );
      expect(notifier.shownNow.single.body, 'Out today');
      expect(
        writtenHistory()['movie:5:x:2025-01-15'],
        now.millisecondsSinceEpoch,
      );

      // A second resync must not announce it again.
      await service.resync();
      expect(notifier.shownNow, hasLength(1));
    });

    test(
      'should announce a release once when the setting is turned back on after its fire time',
      () async {
        items = [_item(tmdbId: 8, releaseDate: DateTime(2025, 1, 15))];
        final service = makeService();

        // 08:00: the 09:00 reminder is scheduled and written to the history.
        now = DateTime(2025, 1, 15, 8);
        await service.resync();
        expect(notifier.scheduled, hasLength(1));
        expect(writtenHistory().containsKey('movie:8:x:2025-01-15'), true);

        // 08:30: setting off -> cancelled, and forgotten (never delivered).
        now = DateTime(2025, 1, 15, 8, 30);
        boolStore[ReleaseNotificationService.releaseNotificationsKey] = false;
        await service.resync();
        expect(notifier.cancelAllCalled, true);
        expect(writtenHistory().containsKey('movie:8:x:2025-01-15'), false);

        // 10:00: setting on again -> shown right away, once.
        now = DateTime(2025, 1, 15, 10);
        boolStore[ReleaseNotificationService.releaseNotificationsKey] = true;
        await service.resync();
        expect(notifier.shownNow, hasLength(1));
        expect(
          (jsonDecode(notifier.shownNow.single.payload)
              as Map<String, dynamic>)['id'],
          8,
        );

        // 10:05: not again.
        now = DateTime(2025, 1, 15, 10, 5);
        await service.resync();
        expect(notifier.shownNow, hasLength(1));
      },
    );

    test(
      'should keep delivered history when the setting is turned off',
      () async {
        final delivered = now.subtract(const Duration(hours: 2));
        store[ReleaseNotificationService.historyKey] = jsonEncode({
          'movie:1:x:2025-01-15': delivered.millisecondsSinceEpoch,
          'movie:2:x:2025-01-20': DateTime(
            2025,
            1,
            20,
            9,
          ).millisecondsSinceEpoch,
        });
        boolStore[ReleaseNotificationService.releaseNotificationsKey] = false;

        await makeService().resync();

        expect(writtenHistory(), {
          'movie:1:x:2025-01-15': delivered.millisecondsSinceEpoch,
        });
      },
    );

    test('should prune history older than 30 days on every resync', () async {
      final recent = now.subtract(const Duration(days: 5));
      final stale = now.subtract(const Duration(days: 40));
      store[ReleaseNotificationService.historyKey] = jsonEncode({
        'movie:1:x:2024-11-01': stale.millisecondsSinceEpoch,
        'movie:2:x:2025-01-10': recent.millisecondsSinceEpoch,
      });

      await makeService().resync();

      final history = writtenHistory();
      expect(history.containsKey('movie:1:x:2024-11-01'), false);
      expect(history.containsKey('movie:2:x:2025-01-10'), true);
    });

    test('should serialize concurrent resyncs without interleaving', () async {
      items = [
        _item(tmdbId: 1, releaseDate: DateTime(2025, 2, 10)),
        _item(tmdbId: 2, releaseDate: DateTime(2025, 2, 11)),
      ];

      final service = makeService();
      await Future.wait([service.resync(), service.resync()]);

      // First run schedules both; the second finds them pending and unchanged.
      expect(notifier.scheduled, hasLength(2));
      expect(notifier.cancelledIds, isEmpty);
    });

    test('should let a later resync run after a failed one', () async {
      items = [_item(tmdbId: 1, releaseDate: DateTime(2025, 2, 10))];
      var calls = 0;
      final service = ReleaseNotificationService(
        notifier: notifier,
        prefs: prefs,
        notifiedItemsLoader: () async {
          calls++;
          if (calls == 1) throw StateError('boom');
          return items;
        },
        now: () => now,
      );

      await expectLater(service.resync(), throwsA(isA<StateError>()));
      await service.resync();

      expect(notifier.scheduled, hasLength(1));
    });

    test('should return and consume the cold-start payload once', () async {
      notifier.launchPayload = '{"id":1,"type":"movie"}';
      final service = makeService();

      expect(await service.consumeLaunchPayload(), '{"id":1,"type":"movie"}');
      expect(await service.consumeLaunchPayload(), isNull);
    });

    test('should ask the permission once, never on every request', () async {
      final service = makeService();

      expect(await service.requestPermissionOnce(), true);
      expect(notifier.requestPermissionCalls, 1);
      expect(boolStore[ReleaseNotificationService.permissionAskedKey], true);

      await service.requestPermissionOnce();
      expect(notifier.requestPermissionCalls, 1);
      expect(boolStore[ReleaseNotificationService.permissionAskedKey], true);
    });

    test(
      'should not ask again once the permission was already asked',
      () async {
        boolStore[ReleaseNotificationService.permissionAskedKey] = true;
        final service = makeService();

        expect(await service.requestPermissionOnce(), true);
        expect(notifier.requestPermissionCalls, 0);
      },
    );

    test(
      'should remember the Settings switch ask so later bells do not ask again',
      () async {
        final service = makeService();
        expect(service.permissionAsked, false);

        await service.requestPermission();
        expect(service.permissionAsked, true);
        expect(notifier.requestPermissionCalls, 1);

        await service.requestPermissionOnce();
        expect(notifier.requestPermissionCalls, 1);
      },
    );

    test('should only report status when the release setting is off', () async {
      boolStore[ReleaseNotificationService.releaseNotificationsKey] = false;
      final service = makeService();

      expect(await service.requestPermissionOnce(), true);
      expect(notifier.requestPermissionCalls, 0);
      expect(
        boolStore.containsKey(ReleaseNotificationService.permissionAskedKey),
        false,
      );
    });
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_gateway.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_snapshot.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_sync_service.dart';
import 'package:mediavore/features/home_widgets/data/widget_poster_resolver.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/mocks.dart';

/// Records the payloads it receives; can be told to throw.
class _FakeGateway implements HomeWidgetGateway {
  final updates = <(HomeWidgetKind, String)>[];
  Object? throwOnUpdate;
  bool supported = true;

  @override
  bool get isSupported => supported;

  @override
  Future<void> update(HomeWidgetKind kind, String payload) async {
    final error = throwOnUpdate;
    if (error != null) throw error;
    updates.add((kind, payload));
  }
}

/// Records the poster paths it resolves; can be told to throw or return nothing.
class _FakePosterResolver implements WidgetPosterResolver {
  final resolvedPaths = <String>[];
  Object? throwOnResolve;
  String? result;

  @override
  Future<String?> resolve(String posterPath) async {
    resolvedPaths.add(posterPath);
    final error = throwOnResolve;
    if (error != null) throw error;
    return result;
  }
}

void main() {
  late MockMediaRepository repository;
  late FakeLocaleService localeService;
  late _FakeGateway gateway;
  late _FakePosterResolver posterResolver;
  late HomeWidgetSyncService service;

  setUp(() {
    repository = MockMediaRepository();
    localeService = FakeLocaleService();
    gateway = _FakeGateway();
    posterResolver = _FakePosterResolver();
    service = HomeWidgetSyncService(
      repository: repository,
      localeService: localeService,
      gateway: gateway,
      posterResolver: posterResolver,
    );

    when(
      () => repository.getInProgressItems(),
    ).thenAnswer((_) async => <InProgressItem>[]);
    when(
      () => repository.getNotifiedItems(),
    ).thenAnswer((_) async => <NotifiedItem>[]);
    when(() => repository.getSeenItems()).thenAnswer((_) async => <SeenItem>[]);
  });

  InProgressItem seriesItem({int tmdbId = 1, String? posterPath}) =>
      InProgressItem(
        next: QuickAddItem(
          tmdbId: tmdbId,
          type: MediaType.tv,
          seasonNumber: 1,
          episodeNumber: 2,
          insertedAt: DateTime(2026),
          title: 'Series $tmdbId',
          posterPath: posterPath,
        ),
        seenEpisodes: 5,
        totalEpisodes: 10,
        progress: 0.5,
        lastActivity: DateTime(2026, 6),
        paused: false,
      );

  /// Lets a queued rerun (coalescing) finish before the assertions.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  group('HomeWidgetSyncService.sync', () {
    test('should push one localized payload to each widget', () async {
      when(
        () => repository.getInProgressItems(),
      ).thenAnswer((_) async => [seriesItem(posterPath: '/p.jpg')]);
      posterResolver.result = '/cache/p.jpg';

      await service.sync();

      expect([
        for (final (kind, _) in gateway.updates) kind,
      ], HomeWidgetKind.values);
      final upNextPayload =
          jsonDecode(
                gateway.updates
                    .singleWhere((update) => update.$1 == HomeWidgetKind.upNext)
                    .$2,
              )
              as Map<String, dynamic>;

      expect(upNextPayload['header'], 'Up next');
      expect(upNextPayload['updatedAt'], isNotEmpty);
      final items = upNextPayload['items'] as List<dynamic>;
      expect(items, hasLength(1));
      final row = items.single as Map<String, dynamic>;
      expect(row['title'], 'Series 1');
      expect(row['posterFile'], '/cache/p.jpg');
    });

    test('should keep a row without a poster when resolution fails', () async {
      when(
        () => repository.getInProgressItems(),
      ).thenAnswer((_) async => [seriesItem(posterPath: '/p.jpg')]);
      posterResolver.throwOnResolve = Exception('no file');

      await service.sync();

      final upNextPayload =
          jsonDecode(
                gateway.updates
                    .singleWhere((update) => update.$1 == HomeWidgetKind.upNext)
                    .$2,
              )
              as Map<String, dynamic>;
      final row =
          (upNextPayload['items'] as List<dynamic>).single
              as Map<String, dynamic>;
      expect(row.containsKey('posterFile'), isFalse);
    });

    test(
      'should not throw when the repository fails and write nothing',
      () async {
        when(
          () => repository.getInProgressItems(),
        ).thenAnswer((_) async => throw Exception('down'));

        await service.sync();

        expect(gateway.updates, isEmpty);
        expect(posterResolver.resolvedPaths, isEmpty);
      },
    );

    test('should not throw when pushing to the plugin fails', () async {
      gateway.throwOnUpdate = Exception('plugin');

      await service.sync();

      // The first update raised; the sync swallowed it and stopped early.
      expect(gateway.updates, isEmpty);
      expect(posterResolver.resolvedPaths, isEmpty);
    });

    test('should do nothing on a host without widgets', () async {
      gateway.supported = false;
      when(
        () => repository.getInProgressItems(),
      ).thenAnswer((_) async => [seriesItem(posterPath: '/p.jpg')]);

      await service.sync();

      // No repository read, no poster resolution, nothing pushed: an
      // unsupported host (e.g. a test or a desktop build) must not touch
      // the real Isar or the image cache.
      verifyNever(() => repository.getInProgressItems());
      verifyNever(() => repository.getNotifiedItems());
      verifyNever(() => repository.getSeenItems());
      expect(posterResolver.resolvedPaths, isEmpty);
      expect(gateway.updates, isEmpty);
    });

    test(
      'should coalesce concurrent syncs into one run plus a single rerun',
      () async {
        when(
          () => repository.getInProgressItems(),
        ).thenAnswer((_) async => [seriesItem()]);

        final first = service.sync();
        final second = service.sync();
        final third = service.sync();

        await Future.wait([first, second, third]);
        await settle();

        // One shared run for the three calls, then a single rerun with the
        // latest data; without coalescing there would be three.
        verify(() => repository.getInProgressItems()).called(2);
        expect(gateway.updates, hasLength(6));
      },
    );
  });
}

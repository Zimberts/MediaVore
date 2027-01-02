import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_details.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_routing.dart';
import 'package:mediavore/features/media_details/presentation/pages/media_detail_page.dart';
import 'package:mediavore/features/search/presentation/providers/search_provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import '../../../helpers/mocks.dart';

void main() {
  group('releaseItemFromPayload', () {
    test('should parse a movie payload', () {
      final item = releaseItemFromPayload(
        '{"id":123,"type":"movie","title":"Dune","posterPath":"/dune.jpg"}',
      );
      expect(item, isNotNull);
      expect(item!.id, 123);
      expect(item.mediaType, MediaType.movie);
      expect(item.title, 'Dune');
      expect(item.posterPath, '/dune.jpg');
    });

    test('should parse a TV payload', () {
      final item = releaseItemFromPayload(
        '{"id":456,"type":"tv","title":"Severance"}',
      );
      expect(item, isNotNull);
      expect(item!.id, 456);
      expect(item.mediaType, MediaType.tv);
      expect(item.title, 'Severance');
      expect(item.posterPath, isNull);
    });

    test('should parse a legacy payload without title or poster', () {
      final item = releaseItemFromPayload('{"id":123,"type":"movie"}');
      expect(item, isNotNull);
      expect(item!.id, 123);
      expect(item.mediaType, MediaType.movie);
      expect(item.title, '');
      expect(item.posterPath, isNull);
    });

    test('should return null for malformed or unsupported payloads', () {
      expect(releaseItemFromPayload('not json'), isNull);
      expect(releaseItemFromPayload(''), isNull);
      expect(releaseItemFromPayload('{"type":"movie"}'), isNull);
      expect(releaseItemFromPayload('{"id":"123","type":"movie"}'), isNull);
      expect(releaseItemFromPayload('{"id":1,"type":"book"}'), isNull);
      expect(releaseItemFromPayload('[1, 2]'), isNull);
      expect(releaseItemFromPayload('{"id":1}'), isNull);
    });
  });

  group('openReleaseNotification', () {
    late MockMediaRepository mockRepo;
    late SearchProvider searchProvider;

    setUpAll(() {
      registerFallbackValue(
        const MediaItem(id: -1, title: '', overview: '', releaseDate: ''),
      );
      registerFallbackValue(MediaType.movie);
    });

    setUp(() {
      mockRepo = MockMediaRepository();
      when(
        () => mockRepo.getAllListNames(),
      ).thenAnswer((_) async => ['watchlist']);
      when(() => mockRepo.getListEntries(any())).thenAnswer((_) async => []);
      when(() => mockRepo.getCacheSize()).thenAnswer((_) async => 0);
      when(() => mockRepo.getSeenDbSize()).thenAnswer((_) async => 0);
      when(() => mockRepo.getSeenItems()).thenAnswer((_) async => []);
      when(() => mockRepo.getWatchlistEntries()).thenAnswer((_) async => []);
      when(() => mockRepo.getLikedEntries()).thenAnswer((_) async => []);
      when(() => mockRepo.getNotifiedItems()).thenAnswer((_) async => []);
      when(() => mockRepo.getQuickAddItems()).thenAnswer((_) async => []);
      when(() => mockRepo.getInProgressItems()).thenAnswer((_) async => []);
      when(
        () => mockRepo.getSeenStatus(any(), any()),
      ).thenAnswer((_) async => []);
      when(() => mockRepo.getListPreviews(any())).thenAnswer((_) async => []);
      when(
        () => mockRepo.getListPreviews(any(), limit: any(named: 'limit')),
      ).thenAnswer((_) async => []);
      when(
        () => mockRepo.getMediaDetails(any(), type: any(named: 'type')),
      ).thenAnswer(
        (_) async => MediaDetails(
          item: const MediaItem(
            id: 119,
            title: 'Dune',
            overview: '',
            releaseDate: '2025-02-10',
          ),
          cast: const [],
        ),
      );
      searchProvider = SearchProvider(mockRepo);
    });

    testWidgets('should push MediaDetailPage for a valid payload', (
      tester,
    ) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ChangeNotifierProvider<SearchProvider>.value(
          value: searchProvider,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            home: const Scaffold(body: Text('home')),
          ),
        ),
      );

      // The future only completes when the page is popped; don't await it.
      unawaited(
        openReleaseNotification(
          navigatorKey,
          '{"id":119,"type":"movie","at":1,"key":"k"}',
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(MediaDetailPage), findsOneWidget);
    });

    testWidgets('should be a no-op for a malformed payload', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: const Scaffold(body: Text('home')),
        ),
      );

      await openReleaseNotification(navigatorKey, 'garbage');
      await tester.pump();

      expect(find.byType(MediaDetailPage), findsNothing);
    });

    testWidgets('should be a no-op when the navigator is not ready', (
      tester,
    ) async {
      // A fresh key has no rendered navigator yet: no navigation, no crash.
      await openReleaseNotification(
        GlobalKey<NavigatorState>(),
        '{"id":119,"type":"movie"}',
      );
      expect(tester.takeException(), isNull);
    });
  });
}

import 'dart:io' as io;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/media_details/presentation/widgets/detail/media_detail_trailers.dart';

import '../../../../../helpers/fake_image_cache.dart';
import '../../../../../helpers/pump_app.dart';

const _youtubeUrl = 'https://www.youtube.com/watch?v=abc123';

const _videos = [
  {
    'key': 'abc123',
    'name': 'Official Trailer',
    'site': 'YouTube',
    'type': 'Trailer',
  },
];

void main() {
  late io.Directory directory;

  setUpAll(() {
    directory = io.Directory.systemTemp.createTempSync(
      'media_detail_trailers_test',
    );
    CachedNetworkImageProvider.defaultCacheManager = fakeImageCacheManager(
      FakeImageService(),
      directory,
    );
  });

  tearDownAll(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  Future<void> pumpTrailers(
    WidgetTester tester, {
    List<Map<String, dynamic>>? videos,
    ValueChanged<String>? onOpen,
    ValueChanged<String>? onShare,
  }) async {
    await tester.pumpWidget(
      testApp(
        MediaDetailTrailers(
          videos: videos,
          onOpen: onOpen ?? (_) {},
          onShare: onShare,
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets the fake cache manager's delayed cleanup timer fire before the
  /// test ends (a thumbnail file may have been stored).
  Future<void> flushCacheTimers(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
  }

  final tile = find.byType(GestureDetector);

  group('MediaDetailTrailers', () {
    testWidgets('should call onOpen with the YouTube link of the tapped '
        'trailer', (tester) async {
      final opened = <String>[];
      await pumpTrailers(tester, videos: _videos, onOpen: opened.add);

      expect(find.text('Trailers'), findsOneWidget);
      await tester.tap(tile);
      await tester.pump();

      expect(opened, [_youtubeUrl]);
      await flushCacheTimers(tester);
    });

    testWidgets('should call onShare with the YouTube link of the '
        'long-pressed trailer', (tester) async {
      final shared = <String>[];
      await pumpTrailers(tester, videos: _videos, onShare: shared.add);

      await tester.longPress(tile);
      await tester.pump();

      expect(shared, [_youtubeUrl]);
      await flushCacheTimers(tester);
    });

    testWidgets('should draw nothing when no video is a YouTube video', (
      tester,
    ) async {
      await pumpTrailers(
        tester,
        videos: const [
          {'key': 'clip1', 'name': 'Clip', 'site': 'Vimeo', 'type': 'Trailer'},
          {'key': 'clip2', 'name': 'Teaser', 'site': 'Vimeo', 'type': 'Teaser'},
        ],
      );

      expect(find.text('Trailers'), findsNothing);
      expect(tile, findsNothing);
      expect(find.byType(CachedNetworkImage), findsNothing);
    });

    testWidgets('should draw a YouTube teaser when no trailer exists', (
      tester,
    ) async {
      await pumpTrailers(
        tester,
        videos: const [
          {'key': 't1', 'name': 'Teaser', 'site': 'YouTube', 'type': 'Teaser'},
        ],
      );

      expect(find.text('Trailers'), findsOneWidget);
      expect(tile, findsOneWidget);
      await flushCacheTimers(tester);
    });

    testWidgets('should use the mqdefault thumbnail of the video', (
      tester,
    ) async {
      await pumpTrailers(tester, videos: _videos);

      final image = tester.widget<CachedNetworkImage>(
        find.byType(CachedNetworkImage),
      );
      expect(image.imageUrl, 'https://img.youtube.com/vi/abc123/mqdefault.jpg');
      await flushCacheTimers(tester);
    });
  });

  group('selectTrailerVideos', () {
    test('should return an empty list for no videos', () {
      expect(selectTrailerVideos(null), isEmpty);
      expect(selectTrailerVideos(const []), isEmpty);
    });

    test('should drop non-YouTube videos and entries without a key', () {
      final result = selectTrailerVideos(const [
        {'site': 'Vimeo', 'type': 'Trailer', 'key': 'v'},
        {'site': 'YouTube', 'type': 'Trailer', 'key': ''},
        {'site': 'YouTube', 'type': 'Trailer'},
        {'site': 'YouTube', 'type': 'Trailer', 'key': 'abc'},
      ]);

      expect(result, hasLength(1));
      expect(result.single['key'], 'abc');
    });

    test('should keep trailers and ignore teasers when both exist', () {
      final result = selectTrailerVideos(const [
        {'site': 'YouTube', 'type': 'Teaser', 'key': 't'},
        {'site': 'YouTube', 'type': 'Trailer', 'key': 'trailer'},
      ]);

      expect(result.map((v) => v['type']), ['Trailer']);
    });

    test('should fall back to teasers when no trailer exists', () {
      final result = selectTrailerVideos(const [
        {'site': 'YouTube', 'type': 'Clip', 'key': 'c'},
        {'site': 'YouTube', 'type': 'Teaser', 'key': 't'},
      ]);

      expect(result.map((v) => v['type']), ['Teaser']);
    });

    test(
      'should put the preferred language first, then English, then others',
      () {
        final result = selectTrailerVideos(const [
          {
            'site': 'YouTube',
            'type': 'Trailer',
            'key': 'de',
            'iso_639_1': 'de',
          },
          {
            'site': 'YouTube',
            'type': 'Trailer',
            'key': 'en',
            'iso_639_1': 'en',
          },
          {
            'site': 'YouTube',
            'type': 'Trailer',
            'key': 'fr',
            'iso_639_1': 'fr',
          },
          {'site': 'YouTube', 'type': 'Trailer', 'key': 'none'},
        ], preferredLanguage: 'fr');

        expect(result.map((v) => v['key']), ['fr', 'en', 'de', 'none']);
      },
    );

    test('should put official videos first within a language', () {
      final result = selectTrailerVideos(const [
        {
          'site': 'YouTube',
          'type': 'Trailer',
          'key': 'unofficial',
          'iso_639_1': 'en',
        },
        {
          'site': 'YouTube',
          'type': 'Trailer',
          'key': 'official',
          'iso_639_1': 'en',
          'official': true,
        },
      ]);

      expect(result.map((v) => v['key']), ['official', 'unofficial']);
    });

    test('should order by published_at descending, missing dates last', () {
      final result = selectTrailerVideos(const [
        {
          'site': 'YouTube',
          'type': 'Trailer',
          'key': 'old',
          'iso_639_1': 'en',
          'published_at': '2020-01-01T00:00:00.000Z',
        },
        {'site': 'YouTube', 'type': 'Trailer', 'key': 'missing'},
        {
          'site': 'YouTube',
          'type': 'Trailer',
          'key': 'new',
          'iso_639_1': 'en',
          'published_at': '2023-01-01T00:00:00.000Z',
        },
      ], preferredLanguage: 'en');

      expect(result.map((v) => v['key']), ['new', 'old', 'missing']);
    });

    test('should stay stable for equal keys', () {
      final result = selectTrailerVideos(const [
        {'site': 'YouTube', 'type': 'Trailer', 'key': 'a', 'iso_639_1': 'en'},
        {'site': 'YouTube', 'type': 'Trailer', 'key': 'b', 'iso_639_1': 'en'},
      ]);

      expect(result.map((v) => v['key']), ['a', 'b']);
    });
  });
}

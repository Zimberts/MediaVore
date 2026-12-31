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

    testWidgets('should draw nothing when no video is a YouTube trailer', (
      tester,
    ) async {
      await pumpTrailers(
        tester,
        videos: const [
          {'key': 'clip1', 'name': 'Clip', 'site': 'Vimeo', 'type': 'Trailer'},
          {
            'key': 'clip2',
            'name': 'Teaser',
            'site': 'YouTube',
            'type': 'Teaser',
          },
        ],
      );

      expect(find.text('Trailers'), findsNothing);
      expect(tile, findsNothing);
      expect(find.byType(CachedNetworkImage), findsNothing);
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
}

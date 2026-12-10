import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/error/exceptions.dart';
import 'package:mediavore/features/media_details/data/datasources/video_link_resolver.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fixture_reader.dart';
import '../../../../helpers/mocks.dart';

void main() {
  late MockDio mockDio;
  late VideoLinkResolver resolver;

  setUp(() {
    mockDio = MockDio();
    resolver = VideoLinkResolver(mockDio);
  });

  Response<dynamic> okJson(Object? data) => Response<dynamic>(
    requestOptions: RequestOptions(),
    data: data,
    statusCode: 200,
  );

  DioException httpError(int statusCode) => DioException(
    requestOptions: RequestOptions(),
    type: DioExceptionType.badResponse,
    response: Response<dynamic>(
      requestOptions: RequestOptions(),
      statusCode: statusCode,
    ),
  );

  group('normalizeVideoUrl', () {
    test('should trim and keep unrecognized links unchanged', () {
      expect(
        VideoLinkResolver.normalizeVideoUrl('  https://a.example/x  '),
        'https://a.example/x',
      );
      expect(VideoLinkResolver.normalizeVideoUrl(''), '');
    });

    test('should normalize YouTube links to the canonical watch form', () {
      const expected = 'https://www.youtube.com/watch?v=dQw4w9WgXcQ';
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=45s',
        ),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('https://youtu.be/dQw4w9WgXcQ'),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://youtu.be/dQw4w9WgXcQ?si=abc123&t=45s',
        ),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://m.youtube.com/watch?v=dQw4w9WgXcQ',
        ),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://music.youtube.com/watch?v=dQw4w9WgXcQ',
        ),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://www.youtube.com/shorts/dQw4w9WgXcQ',
        ),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL123&si=abc',
        ),
        expected,
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://www.youtube.com/embed/dQw4w9WgXcQ',
        ),
        expected,
      );
    });

    test('should add https:// and normalize links without a scheme', () {
      expect(
        VideoLinkResolver.normalizeVideoUrl('youtube.com/watch?v=dQw4w9WgXcQ'),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('youtu.be/dQw4w9WgXcQ?si=abc'),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('vimeo.com/76979871'),
        'https://vimeo.com/76979871',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('player.vimeo.com/video/76979871'),
        'https://vimeo.com/76979871',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('dai.ly/x378hbb'),
        'https://www.dailymotion.com/video/x378hbb',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('www.example.org/video'),
        'https://www.example.org/video',
      );
      // Not a link: left untouched so resolve() can reject it as invalid.
      expect(VideoLinkResolver.normalizeVideoUrl('not a url'), 'not a url');
    });

    test('should normalize Vimeo links to vimeo.com/<id>', () {
      expect(
        VideoLinkResolver.normalizeVideoUrl('https://vimeo.com/76979871'),
        'https://vimeo.com/76979871',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://player.vimeo.com/video/76979871',
        ),
        'https://vimeo.com/76979871',
      );
    });

    test('should normalize Dailymotion links to the canonical path', () {
      expect(
        VideoLinkResolver.normalizeVideoUrl(
          'https://www.dailymotion.com/video/x378hbb',
        ),
        'https://www.dailymotion.com/video/x378hbb',
      );
      expect(
        VideoLinkResolver.normalizeVideoUrl('https://dai.ly/x378hbb'),
        'https://www.dailymotion.com/video/x378hbb',
      );
    });
  });

  group('detectVideoProvider', () {
    test('should detect hosts by name', () {
      expect(
        VideoLinkResolver.detectVideoProvider('https://youtu.be/dQw'),
        VideoLinkProvider.youtube,
      );
      expect(
        VideoLinkResolver.detectVideoProvider(
          'https://music.youtube.com/watch?v=dQw',
        ),
        VideoLinkProvider.youtube,
      );
      expect(
        VideoLinkResolver.detectVideoProvider('https://vimeo.com/1'),
        VideoLinkProvider.vimeo,
      );
      expect(
        VideoLinkResolver.detectVideoProvider('https://dai.ly/x1'),
        VideoLinkProvider.dailymotion,
      );
      expect(
        VideoLinkResolver.detectVideoProvider('https://example.org/v'),
        VideoLinkProvider.web,
      );
    });
  });

  group('parseOpenGraph', () {
    test('should parse og tags whatever the attribute order, and decode '
        'entities', () {
      final og = VideoLinkResolver.parseOpenGraph(
        fixture('video_links/web_og.html'),
      );

      expect(og['og:title'], 'The Best Video & Guide');
      expect(og['og:type'], 'video.other');
      expect(og['og:image'], 'https://example.com/poster.jpg');
      expect(og['og:description'], 'A video about "things" and \'more\'');
      expect(og['og:video:duration'], 'PT1H2M3S');
      expect(og['og:video:release_date'], '2021-04-05');
      expect(og['twitter:card'], 'summary_large_image');
      expect(og['description'], 'The plain meta description');
    });

    test('should keep the first occurrence of a duplicated property', () {
      const html = '''
        <meta property="og:title" content="First" />
        <meta content="Second" property="og:title" />
      ''';
      expect(VideoLinkResolver.parseOpenGraph(html)['og:title'], 'First');
    });

    test('should return an empty map for a page without meta tags', () {
      expect(
        VideoLinkResolver.parseOpenGraph(
          fixture('video_links/web_no_meta.html'),
        ),
        isEmpty,
      );
    });
  });

  group('parseIsoDurationToSeconds', () {
    test('should parse ISO-8601 durations', () {
      expect(VideoLinkResolver.parseIsoDurationToSeconds('PT45S'), 45);
      expect(VideoLinkResolver.parseIsoDurationToSeconds('PT1H30M'), 5400);
      expect(VideoLinkResolver.parseIsoDurationToSeconds('PT1H2M3S'), 3723);
      expect(VideoLinkResolver.parseIsoDurationToSeconds('P1DT2H'), 93600);
      expect(VideoLinkResolver.parseIsoDurationToSeconds('PT90M'), 5400);
    });

    test('should return null for anything else', () {
      expect(VideoLinkResolver.parseIsoDurationToSeconds('45'), isNull);
      expect(VideoLinkResolver.parseIsoDurationToSeconds('P'), isNull);
      expect(VideoLinkResolver.parseIsoDurationToSeconds('PT'), isNull);
      expect(VideoLinkResolver.parseIsoDurationToSeconds(null), isNull);
      expect(VideoLinkResolver.parseIsoDurationToSeconds(''), isNull);
    });
  });

  group('resolve', () {
    test('should resolve a YouTube link from oEmbed', () async {
      when(
        () => mockDio.get<dynamic>(
          'https://www.youtube.com/oembed',
          queryParameters: {
            'url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
            'format': 'json',
          },
        ),
      ).thenAnswer(
        (_) async =>
            okJson(jsonDecode(fixture('video_links/youtube_oembed.json'))),
      );

      final draft = await resolver.resolve('https://youtu.be/dQw4w9WgXcQ');

      expect(
        draft.title,
        'Rick Astley - Never Gonna Give You Up (Official Music Video)',
      );
      expect(draft.author, 'Rick Astley');
      expect(
        draft.thumbnailUrl,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      );
      // YouTube oEmbed never provides a duration or a release date.
      expect(draft.durationMinutes, isNull);
      expect(draft.releaseDate, isNull);
      expect(draft.sourceUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(draft.sourceProvider, VideoLinkProvider.youtube);
    });

    test('should resolve a Vimeo link from its oEmbed endpoint', () async {
      when(
        () => mockDio.get<dynamic>(
          'https://vimeo.com/api/oembed.json',
          queryParameters: {'url': 'https://vimeo.com/76979871'},
        ),
      ).thenAnswer(
        (_) async =>
            okJson(jsonDecode(fixture('video_links/vimeo_oembed.json'))),
      );

      final draft = await resolver.resolve('https://vimeo.com/76979871');

      expect(draft.title, 'The New Vimeo Player');
      expect(draft.author, 'Vimeo Staff');
      expect(
        draft.thumbnailUrl,
        'https://i.vimeocdn.com/video/511693042_295x166.webp',
      );
      // 95 s -> rounded up to 2 min; upload_date kept as yyyy-MM-dd.
      expect(draft.durationMinutes, 2);
      expect(draft.releaseDate, '2015-04-12');
      expect(draft.description, 'This is a video about the brand new player.');
      expect(draft.sourceUrl, 'https://vimeo.com/76979871');
      expect(draft.sourceProvider, VideoLinkProvider.vimeo);
    });

    test('should resolve a Dailymotion link from its API', () async {
      when(
        () => mockDio.get<dynamic>(
          'https://api.dailymotion.com/video/x378hbb',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async =>
            okJson(jsonDecode(fixture('video_links/dailymotion.json'))),
      );

      final draft = await resolver.resolve(
        'https://www.dailymotion.com/video/x378hbb',
      );

      expect(draft.title, 'The Dailymotion Video');
      expect(draft.author, 'Dailymotion Creator');
      expect(draft.thumbnailUrl, 'https://s2.dmcdn.net/v/CUkP21/x720');
      expect(
        draft.description,
        'A video hosted on Dailymotion with a description.',
      );
      // 213 s -> rounded up to 4 min; created_time -> date.
      expect(draft.durationMinutes, 4);
      expect(draft.releaseDate, '2020-01-01');
      expect(draft.sourceUrl, 'https://www.dailymotion.com/video/x378hbb');
      expect(draft.sourceProvider, VideoLinkProvider.dailymotion);
    });

    test('should resolve a web link from its Open Graph tags', () async {
      when(
        () => mockDio.get<ResponseBody>(
          'https://example.org/video',
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<ResponseBody>(
          requestOptions: RequestOptions(),
          data: ResponseBody.fromBytes(
            fixtureBytes('video_links/web_og.html'),
            200,
          ),
          statusCode: 200,
        ),
      );

      final draft = await resolver.resolve('https://example.org/video');

      expect(draft.title, 'The Best Video & Guide');
      expect(draft.thumbnailUrl, 'https://example.com/poster.jpg');
      expect(draft.description, 'A video about "things" and \'more\'');
      // PT1H2M3S -> 3723 s -> rounded up to 63 min.
      expect(draft.durationMinutes, 63);
      expect(draft.releaseDate, '2021-04-05');
      expect(draft.sourceUrl, 'https://example.org/video');
      expect(draft.sourceProvider, VideoLinkProvider.web);
    });

    test(
      'should fetch web pages with a desktop user agent and stream them',
      () async {
        when(
          () => mockDio.get<ResponseBody>(
            'https://example.org/video',
            options: any(named: 'options'),
          ),
        ).thenAnswer(
          (_) async => Response<ResponseBody>(
            requestOptions: RequestOptions(),
            data: ResponseBody.fromBytes(
              fixtureBytes('video_links/web_og.html'),
              200,
            ),
            statusCode: 200,
          ),
        );

        await resolver.resolve('https://example.org/video');

        final options =
            verify(
                  () => mockDio.get<ResponseBody>(
                    'https://example.org/video',
                    options: captureAny(named: 'options'),
                  ),
                ).captured.single
                as Options;
        expect(options.responseType, ResponseType.stream);
        expect(options.headers?['User-Agent'], contains('Mozilla'));
      },
    );

    test('should throw invalidUrl for a link that is not a URL', () async {
      await expectLater(
        resolver.resolve('not a url'),
        throwsA(
          isA<VideoLinkException>().having(
            (e) => e.reason,
            'reason',
            VideoLinkFailure.invalidUrl,
          ),
        ),
      );
      await expectLater(
        resolver.resolve('   '),
        throwsA(
          isA<VideoLinkException>().having(
            (e) => e.reason,
            'reason',
            VideoLinkFailure.invalidUrl,
          ),
        ),
      );
      verifyNever(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
        ),
      );
    });

    test('should throw notFound when the video answers 404', () async {
      when(
        () => mockDio.get<dynamic>(
          'https://www.youtube.com/oembed',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenThrow(httpError(404));

      await expectLater(
        resolver.resolve('https://youtu.be/dQw4w9WgXcQ'),
        throwsA(
          isA<VideoLinkException>().having(
            (e) => e.reason,
            'reason',
            VideoLinkFailure.notFound,
          ),
        ),
      );
    });

    test('should throw network on transport failures', () async {
      when(
        () => mockDio.get<dynamic>(
          'https://www.youtube.com/oembed',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionTimeout,
        ),
      );

      await expectLater(
        resolver.resolve('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),
        throwsA(
          isA<VideoLinkException>().having(
            (e) => e.reason,
            'reason',
            VideoLinkFailure.network,
          ),
        ),
      );
    });

    test('should throw noMetadata when a web page has no og tags', () async {
      when(
        () => mockDio.get<ResponseBody>(
          'https://example.org/bare',
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<ResponseBody>(
          requestOptions: RequestOptions(),
          data: ResponseBody.fromBytes(
            fixtureBytes('video_links/web_no_meta.html'),
            200,
          ),
          statusCode: 200,
        ),
      );

      await expectLater(
        resolver.resolve('https://example.org/bare'),
        throwsA(
          isA<VideoLinkException>().having(
            (e) => e.reason,
            'reason',
            VideoLinkFailure.noMetadata,
          ),
        ),
      );
    });
  });
}

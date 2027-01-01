import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/error/exceptions.dart';
import 'package:mediavore/features/search/data/datasources/media_remote_data_source.dart';
import 'package:mocktail/mocktail.dart';
import '../../../../helpers/fixture_reader.dart';
import '../../../../helpers/mocks.dart';

void main() {
  late MediaRemoteDataSource dataSource;
  late MockDio mockDio;

  setUp(() {
    mockDio = MockDio();
    dataSource = MediaRemoteDataSource(
      dio: mockDio,
      credentials: FakeTmdbCredentialStore('mock_token'),
      locale: FakeLocaleService(),
    );
  });

  group('searchMedia with Filters', () {
    const tQuery = 'Inception';
    final tResponse = {
      'results': [
        {
          'id': 1,
          'title': 'T',
          'media_type': 'movie',
          'overview': 'O',
          'release_date': '2023',
        },
      ],
    };

    test(
      'should not include ignored filter parameters in search query',
      () async {
        when(
          () => mockDio.get<dynamic>(
            any(),
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          ),
        ).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(),
            data: tResponse,
            statusCode: 200,
          ),
        );

        await dataSource.searchMedia(
          tQuery,
          genreIds: [28, 12],
          releaseYear: 2022,
          minRating: 8.0,
          type: MediaType.movie,
        );

        final captured =
            verify(
                  () => mockDio.get<dynamic>(
                    'https://api.themoviedb.org/3/search/movie',
                    queryParameters: captureAny(named: 'queryParameters'),
                    options: any(named: 'options'),
                  ),
                ).captured.first
                as Map<String, dynamic>;

        expect(captured['query'], tQuery);
        expect(captured['primary_release_year'], 2022);
        expect(captured.containsKey('with_genres'), isFalse);
        expect(captured.containsKey('vote_average.gte'), isFalse);
      },
    );
  });

  group('getTrendingMedia', () {
    void stubTrending() {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: jsonDecode(fixture('trending_all_week.json')),
          statusCode: 200,
        ),
      );
    }

    test('should call the weekly trending endpoint with the page', () async {
      stubTrending();

      await dataSource.getTrendingMedia(page: 2);

      verify(
        () => mockDio.get<dynamic>(
          'https://api.themoviedb.org/3/trending/all/week',
          queryParameters: any(
            named: 'queryParameters',
            that: containsPair('page', 2),
          ),
          options: any(named: 'options'),
        ),
      ).called(1);
    });

    test('should mix films and series and leave people out', () async {
      stubTrending();

      final result = await dataSource.getTrendingMedia();

      expect(result.map((item) => (item.id, item.mediaType)), [
        (1396, MediaType.tv),
        (157336, MediaType.movie),
      ]);
      expect(result.first.title, 'Breaking Bad');
      expect(result.first.posterPath, '/bb.jpg');
      expect(result.first.voteAverage, 8.9);
      expect(result.last.title, 'Interstellar');
      expect(result.last.releaseDate, '2014-11-05');
    });
  });

  group('discoverMedia', () {
    final tResponse = {
      'results': [
        {'id': 1, 'title': 'T', 'overview': 'O', 'release_date': '2023'},
      ],
    };

    test('should call correct discover endpoint based on type', () async {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: tResponse,
          statusCode: 200,
        ),
      );

      await dataSource.discoverMedia(type: MediaType.tv, genreIds: [18]);

      verify(
        () => mockDio.get<dynamic>(
          'https://api.themoviedb.org/3/discover/tv',
          queryParameters: any(
            named: 'queryParameters',
            that: containsPair('with_genres', '18'),
          ),
          options: any(named: 'options'),
        ),
      ).called(1);
    });
  });

  group('Enrichment Endpoints', () {
    final tMediaListResponse = {
      'results': [
        {'id': 1, 'title': 'T', 'overview': 'O', 'release_date': '2023'},
      ],
    };

    test('getSimilarMedia should return List<MediaItem>', () async {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: tMediaListResponse,
          statusCode: 200,
        ),
      );

      final result = await dataSource.getSimilarMedia(1, MediaType.movie);

      expect(result, isA<List<MediaItem>>());
      verify(
        () => mockDio.get<dynamic>(
          'https://api.themoviedb.org/3/movie/1/similar',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).called(1);
    });

    test('getWatchProviders should return results map', () async {
      final tProviders = {
        'results': {
          'US': {'flatrate': <dynamic>[]},
        },
      };
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: tProviders,
          statusCode: 200,
        ),
      );

      final result = await dataSource.getWatchProviders(1, MediaType.movie);

      expect(result['US'], isNotNull);
    });

    test('getVideos should return list of video maps', () async {
      final tVideos = {
        'results': [
          {'key': 'xyz', 'type': 'Trailer'},
        ],
      };
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: tVideos,
          statusCode: 200,
        ),
      );

      final result = await dataSource.getVideos(1, MediaType.movie);

      expect(result.first['key'], 'xyz');
    });

    test(
      'getPersonCredits should filter crew on Director and Creator, deduplicate and sort by date descending',
      () async {
        final tCredits = {
          'cast': [
            {
              'id': 101,
              'title': 'Older Film',
              'overview': 'Desc',
              'release_date': '2010-01-01',
              'media_type': 'movie',
            },
            {
              'id': 102,
              'title': 'Newer Film',
              'overview': 'Desc',
              'release_date': '2022-05-01',
              'media_type': 'movie',
            },
            {
              'id': 101,
              'title': 'Older Film Duplicate Role',
              'overview': 'Desc',
              'release_date': '2010-01-01',
              'media_type': 'movie',
            },
          ],
          'crew': [
            {
              'id': 201,
              'title': 'Directed Film 1',
              'job': 'Director',
              'release_date': '2015-06-01',
              'media_type': 'movie',
            },
            {
              'id': 202,
              'name': 'Created Series',
              'job': 'Creator',
              'first_air_date': '2020-09-01',
              'media_type': 'tv',
            },
            {
              'id': 203,
              'title': 'Producer Film (should be excluded)',
              'job': 'Producer',
              'release_date': '2021-01-01',
              'media_type': 'movie',
            },
            {
              'id': 201,
              'title': 'Directed Film 1 duplicate',
              'job': 'Director',
              'release_date': '2015-06-01',
              'media_type': 'movie',
            },
          ],
        };

        when(
          () => mockDio.get<dynamic>(
            'https://api.themoviedb.org/3/person/123/combined_credits',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          ),
        ).thenAnswer(
          (_) async => Response(
            requestOptions: RequestOptions(),
            data: tCredits,
            statusCode: 200,
          ),
        );

        final credits = await dataSource.getPersonCredits(123);

        // Cast deduplicated: 2 unique items
        expect(credits.cast.length, equals(2));
        // Sorted descending by date: Newer Film first
        expect(credits.cast[0].id, equals(102));
        expect(credits.cast[1].id, equals(101));

        // Crew filtered on Director and Creator: exactly 2 items (201 and 202)
        expect(credits.crew.length, equals(2));
        // Sorted descending by date: 2020 first, then 2015
        expect(credits.crew[0].id, equals(202));
        expect(credits.crew[0].title, equals('Created Series'));
        expect(credits.crew[1].id, equals(201));
        expect(credits.crew[1].title, equals('Directed Film 1'));
      },
    );

    test(
      'getActorDetails falls back to English biography if biography is empty',
      () async {
        final tFrPerson = {'id': 50, 'name': 'Jean Dupont', 'biography': ''};
        final tEnPerson = {
          'id': 50,
          'name': 'Jean Dupont',
          'biography': 'English biography fallback.',
        };

        when(
          () => mockDio.get<dynamic>(
            'https://api.themoviedb.org/3/person/50',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          ),
        ).thenAnswer((invocation) async {
          final queryParams =
              invocation.namedArguments[#queryParameters] as Map?;
          if (queryParams != null && queryParams['language'] == 'en-US') {
            return Response(
              requestOptions: RequestOptions(),
              data: tEnPerson,
              statusCode: 200,
            );
          }
          return Response(
            requestOptions: RequestOptions(),
            data: tFrPerson,
            statusCode: 200,
          );
        });

        final result = await dataSource.getActorDetails(50);
        expect(result.biography, equals('English biography fallback.'));
      },
    );
  });

  group('TMDB authentication', () {
    Future<(Map<String, dynamic>?, Options?)> captureRequest(
      String credential,
    ) async {
      final ds = MediaRemoteDataSource(
        dio: mockDio,
        credentials: FakeTmdbCredentialStore(credential),
        locale: FakeLocaleService(),
      );
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: {'results': <dynamic>[]},
          statusCode: 200,
        ),
      );
      await ds.getSimilarMedia(1, MediaType.movie);
      final captured = verify(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: captureAny(named: 'queryParameters'),
          options: captureAny(named: 'options'),
        ),
      ).captured;
      return (captured[0] as Map<String, dynamic>?, captured[1] as Options?);
    }

    test('should send a v4 token as Bearer header, not in the URL', () async {
      final (params, options) = await captureRequest('Bearer eyJ.token.sig');

      expect(params?.containsKey('api_key') ?? false, isFalse);
      expect(options?.headers?['Authorization'], 'Bearer eyJ.token.sig');
    });

    test('should send a v3 key as api_key query parameter', () async {
      const v3 = '0123456789abcdef0123456789abcdef';
      final (params, options) = await captureRequest(v3);

      expect(params?['api_key'], v3);
      expect(options?.headers?['Authorization'], isNull);
    });

    test('should throw ConfigurationException when no credential', () {
      final ds = MediaRemoteDataSource(
        dio: mockDio,
        credentials: FakeTmdbCredentialStore(),
        locale: FakeLocaleService(),
      );

      expect(
        () => ds.getSimilarMedia(1, MediaType.movie),
        throwsA(isA<ConfigurationException>()),
      );
    });
  });

  group('Error mapping', () {
    DioException dioError(DioExceptionType type, {int? statusCode}) =>
        DioException(
          requestOptions: RequestOptions(),
          type: type,
          response: statusCode == null
              ? null
              : Response(
                  requestOptions: RequestOptions(),
                  statusCode: statusCode,
                ),
        );

    void stubGetError(Object error) {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenThrow(error);
    }

    // Every endpoint, so a missing mapping in any of them is caught.
    final endpoints = <String, Future<Object?> Function(MediaRemoteDataSource)>{
      'searchMedia': (d) => d.searchMedia('q'),
      'getMediaItem': (d) => d.getMediaItem(1),
      'getSeasonDetails': (d) => d.getSeasonDetails(1, 1),
      'getMediaCredits': (d) => d.getMediaCredits(1),
      'getActorDetails': (d) => d.getActorDetails(1),
      'discover': (d) => d.discover(mediaType: 'movie'),
      'getActorMediaCredits': (d) => d.getActorMediaCredits(1),
      'getSimilarMedia': (d) => d.getSimilarMedia(1, MediaType.movie),
      'getCollectionParts': (d) => d.getCollectionParts(1),
      'getRecommendedMedia': (d) => d.getRecommendedMedia(1, MediaType.movie),
      'getWatchProviders': (d) => d.getWatchProviders(1, MediaType.movie),
      'getVideos': (d) => d.getVideos(1, MediaType.movie),
      'getTrendingMedia': (d) => d.getTrendingMedia(),
    };

    for (final entry in endpoints.entries) {
      group(entry.key, () {
        for (final type in [
          DioExceptionType.connectionTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.receiveTimeout,
          DioExceptionType.connectionError,
        ]) {
          test('should throw NetworkException on $type', () async {
            stubGetError(dioError(type));
            await expectLater(
              entry.value(dataSource),
              throwsA(isA<NetworkException>()),
            );
          });
        }

        test(
          'should throw ServerException with status code on bad response',
          () async {
            stubGetError(
              dioError(DioExceptionType.badResponse, statusCode: 404),
            );
            await expectLater(
              entry.value(dataSource),
              throwsA(
                isA<ServerException>().having(
                  (e) => e.statusCode,
                  'statusCode',
                  404,
                ),
              ),
            );
          },
        );

        test(
          'should throw ServerException without status code on cancel',
          () async {
            stubGetError(dioError(DioExceptionType.cancel));
            await expectLater(
              entry.value(dataSource),
              throwsA(
                isA<ServerException>().having(
                  (e) => e.statusCode,
                  'statusCode',
                  null,
                ),
              ),
            );
          },
        );

        test('should throw ParsingException on malformed payload', () async {
          when(
            () => mockDio.get<dynamic>(
              any(),
              queryParameters: any(named: 'queryParameters'),
              options: any(named: 'options'),
            ),
          ).thenAnswer(
            (_) async => Response(
              requestOptions: RequestOptions(),
              data: 'not json',
              statusCode: 200,
            ),
          );
          await expectLater(
            entry.value(dataSource),
            throwsA(isA<ParsingException>()),
          );
        });

        test(
          'should throw ConfigurationException when credential is missing',
          () async {
            final unconfigured = MediaRemoteDataSource(
              dio: mockDio,
              credentials: FakeTmdbCredentialStore(),
              locale: FakeLocaleService(),
            );
            await expectLater(
              entry.value(unconfigured),
              throwsA(isA<ConfigurationException>()),
            );
          },
        );
      });
    }
  });

  group('app language', () {
    late MediaRemoteDataSource frenchDataSource;

    void stubGet(Map<String, dynamic> Function(Map<String, dynamic>) data) {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((inv) async {
        final params = Map<String, dynamic>.from(
          inv.namedArguments[#queryParameters] as Map,
        );
        return Response(
          requestOptions: RequestOptions(),
          data: data(params),
          statusCode: 200,
        );
      });
    }

    List<Map<String, dynamic>> capturedParams() => verify(
      () => mockDio.get<dynamic>(
        any(),
        queryParameters: captureAny(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).captured.map((p) => Map<String, dynamic>.from(p as Map)).toList();

    setUp(() {
      frenchDataSource = MediaRemoteDataSource(
        dio: mockDio,
        credentials: FakeTmdbCredentialStore('mock_token'),
        locale: FakeLocaleService('fr-FR'),
      );
    });

    test('should send the app language on every request', () async {
      stubGet((_) => {'id': 1, 'title': 'T', 'overview': 'O'});

      await frenchDataSource.getMediaItem(1);
      await frenchDataSource.getSeasonDetails(1, 1);

      final params = capturedParams();
      expect(params, hasLength(2));
      for (final p in params) {
        expect(p['language'], 'fr-FR');
      }
    });

    test('should map the original-language filter for discover', () async {
      stubGet((_) => {'results': <dynamic>[]});

      await frenchDataSource.discoverMedia(originalLanguage: 'ja');

      final params = capturedParams().single;
      expect(params['with_original_language'], 'ja');
      expect(params['language'], 'fr-FR');
    });

    test('should filter search results by original language', () async {
      stubGet(
        (_) => {
          'results': [
            {'id': 1, 'title': 'A', 'original_language': 'ja'},
            {'id': 2, 'title': 'B', 'original_language': 'en'},
          ],
        },
      );

      final result = await frenchDataSource.searchMedia(
        'q',
        originalLanguage: 'ja',
        type: MediaType.movie,
      );

      expect(result.map((m) => m.id), [1]);
      expect(capturedParams().single['language'], 'fr-FR');
    });

    test('should fall back to the English overview when missing', () async {
      stubGet(
        (params) => {
          'id': 1,
          'title': 'Titre',
          'overview': params['language'] == 'en-US' ? 'English overview' : '',
        },
      );

      final item = await frenchDataSource.getMediaItem(1);

      expect(item.title, 'Titre');
      expect(item.overview, 'English overview');
      expect(capturedParams().map((p) => p['language']), ['fr-FR', 'en-US']);
    });

    test('should not refetch the overview in English', () async {
      stubGet((_) => {'id': 1, 'title': 'T', 'overview': ''});

      await dataSource.getMediaItem(1);

      expect(capturedParams(), hasLength(1));
    });
  });

  group('validateCredential', () {
    const v3 = '0123456789abcdef0123456789abcdef';
    const authUrl = 'https://api.themoviedb.org/3/authentication';

    void stubAuth(Future<Response<dynamic>> Function() answer) {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) => answer());
    }

    Future<Response<dynamic>> ok() async => Response(
      requestOptions: RequestOptions(path: authUrl),
      data: {'success': true},
      statusCode: 200,
    );

    test('should check the candidate key, not the stored one', () async {
      stubAuth(ok);

      await dataSource.validateCredential(' $v3 ');

      final captured = verify(
        () => mockDio.get<dynamic>(
          authUrl,
          queryParameters: captureAny(named: 'queryParameters'),
          options: captureAny(named: 'options'),
        ),
      ).captured;
      expect((captured[0] as Map<String, dynamic>)['api_key'], v3);
      expect(captured[1], isNull);
    });

    test('should send a v4 token as Bearer header', () async {
      stubAuth(ok);

      await dataSource.validateCredential('Bearer eyJ.token.sig');

      final captured = verify(
        () => mockDio.get<dynamic>(
          authUrl,
          queryParameters: captureAny(named: 'queryParameters'),
          options: captureAny(named: 'options'),
        ),
      ).captured;
      expect(
        (captured[0] as Map<String, dynamic>).containsKey('api_key'),
        isFalse,
      );
      expect(
        (captured[1] as Options).headers?['Authorization'],
        'Bearer eyJ.token.sig',
      );
    });

    test('should throw ServerException 401 when TMDB rejects the key', () {
      stubAuth(() async {
        final options = RequestOptions(path: authUrl);
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response(requestOptions: options, statusCode: 401),
        );
      });

      expect(
        () => dataSource.validateCredential('wrong'),
        throwsA(
          isA<ServerException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
    });

    test('should throw ConfigurationException for a blank key', () {
      expect(
        () => dataSource.validateCredential('   '),
        throwsA(isA<ConfigurationException>()),
      );
      verifyNever(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      );
    });
  });

  group('append_to_response (#212)', () {
    void stubGet(Map<String, dynamic> Function(Map<String, dynamic>) answer) {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((invocation) async {
        final params =
            invocation.namedArguments[#queryParameters] as Map<String, dynamic>;
        return Response(
          requestOptions: RequestOptions(),
          data: answer(params),
          statusCode: 200,
        );
      });
    }

    test('should fetch an item and its parts in one request', () async {
      stubGet(
        (_) => {
          'id': 5,
          'title': 'Movie',
          'overview': 'o',
          'credits': {
            'cast': [
              {'id': 1, 'name': 'A'},
            ],
            'crew': <dynamic>[],
          },
          'similar': {
            'results': [
              {'id': 6, 'title': 'S'},
            ],
          },
          'recommendations': {'results': <dynamic>[]},
          'watch/providers': {
            'results': {'FR': <String, dynamic>{}},
          },
          'videos': {
            'results': [
              {'key': 'k'},
            ],
          },
        },
      );

      final bundle = await dataSource.getMediaDetailsBundle(5);

      final params =
          verify(
                () => mockDio.get<dynamic>(
                  'https://api.themoviedb.org/3/movie/5',
                  queryParameters: captureAny(named: 'queryParameters'),
                  options: any(named: 'options'),
                ),
              ).captured.single
              as Map<String, dynamic>;
      expect(
        params['append_to_response'],
        'credits,similar,recommendations,watch/providers,videos',
      );
      expect(bundle.item.id, 5);
      expect(bundle.item.mediaType, MediaType.movie);
      expect((bundle.credits['cast'] as List).length, 1);
      expect(bundle.similar.single.id, 6);
      expect(bundle.similar.single.mediaType, MediaType.movie);
      expect(bundle.recommendations, isEmpty);
      expect(bundle.watchProviders.keys, ['FR']);
      expect(bundle.videos.single['key'], 'k');
    });

    test(
      'should fall back to empty parts when they are missing or malformed',
      () async {
        stubGet(
          (_) => {
            'id': 5,
            'name': 'Show',
            'overview': 'o',
            'similar': 'not a map',
            'videos': {'results': 42},
          },
        );

        final bundle = await dataSource.getMediaDetailsBundle(
          5,
          type: MediaType.tv,
        );

        expect(bundle.item.mediaType, MediaType.tv);
        expect(bundle.credits, {'cast': <dynamic>[], 'crew': <dynamic>[]});
        expect(bundle.similar, isEmpty);
        expect(bundle.recommendations, isEmpty);
        expect(bundle.watchProviders, isEmpty);
        expect(bundle.videos, isEmpty);
      },
    );

    test('should batch seasons by 20 per request', () async {
      stubGet((params) {
        final seasons = (params['append_to_response'] as String).split(',');
        return {
          'id': 9,
          for (final s in seasons)
            if (s != 'season/3')
              s: {'season_number': int.parse(s.substring(7))},
        };
      });

      final seasons = await dataSource.getSeasonsDetails(
        9,
        List.generate(25, (i) => i),
      );

      final calls = verify(
        () => mockDio.get<dynamic>(
          'https://api.themoviedb.org/3/tv/9',
          queryParameters: captureAny(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).captured.cast<Map<String, dynamic>>();
      expect(calls.length, 2);
      expect((calls[0]['append_to_response'] as String).split(',').length, 20);
      expect(
        calls[1]['append_to_response'],
        'season/20,season/21,season/22,'
        'season/23,season/24',
      );
      // A season TMDB does not return is absent, not an error.
      expect(seasons.keys, isNot(contains(3)));
      expect(seasons.length, 24);
      expect(seasons[24], {'season_number': 24});
    });
  });

  group('include_video_language', () {
    late MediaRemoteDataSource frenchDataSource;

    void stubGet(Map<String, dynamic> data) {
      when(
        () => mockDio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          data: data,
          statusCode: 200,
        ),
      );
    }

    Map<String, dynamic> singleCapturedParams() =>
        verify(
              () => mockDio.get<dynamic>(
                any(),
                queryParameters: captureAny(named: 'queryParameters'),
                options: any(named: 'options'),
              ),
            ).captured.single
            as Map<String, dynamic>;

    setUp(() {
      frenchDataSource = MediaRemoteDataSource(
        dio: mockDio,
        credentials: FakeTmdbCredentialStore('mock_token'),
        locale: FakeLocaleService('fr-FR'),
      );
    });

    test('getVideos should request the app language, English and no language '
        'when the app is English', () async {
      stubGet({'results': <dynamic>[]});

      await dataSource.getVideos(1, MediaType.movie);

      expect(singleCapturedParams()['include_video_language'], 'en,null');
    });

    test('getVideos should request the app language, English and no language '
        'when the app is French', () async {
      stubGet({'results': <dynamic>[]});

      await frenchDataSource.getVideos(1, MediaType.movie);

      expect(singleCapturedParams()['include_video_language'], 'fr,en,null');
    });

    test('getMediaDetailsBundle should request the app language, English and '
        'no language when the app is English', () async {
      stubGet({'id': 5, 'title': 'Movie', 'overview': 'o'});

      await dataSource.getMediaDetailsBundle(5);

      final params = singleCapturedParams();
      expect(params['include_video_language'], 'en,null');
      expect(
        params['append_to_response'],
        'credits,similar,recommendations,watch/providers,videos',
      );
    });

    test('getMediaDetailsBundle should request the app language, English and '
        'no language when the app is French', () async {
      stubGet({'id': 5, 'title': 'Movie', 'overview': 'o'});

      await frenchDataSource.getMediaDetailsBundle(5);

      expect(singleCapturedParams()['include_video_language'], 'fr,en,null');
    });
  });

  group('searchPeople', () {
    test('calls /search/person and parses results', () async {
      when(
        () => mockDio.get<dynamic>(
          'https://api.themoviedb.org/3/search/person',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(),
          statusCode: 200,
          data: {
            'results': [
              {
                'id': 100,
                'name': 'Denis Villeneuve',
                'profile_path': '/path.jpg',
                'known_for_department': 'Directing',
                'known_for': [
                  {'title': 'Dune'},
                ],
              },
            ],
          },
        ),
      );

      final results = await dataSource.searchPeople('Villeneuve');
      expect(results.length, 1);
      expect(results.first.name, 'Denis Villeneuve');
      expect(results.first.knownForDepartment, 'Directing');
      expect(results.first.knownForTitles, ['Dune']);

      verify(
        () => mockDio.get<dynamic>(
          'https://api.themoviedb.org/3/search/person',
          queryParameters: {
            'query': 'Villeneuve',
            'page': 1,
            'language': 'en-US',
          },
          options: any(named: 'options'),
        ),
      ).called(1);
    });
  });
}

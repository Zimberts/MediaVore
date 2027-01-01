import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:mediavore/core/domain/entities/actor_details.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/person_summary.dart';
import 'package:mediavore/core/error/exceptions.dart';
import 'package:mediavore/core/l10n/app_language.dart';
import 'package:mediavore/core/l10n/locale_service.dart';
import 'package:mediavore/core/network/dio_error_mapper.dart' as dio_mapper;
import 'package:mediavore/core/security/tmdb_credential_store.dart';
import 'package:mediavore/features/search/domain/entities/search_filters.dart';

/// Handles data fetching from the TMDB API.
@lazySingleton
class MediaRemoteDataSource {
  final Dio dio;
  final TmdbCredentialStore credentials;

  /// Supplies the `language` sent with every TMDB request.
  final LocaleService locale;

  /// Strips an optional `Bearer ` prefix from a pasted credential.
  static String _normalizeCredential(String raw) {
    final trimmed = raw.trim();
    if (trimmed.toLowerCase().startsWith('bearer ')) {
      return trimmed.substring(7).trim();
    }
    return trimmed;
  }

  bool _isV3ApiKey(String credential) =>
      RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(credential);

  /// GETs [url] authenticated with the stored credential, or with
  /// [credential] when given (used to check a key before saving it).
  Future<Response<dynamic>> _tmdbGet(
    String url, {
    Map<String, dynamic>? queryParameters,
    String? credential,
  }) {
    final apiCredential = _normalizeCredential(
      credential ?? credentials.credential,
    );
    if (apiCredential.isEmpty) {
      throw const ConfigurationException(
        'TMDB API credential is missing. Add a v3 API key or v4 read token in Settings.',
      );
    }

    final params = <String, dynamic>{
      'language': locale.tmdbLanguage,
      ...?queryParameters,
    };
    final useV3ApiKey = _isV3ApiKey(apiCredential);

    if (useV3ApiKey) {
      params['api_key'] = apiCredential;
    }

    final options = useV3ApiKey
        ? null
        : Options(headers: {'Authorization': 'Bearer $apiCredential'});

    return dio.get(
      url,
      queryParameters: params.isEmpty ? null : params,
      options: options,
    );
  }

  /// Creates a new instance of [MediaRemoteDataSource].
  ///
  /// Requires a [Dio] to make network requests, a [TmdbCredentialStore]
  /// holding the TMDB credential and a [LocaleService] for the response
  /// language.
  @factoryMethod
  factory MediaRemoteDataSource({
    required Dio dio,
    required TmdbCredentialStore credentials,
    required LocaleService locale,
  }) {
    return MediaRemoteDataSource._internal(
      dio: dio,
      credentials: credentials,
      locale: locale,
    );
  }

  MediaRemoteDataSource._internal({
    required this.dio,
    required this.credentials,
    required this.locale,
  });

  /// Maps a [DioException] to the matching [AppException].
  ///
  /// Timeouts and connection failures become [NetworkException]; HTTP error
  /// responses become [ServerException] with the status code; anything else
  /// (cancel, bad certificate, unknown) becomes [ServerException] without one.
  @visibleForTesting
  static AppException mapDioException(DioException e, String action) =>
      dio_mapper.mapDioException(e, action);

  /// Runs [request] and normalizes failures into [AppException]s.
  ///
  /// [DioException]s go through [mapDioException]; [AppException]s are
  /// rethrown unchanged; any other error is a [ParsingException].
  Future<T> _guard<T>(String action, Future<T> Function() request) =>
      dio_mapper.guardDioRequest(action, request);

  /// Checks [credential] (v3 API key or v4 read token) against TMDB's
  /// `/authentication` endpoint without storing it.
  ///
  /// Completes when TMDB accepts it. Throws [ConfigurationException] when it
  /// is empty, [ServerException] with status 401 when TMDB rejects it, and
  /// [NetworkException] when TMDB can't be reached.
  Future<void> validateCredential(String credential) {
    return _guard('validating the TMDB credential', () async {
      await _tmdbGet(
        'https://api.themoviedb.org/3/authentication',
        credential: credential,
      );
    });
  }

  /// Searches for movies and series on the TMDB API, supporting optional filters.
  Future<List<MediaItem>> searchMedia(
    String query, {
    int page = 1,
    List<int>? genreIds,
    int? releaseYear,
    double? minRating,
    String? originalLanguage,
    MediaType? type,
  }) {
    final path = (type == MediaType.tv) ? 'tv' : 'movie';
    return _guard('searching', () async {
      final params = <String, dynamic>{'query': query, 'page': page};
      if (releaseYear != null) {
        if (type == MediaType.movie) {
          params['primary_release_year'] = releaseYear;
        } else {
          params['first_air_date_year'] = releaseYear;
        }
      }

      debugPrint('[Remote] searchMedia -> /search/$path params=$params');
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/search/$path',
        queryParameters: params,
      );

      final results = (response.data as Map)['results'] as List<dynamic>;
      // Not enriched here: MediaRepositoryImpl enriches cache-first with
      // bounded concurrency.
      return results
          .map((m) => Map<String, dynamic>.from(m as Map))
          // /search has no `with_original_language`; filter client-side.
          .where(
            (data) =>
                originalLanguage == null ||
                data['original_language'] == originalLanguage,
          )
          .map((data) {
            if (data['media_type'] == null) data['media_type'] = path;
            return MediaItem.fromJson(data);
          })
          .toList();
    });
  }

  /// Searches for people (actors, directors, etc.) via `/search/person`.
  Future<List<PersonSummary>> searchPeople(String query, {int page = 1}) {
    return _guard('searching people', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/search/person',
        queryParameters: {'query': query, 'page': page},
      );

      final results =
          ((response.data as Map)['results'] as List<dynamic>?) ?? const [];
      return results
          .map(
            (m) => PersonSummary.fromJson(Map<String, dynamic>.from(m as Map)),
          )
          .toList();
    });
  }

  /// Centralized guard ensuring manual media IDs (`id < 0`) never reach TMDB.
  static void _assertTmdbId(int id, String action) {
    if (id < 0) {
      throw InvalidMediaIdException(
        'Cannot $action on TMDB for manual media (id=$id)',
      );
    }
  }

  /// Comma-separated `include_video_language` value sent with video
  /// requests: the app language first, then English, then `null` for videos
  /// without an ISO code. English alone when the app is already in English,
  /// so the value has no duplicate entry.
  String get _includeVideoLanguage {
    final code = locale.languageCode;
    return code == englishLanguage.code
        ? '${englishLanguage.code},null'
        : '$code,${englishLanguage.code},null';
  }

  /// Fetches the details for a single media item from the TMDB API.
  Future<MediaItem> getMediaItem(int id, {MediaType type = MediaType.movie}) {
    _assertTmdbId(id, 'fetching details');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching details', () async {
      final url = 'https://api.themoviedb.org/3/$path/$id';
      final response = await _tmdbGet(url);
      final data = Map<String, dynamic>.from(response.data as Map);
      data['media_type'] = path;
      await _fillMissingOverview(url, data);
      return MediaItem.fromJson(data);
    });
  }

  /// Sub-resources fetched with the item by [getMediaDetailsBundle], through
  /// TMDB's `append_to_response` (one request instead of six).
  static const List<String> detailsAppendedResources = [
    'credits',
    'similar',
    'recommendations',
    'watch/providers',
    'videos',
  ];

  /// TMDB accepts at most 20 `append_to_response` entries per request.
  static const int maxAppendedResponses = 20;

  /// Fetches a media item with its credits, similar titles,
  /// recommendations, watch providers and videos in one request
  /// (`append_to_response`).
  ///
  /// Only the item is required: a missing or malformed appended part falls
  /// back to an empty value, as the separate optional requests did.
  Future<MediaDetailsBundle> getMediaDetailsBundle(
    int id, {
    MediaType type = MediaType.movie,
  }) {
    _assertTmdbId(id, 'fetching details bundle');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching details', () async {
      final url = 'https://api.themoviedb.org/3/$path/$id';
      final response = await _tmdbGet(
        url,
        queryParameters: {
          'append_to_response': detailsAppendedResources.join(','),
          'include_video_language': _includeVideoLanguage,
        },
      );
      final data = Map<String, dynamic>.from(response.data as Map);
      final appended = {
        for (final key in detailsAppendedResources) key: data.remove(key),
      };
      data['media_type'] = path;
      await _fillMissingOverview(url, data);

      T part<T>(String key, T Function(dynamic raw) parse, T fallback) {
        final raw = appended[key];
        if (raw == null) return fallback;
        try {
          return parse(raw);
        } catch (e) {
          debugPrint('[Remote] Appended $key unreadable for $url: $e');
          return fallback;
        }
      }

      return MediaDetailsBundle(
        item: MediaItem.fromJson(data),
        credits: part('credits', (raw) {
          final map = Map<String, dynamic>.from(raw as Map);
          if (data['created_by'] is List &&
              (data['created_by'] as List).isNotEmpty) {
            final existingCrew = List<dynamic>.of(
              map['crew'] as List<dynamic>? ?? const [],
            );
            for (final creator in (data['created_by'] as List)) {
              if (creator is Map) {
                existingCrew.insert(0, {
                  'id': creator['id'],
                  'name': creator['name'],
                  'job': 'Creator',
                  'profile_path': creator['profile_path'],
                });
              }
            }
            map['crew'] = existingCrew;
          }
          return map;
        }, {'cast': <dynamic>[], 'crew': <dynamic>[]}),
        similar: part(
          'similar',
          (raw) =>
              _parseResults((raw as Map)['results'] as List<dynamic>, path),
          [],
        ),
        recommendations: part(
          'recommendations',
          (raw) =>
              _parseResults((raw as Map)['results'] as List<dynamic>, path),
          [],
        ),
        watchProviders: part(
          'watch/providers',
          (raw) => Map<String, dynamic>.from((raw as Map)['results'] as Map),
          {},
        ),
        videos: part(
          'videos',
          (raw) => ((raw as Map)['results'] as List<dynamic>)
              .map((v) => Map<String, dynamic>.from(v as Map))
              .toList(),
          [],
        ),
      );
    });
  }

  /// Fetches several seasons of a show with `append_to_response`, at most
  /// [maxAppendedResponses] seasons per request. Seasons TMDB does not return
  /// are absent from the result.
  Future<Map<int, Map<String, dynamic>>> getSeasonsDetails(
    int tvId,
    List<int> seasonNumbers,
  ) {
    _assertTmdbId(tvId, 'fetching season details');
    return _guard('fetching season details', () async {
      final seasons = <int, Map<String, dynamic>>{};
      for (var i = 0; i < seasonNumbers.length; i += maxAppendedResponses) {
        final batch = seasonNumbers.skip(i).take(maxAppendedResponses);
        final response = await _tmdbGet(
          'https://api.themoviedb.org/3/tv/$tvId',
          queryParameters: {
            'append_to_response': batch.map((n) => 'season/$n').join(','),
          },
        );
        final data = response.data as Map;
        for (final n in batch) {
          final season = data['season/$n'];
          if (season is Map) seasons[n] = Map<String, dynamic>.from(season);
        }
      }
      return seasons;
    });
  }

  /// Parses a TMDB result list, defaulting `media_type` to [path].
  static List<MediaItem> _parseResults(List<dynamic> results, String path) {
    return results.map((m) {
      final data = Map<String, dynamic>.from(m as Map);
      if (data['media_type'] == null) data['media_type'] = path;
      return MediaItem.fromJson(data);
    }).toList();
  }

  /// TMDB returns an empty overview when it has no translation; fall back to
  /// the English one so the details page isn't blank.
  Future<void> _fillMissingOverview(
    String url,
    Map<String, dynamic> data,
  ) async {
    final overview = data['overview'] as String?;
    if (overview != null && overview.trim().isNotEmpty) return;
    if (locale.tmdbLanguage == fallbackAppLanguage.tmdbTag) return;
    try {
      final fallback = await _tmdbGet(
        url,
        queryParameters: {'language': fallbackAppLanguage.tmdbTag},
      );
      final fallbackOverview = (fallback.data as Map)['overview'] as String?;
      if (fallbackOverview != null && fallbackOverview.isNotEmpty) {
        data['overview'] = fallbackOverview;
      }
    } catch (e) {
      debugPrint('[Remote] Overview fallback failed for $url: $e');
    }
  }

  Future<void> _fillMissingBiography(
    String url,
    Map<String, dynamic> data,
  ) async {
    final bio = data['biography'] as String?;
    if (bio != null && bio.trim().isNotEmpty) return;
    if (locale.tmdbLanguage == fallbackAppLanguage.tmdbTag) return;
    try {
      final fallback = await _tmdbGet(
        url,
        queryParameters: {'language': fallbackAppLanguage.tmdbTag},
      );
      final fallbackBio = (fallback.data as Map)['biography'] as String?;
      if (fallbackBio != null && fallbackBio.isNotEmpty) {
        data['biography'] = fallbackBio;
      }
    } catch (e) {
      debugPrint('[Remote] Biography fallback failed for $url: $e');
    }
  }

  /// Fetches the details for a TV season from the TMDB API.
  Future<Map<String, dynamic>> getSeasonDetails(int tvId, int seasonNumber) {
    _assertTmdbId(tvId, 'fetching season details');
    return _guard('fetching season details', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/tv/$tvId/season/$seasonNumber',
      );
      return response.data as Map<String, dynamic>;
    });
  }

  /// Fetches the credits for a single media item from the TMDB API.
  Future<Map<String, dynamic>> getMediaCredits(
    int id, {
    MediaType type = MediaType.movie,
  }) {
    _assertTmdbId(id, 'fetching credits');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching credits', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/$path/$id/credits',
      );
      return response.data as Map<String, dynamic>;
    });
  }

  /// Fetches the details for an actor from the TMDB API.
  Future<ActorDetails> getActorDetails(int actorId) {
    return _guard('fetching actor details', () async {
      final url = 'https://api.themoviedb.org/3/person/$actorId';
      final response = await _tmdbGet(url);
      final data = Map<String, dynamic>.from(response.data as Map);
      await _fillMissingBiography(url, data);
      return ActorDetails.fromJson(data);
    });
  }

  /// Discover movies or TV using TMDb discover endpoint.
  /// [mediaType] should be 'movie' or 'tv'.
  Future<List<MediaItem>> discover({
    required String mediaType,
    String? sortBy,
    int page = 1,
    int? year,
    String? withGenres,
    double? minRating,
    String? originalLanguage,
  }) {
    final path = mediaType == 'tv' ? 'tv' : 'movie';
    return _guard('discovering', () async {
      final params = <String, dynamic>{'page': page};
      if (sortBy != null) params['sort_by'] = sortBy;
      if (year != null) {
        if (mediaType == 'movie') {
          params['primary_release_year'] = year;
        } else {
          params['first_air_date_year'] = year;
        }
      }
      if (withGenres != null) params['with_genres'] = withGenres;
      if (minRating != null) params['vote_average.gte'] = minRating;
      if (originalLanguage != null) {
        params['with_original_language'] = originalLanguage;
      }

      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/discover/$path',
        queryParameters: params,
      );

      final results = (response.data as Map)['results'] as List<dynamic>;
      // Not enriched here: MediaRepositoryImpl enriches cache-first with
      // bounded concurrency.
      return results
          .map((m) {
            final data = Map<String, dynamic>.from(m as Map);
            if (data['media_type'] == null) data['media_type'] = path;
            return MediaItem.fromJson(data);
          })
          .where(
            (m) =>
                m.mediaType == MediaType.movie || m.mediaType == MediaType.tv,
          )
          .toList();
    });
  }

  /// Films and series trending this week, mixed (`/trending/all/week`).
  ///
  /// People, which TMDB mixes in, are left out. Not enriched here, like
  /// [discover].
  Future<List<MediaItem>> getTrendingMedia({int page = 1}) {
    return _guard('fetching trending media', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/trending/all/week',
        queryParameters: {'page': page},
      );
      final results =
          ((response.data as Map)['results'] as List<dynamic>?) ?? const [];
      return results
          .map((m) => MediaItem.fromJson(Map<String, dynamic>.from(m as Map)))
          .where(
            (m) =>
                m.mediaType == MediaType.movie || m.mediaType == MediaType.tv,
          )
          .toList();
    });
  }

  /// Fetches the movie and TV credits for a person, returning cast and crew
  /// (filtered on Director and Creator) deduplicated by media id.
  Future<({List<MediaItem> cast, List<MediaItem> crew})> getPersonCredits(
    int personId,
  ) {
    return _guard('fetching person credits', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/person/$personId/combined_credits',
      );
      final data = response.data as Map;
      final castRaw = (data['cast'] as List?) ?? const [];
      final crewRaw = (data['crew'] as List?) ?? const [];

      final cast = _parseAndDeduplicateCredits(castRaw);
      final crew = _parseAndDeduplicateCredits(
        crewRaw.where((c) {
          if (c is! Map) return false;
          final job = c['job'] as String?;
          return job == 'Director' || job == 'Creator';
        }).toList(),
      );

      return (cast: cast, crew: crew);
    });
  }

  static List<MediaItem> _parseAndDeduplicateCredits(List<dynamic> rawList) {
    final seenIds = <int>{};
    final items = <MediaItem>[];
    for (final raw in rawList) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final id = map['id'] as int?;
      if (id == null || seenIds.contains(id)) continue;
      seenIds.add(id);
      items.add(MediaItem.fromJson(map));
    }
    items.sort((a, b) {
      if (a.releaseDate.isEmpty && b.releaseDate.isEmpty) return 0;
      if (a.releaseDate.isEmpty) return 1;
      if (b.releaseDate.isEmpty) return -1;
      return b.releaseDate.compareTo(a.releaseDate);
    });
    return items;
  }

  /// Fetches the movies an actor has been in.
  Future<List<MediaItem>> getActorMediaCredits(int actorId) async {
    final credits = await getPersonCredits(actorId);
    return credits.cast;
  }

  /// Backwards-compatible wrapper for discover with filter naming used elsewhere.
  Future<List<MediaItem>> discoverMedia({
    int page = 1,
    SearchFilters? filters,
    List<int>? genreIds,
    int? releaseYear,
    double? minRating,
    String? originalLanguage,
    MediaType type = MediaType.movie,
    String sortBy = 'popularity.desc',
    bool genresMatchAny = false,
  }) async {
    final mediaType = type == MediaType.tv ? 'tv' : 'movie';
    if (filters != null) {
      final params = filters.toDiscoverParams(
        type,
        page: page,
        originalLanguage: originalLanguage,
        genresMatchAny: genresMatchAny,
      );
      return _guard('discovering', () async {
        final response = await _tmdbGet(
          'https://api.themoviedb.org/3/discover/$mediaType',
          queryParameters: params,
        );
        final results = (response.data as Map)['results'] as List<dynamic>;
        return results
            .map((m) {
              final data = Map<String, dynamic>.from(m as Map);
              if (data['media_type'] == null) data['media_type'] = mediaType;
              return MediaItem.fromJson(data);
            })
            .where(
              (m) =>
                  m.mediaType == MediaType.movie || m.mediaType == MediaType.tv,
            )
            .toList();
      });
    }

    return await discover(
      mediaType: mediaType,
      sortBy: sortBy,
      page: page,
      year: releaseYear,
      withGenres: genreIds != null && genreIds.isNotEmpty
          ? genreIds.join(',')
          : null,
      minRating: minRating,
      originalLanguage: originalLanguage,
    );
  }

  Future<List<MediaItem>> getSimilarMedia(int id, MediaType type) {
    _assertTmdbId(id, 'fetching similar media');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching similar media', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/$path/$id/similar',
      );
      return _parseResults((response.data as Map)['results'] as List, path);
    });
  }

  /// Fetches the parts of a collection (saga) by collection id.
  Future<List<MediaItem>> getCollectionParts(int collectionId) {
    return _guard('fetching collection parts', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/collection/$collectionId',
      );
      final results =
          ((response.data as Map)['parts'] as List<dynamic>?) ?? const [];
      return results.map((m) {
        final data = Map<String, dynamic>.from(m as Map);
        if (data['media_type'] == null) data['media_type'] = 'movie';
        return MediaItem.fromJson(data);
      }).toList();
    });
  }

  Future<List<MediaItem>> getRecommendedMedia(int id, MediaType type) {
    _assertTmdbId(id, 'fetching recommendations');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching recommendations', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/$path/$id/recommendations',
      );
      return _parseResults((response.data as Map)['results'] as List, path);
    });
  }

  Future<Map<String, dynamic>> getWatchProviders(int id, MediaType type) {
    _assertTmdbId(id, 'fetching watch providers');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching watch providers', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/$path/$id/watch/providers',
      );
      return (response.data as Map)['results'] as Map<String, dynamic>;
    });
  }

  Future<List<Map<String, dynamic>>> getVideos(int id, MediaType type) {
    _assertTmdbId(id, 'fetching videos');
    final path = type == MediaType.tv ? 'tv' : 'movie';
    return _guard('fetching videos', () async {
      final response = await _tmdbGet(
        'https://api.themoviedb.org/3/$path/$id/videos',
        queryParameters: {'include_video_language': _includeVideoLanguage},
      );
      final results = (response.data as Map)['results'] as List<dynamic>;
      return results.cast<Map<String, dynamic>>();
    });
  }
}

/// A media item and the sub-resources fetched with it by
/// [MediaRemoteDataSource.getMediaDetailsBundle].
class MediaDetailsBundle {
  final MediaItem item;

  /// Raw `/credits` payload (`cast`, `crew`).
  final Map<String, dynamic> credits;
  final List<MediaItem> similar;
  final List<MediaItem> recommendations;

  /// `/watch/providers` results, keyed by country.
  final Map<String, dynamic> watchProviders;
  final List<Map<String, dynamic>> videos;

  const MediaDetailsBundle({
    required this.item,
    required this.credits,
    required this.similar,
    required this.recommendations,
    required this.watchProviders,
    required this.videos,
  });
}

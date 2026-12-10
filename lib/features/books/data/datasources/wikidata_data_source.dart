import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:mediavore/core/network/dio_error_mapper.dart';
import 'package:mediavore/core/network/wikidata_dio.dart';
import 'package:mediavore/core/utils/json_maps.dart';
import 'package:mediavore/features/books/data/models/wikidata_models.dart';

/// Queries Wikidata's SPARQL endpoint for book adaptations.
///
/// TMDB does not expose the source book of a film or series; Wikidata does,
/// without an API key: `P4947` (TMDB movie id), `P4983` (TMDB TV series id),
/// `P144` ("based on"), `P648` (Open Library id), `P212` (ISBN-13) and `P577`
/// (publication date).
@lazySingleton
class WikidataDataSource {
  static const String _sparqlPath = '/sparql';

  final Dio dio;

  WikidataDataSource(@Named(wikidataDioName) this.dio);

  /// Books a film or series is based on.
  ///
  /// [language] is an ISO 639-1 code; labels fall back to English.
  Future<List<WikidataBook>> findSourceBooks({
    required int tmdbId,
    required bool isTv,
    String language = 'en',
  }) {
    final query = buildSourceBooksQuery(
      tmdbId: tmdbId,
      isTv: isTv,
      language: language,
    );
    return _runQuery(query, parseSourceBooks);
  }

  /// Films and series based on a book, matched by Open Library work id or
  /// ISBN-13.
  ///
  /// [language] is an ISO 639-1 code; labels fall back to English.
  Future<List<WikidataAdaptation>> findAdaptations({
    String? openLibraryWorkId,
    String? isbn13,
    String language = 'en',
  }) {
    final query = buildAdaptationsQuery(
      openLibraryWorkId: openLibraryWorkId,
      isbn13: isbn13,
      language: language,
    );
    if (query == null) return Future.value(const []);
    return _runQuery(query, parseAdaptations);
  }

  Future<List<T>> _runQuery<T>(
    String query,
    List<T> Function(Object? payload) parse,
  ) {
    return guardDioRequest('querying Wikidata', () async {
      final response = await dio.get<dynamic>(
        _sparqlPath,
        queryParameters: {'query': query, 'format': 'json'},
      );
      return parse(response.data);
    });
  }

  /// SPARQL query for the books a film or series is based on.
  @visibleForTesting
  static String buildSourceBooksQuery({
    required int tmdbId,
    required bool isTv,
    String language = 'en',
  }) {
    final property = isTv ? 'P4983' : 'P4947';
    return '''
SELECT DISTINCT ?book ?bookLabel ?olKey ?isbn13 ?year WHERE {
  ?work wdt:$property $tmdbId .
  ?work wdt:P144 ?book .
  OPTIONAL { ?book wdt:P648 ?olKey . }
  OPTIONAL { ?book wdt:P212 ?isbn13 . }
  OPTIONAL { ?book wdt:P577 ?date . BIND(YEAR(?date) AS ?year) }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "${_labelLanguages(language)}". }
}
''';
  }

  /// SPARQL query for the films and series based on a book. Returns `null`
  /// when neither an Open Library work id nor an ISBN-13 is known.
  @visibleForTesting
  static String? buildAdaptationsQuery({
    String? openLibraryWorkId,
    String? isbn13,
    String language = 'en',
  }) {
    final conditions = <String>[
      if (_isNotBlank(openLibraryWorkId))
        '{ ?book wdt:P648 ${_stringLiteral(openLibraryWorkId!.trim())} }',
      if (_isNotBlank(isbn13))
        '{ ?book wdt:P212 ${_stringLiteral(isbn13!.trim())} }',
    ];
    if (conditions.isEmpty) return null;
    return '''
SELECT DISTINCT ?film ?filmLabel ?movieId ?tvId ?year WHERE {
  ?film wdt:P144 ?book .
  ${conditions.join(' UNION ')}
  OPTIONAL { ?film wdt:P4947 ?movieId . }
  OPTIONAL { ?film wdt:P4983 ?tvId . }
  OPTIONAL { ?film wdt:P577 ?date . BIND(YEAR(?date) AS ?year) }
  FILTER(BOUND(?movieId) || BOUND(?tvId))
  SERVICE wikibase:label { bd:serviceParam wikibase:language "${_labelLanguages(language)}". }
}
''';
  }

  /// Parses a `wikibase:label` SPARQL result into source books, one per book
  /// entity, keeping the first work/edition key, ISBN and year.
  @visibleForTesting
  static List<WikidataBook> parseSourceBooks(Object? payload) {
    final bindings = _bindingsOf(payload);
    final books = <String, _SourceBookBuilder>{};
    for (final binding in bindings) {
      final entity = _valueOf(binding, 'book');
      if (entity == null) continue;
      final builder = books.putIfAbsent(entity, _SourceBookBuilder.new);
      builder.label ??= _valueOf(binding, 'bookLabel');
      final openLibrary = _valueOf(binding, 'olKey');
      if (openLibrary != null) {
        if (openLibrary.endsWith('W')) {
          builder.workId ??= openLibrary;
        } else if (openLibrary.endsWith('M')) {
          builder.editionId ??= openLibrary;
        }
      }
      builder.isbn13 ??= _valueOf(binding, 'isbn13');
      builder.year ??= int.tryParse(_valueOf(binding, 'year') ?? '');
    }
    return [
      for (final builder in books.values)
        WikidataBook(
          label: builder.label ?? '',
          openLibraryWorkId: builder.workId,
          openLibraryEditionId: builder.editionId,
          isbn13: builder.isbn13,
          year: builder.year,
        ),
    ];
  }

  /// Parses a SPARQL result into films and series with a TMDB id, deduplicated
  /// by `(tmdbId, isTv)` and skipping rows that carry no TMDB id.
  @visibleForTesting
  static List<WikidataAdaptation> parseAdaptations(Object? payload) {
    final adaptations = <String, WikidataAdaptation>{};
    for (final binding in _bindingsOf(payload)) {
      final movieId = int.tryParse(_valueOf(binding, 'movieId') ?? '');
      final tvId = int.tryParse(_valueOf(binding, 'tvId') ?? '');
      final WikidataAdaptation adaptation;
      if (movieId != null && movieId > 0) {
        adaptation = _adaptationFrom(binding, tmdbId: movieId, isTv: false);
      } else if (tvId != null && tvId > 0) {
        adaptation = _adaptationFrom(binding, tmdbId: tvId, isTv: true);
      } else {
        continue;
      }
      final key = '${adaptation.tmdbId}:${adaptation.isTv}';
      adaptations.putIfAbsent(key, () => adaptation);
    }
    return adaptations.values.toList();
  }

  static WikidataAdaptation _adaptationFrom(
    Map<String, dynamic> binding, {
    required int tmdbId,
    required bool isTv,
  }) => WikidataAdaptation(
    tmdbId: tmdbId,
    isTv: isTv,
    label: _valueOf(binding, 'filmLabel'),
    year: int.tryParse(_valueOf(binding, 'year') ?? ''),
  );

  static List<Map<String, dynamic>> _bindingsOf(Object? payload) {
    final data = jsonObject(payload);
    if (data == null) return const [];
    return jsonObjectList(jsonObject(data['results'])?['bindings']);
  }

  static String? _valueOf(Map<String, dynamic> binding, String variable) {
    final value = jsonObject(binding[variable])?['value'];
    return value is String && value.isNotEmpty ? value : null;
  }

  static bool _isNotBlank(String? value) =>
      value != null && value.trim().isNotEmpty;

  /// `"fr,en"` with the requested language first and English as fallback.
  static String _labelLanguages(String language) {
    final code = language.trim().toLowerCase();
    if (code.isEmpty || code == 'en') return 'en';
    return '${_escapeString(code)},en';
  }

  /// Escapes a SPARQL string literal (quotes, backslashes, newlines).
  static String _stringLiteral(String value) => '"${_escapeString(value)}"';

  static String _escapeString(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');
}

class _SourceBookBuilder {
  String? label;
  String? workId;
  String? editionId;
  String? isbn13;
  int? year;
}

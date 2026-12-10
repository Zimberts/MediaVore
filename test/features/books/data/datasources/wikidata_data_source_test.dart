import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/books/data/datasources/wikidata_data_source.dart';
import 'package:mediavore/features/books/data/models/wikidata_models.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fixture_reader.dart';
import '../../../../helpers/mocks.dart';

void main() {
  group('buildSourceBooksQuery', () {
    test('should query the TMDB movie id of a film', () {
      final query = WikidataDataSource.buildSourceBooksQuery(
        tmdbId: 841,
        isTv: false,
      );
      expect(query, contains('wdt:P4947 841 .'));
      expect(query, contains('?work wdt:P144 ?book .'));
      expect(query, contains('OPTIONAL { ?book wdt:P648 ?olKey . }'));
      expect(query, contains('OPTIONAL { ?book wdt:P212 ?isbn13 . }'));
      expect(
        query,
        contains(
          'OPTIONAL { ?book wdt:P577 ?date . BIND(YEAR(?date) AS ?year) }',
        ),
      );
      expect(query, contains('wikibase:language "en".'));
    });

    test('should query the TMDB TV series id of a series', () {
      final query = WikidataDataSource.buildSourceBooksQuery(
        tmdbId: 19566,
        isTv: true,
      );
      expect(query, contains('wdt:P4983 19566 .'));
    });

    test(
      'should put the requested language first with English as fallback',
      () {
        final query = WikidataDataSource.buildSourceBooksQuery(
          tmdbId: 841,
          isTv: false,
          language: 'fr',
        );
        expect(query, contains('wikibase:language "fr,en".'));
        expect(query, isNot(contains('fr,en,en')));
      },
    );
  });

  group('buildAdaptationsQuery', () {
    test('should return null when neither a work id nor an ISBN is known', () {
      expect(WikidataDataSource.buildAdaptationsQuery(), isNull);
      expect(
        WikidataDataSource.buildAdaptationsQuery(
          openLibraryWorkId: '  ',
          isbn13: '',
        ),
        isNull,
      );
    });

    test('should match a book by its Open Library work id', () {
      final query = WikidataDataSource.buildAdaptationsQuery(
        openLibraryWorkId: 'OL893415W',
      );
      expect(query, contains('{ ?book wdt:P648 "OL893415W" }'));
      expect(query, contains('OPTIONAL { ?film wdt:P4947 ?movieId . }'));
      expect(query, contains('OPTIONAL { ?film wdt:P4983 ?tvId . }'));
      expect(query, contains('FILTER(BOUND(?movieId) || BOUND(?tvId))'));
      expect(query, contains('?film wdt:P144 ?book .'));
    });

    test('should UNION the work id and ISBN conditions', () {
      final query = WikidataDataSource.buildAdaptationsQuery(
        openLibraryWorkId: 'OL893415W',
        isbn13: '9780441172719',
      );
      expect(
        query,
        contains(
          '{ ?book wdt:P648 "OL893415W" } UNION '
          '{ ?book wdt:P212 "9780441172719" }',
        ),
      );
    });

    test('should trim ids before quoting them', () {
      final query = WikidataDataSource.buildAdaptationsQuery(
        openLibraryWorkId: '  OL893415W ',
        isbn13: ' 9780441172719',
      );
      expect(query, contains('"OL893415W"'));
      expect(query, contains('"9780441172719"'));
    });

    test('should escape quotes and backslashes inside literals', () {
      final query = WikidataDataSource.buildAdaptationsQuery(
        isbn13: '978"0\\1',
      );
      expect(query, contains(r'{ ?book wdt:P212 "978\"0\\1" }'));
    });
  });

  group('parseAdaptations', () {
    test('should return no adaptations for a null or empty payload', () {
      expect(WikidataDataSource.parseAdaptations(null), isEmpty);
      expect(
        WikidataDataSource.parseAdaptations({'results': <dynamic>{}}),
        isEmpty,
      );
      expect(WikidataDataSource.parseAdaptations('not a map'), isEmpty);
    });

    test('should parse films and series, skipping rows without a TMDB id', () {
      final payload = jsonDecode(fixture('wikidata/adaptations_fwd.json'));
      final adaptations = WikidataDataSource.parseAdaptations(payload);

      // Q18011127 ("Dune") and Q137321823 ("Dune: Adventures in the Imperium")
      // carry no TMDB id and must be skipped.
      expect(adaptations, hasLength(4));
      expect(
        adaptations,
        containsAll([
          const WikidataAdaptation(tmdbId: 841, isTv: false, label: 'Dune'),
          const WikidataAdaptation(
            tmdbId: 19566,
            isTv: true,
            label: "Frank Herbert's Dune",
          ),
          const WikidataAdaptation(tmdbId: 438631, isTv: false, label: 'Dune'),
          const WikidataAdaptation(
            tmdbId: 693134,
            isTv: false,
            label: 'Dune: Part Two',
          ),
        ]),
      );
    });

    test('should prefer the movie id over the TV id of a row', () {
      final payload = {
        'results': {
          'bindings': [
            {
              'filmLabel': {'value': 'Dune'},
              'movieId': {'value': '841'},
              'tvId': {'value': '19566'},
            },
          ],
        },
      };
      final adaptations = WikidataDataSource.parseAdaptations(payload);
      expect(adaptations, hasLength(1));
      expect(adaptations.single.tmdbId, 841);
      expect(adaptations.single.isTv, isFalse);
    });

    test('should deduplicate rows sharing a (tmdbId, isTv) pair', () {
      final payload = {
        'results': {
          'bindings': [
            _movieBinding('Q1', 'Dune', '841'),
            _movieBinding('Q2', 'Dune (remake)', '841'),
          ],
        },
      };
      final adaptations = WikidataDataSource.parseAdaptations(payload);
      expect(adaptations, hasLength(1));
      expect(adaptations.single.label, 'Dune');
    });
  });

  group('parseSourceBooks', () {
    test('should group editions by book entity, keeping the first work id', () {
      final payload = jsonDecode(fixture('wikidata/adaptations_rev.json'));
      final books = WikidataDataSource.parseSourceBooks(payload);
      expect(books, hasLength(1));
      final book = books.single;
      expect(book.label, 'Dune');
      expect(book.openLibraryWorkId, 'OL893415W');
      expect(book.openLibraryEditionId, isNull);
      expect(book.isbn13, isNull);
      expect(book.year, isNull);
    });

    test('should keep the edition id when a binding has no work id', () {
      final payload = {
        'results': {
          'bindings': [
            {..._bookBinding('OL893527M', 'Dune'), ..._yearBinding('1965')},
          ],
        },
      };
      final books = WikidataDataSource.parseSourceBooks(payload);
      final book = books.single;
      expect(book.openLibraryWorkId, isNull);
      expect(book.openLibraryEditionId, 'OL893527M');
      expect(book.year, 1965);
    });

    test('should record the ISBN-13 of a book when present', () {
      final payload = {
        'results': {
          'bindings': [
            {
              ..._bookBinding('OL893415W', 'Dune'),
              ...{
                'isbn13': {'value': '9780441172719'},
              },
            },
          ],
        },
      };
      final books = WikidataDataSource.parseSourceBooks(payload);
      expect(books.single.isbn13, '9780441172719');
    });
  });

  group('findSourceBooks', () {
    test('should call /sparql with the query and the JSON format', () async {
      final mockDio = MockDio();
      final dataSource = WikidataDataSource(mockDio);
      when(
        () => mockDio.get<dynamic>(
          '/sparql',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => Response<dynamic>(
          requestOptions: RequestOptions(),
          data: {
            'results': {
              'bindings': [
                {
                  'book': {'value': 'http://www.wikidata.org/entity/Q190192'},
                  'bookLabel': {'value': 'Dune'},
                  'olKey': {'value': 'OL893415W'},
                },
              ],
            },
          },
        ),
      );

      final books = await dataSource.findSourceBooks(
        tmdbId: 841,
        isTv: false,
        language: 'fr',
      );

      final captured =
          verify(
                () => mockDio.get<dynamic>(
                  '/sparql',
                  queryParameters: captureAny(named: 'queryParameters'),
                ),
              ).captured.single
              as Map<String, dynamic>;
      expect(captured['format'], 'json');
      expect(captured['query'] as String, contains('wdt:P4947 841'));
      expect(
        captured['query'] as String,
        contains('wikibase:language "fr,en".'),
      );

      expect(books, hasLength(1));
      expect(books.single.label, 'Dune');
      expect(books.single.openLibraryWorkId, 'OL893415W');
    });
  });

  group('findAdaptations', () {
    test('should not call the network when neither id is known', () async {
      final mockDio = MockDio();
      final dataSource = WikidataDataSource(mockDio);

      final result = await dataSource.findAdaptations();

      expect(result, isEmpty);
      verifyNever(() => mockDio.get<dynamic>(any()));
    });

    test('should call /sparql and parse the adaptations', () async {
      final mockDio = MockDio();
      final dataSource = WikidataDataSource(mockDio);
      when(
        () => mockDio.get<dynamic>(
          '/sparql',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => Response<dynamic>(
          requestOptions: RequestOptions(),
          data: jsonDecode(fixture('wikidata/adaptations_fwd.json')),
        ),
      );

      final adaptations = await dataSource.findAdaptations(
        openLibraryWorkId: 'OL893415W',
      );

      final captured =
          verify(
                () => mockDio.get<dynamic>(
                  '/sparql',
                  queryParameters: captureAny(named: 'queryParameters'),
                ),
              ).captured.single
              as Map<String, dynamic>;
      expect(captured['query'] as String, contains('"OL893415W"'));
      expect(adaptations, hasLength(4));
    });
  });
}

Map<String, dynamic> _movieBinding(String id, String label, String movieId) => {
  'film': {'value': 'http://www.wikidata.org/entity/$id'},
  'filmLabel': {'value': label},
  'movieId': {'value': movieId},
};

Map<String, dynamic> _bookBinding(String olKey, String label) => {
  'book': {'value': 'http://www.wikidata.org/entity/Q190192'},
  'olKey': {'value': olKey},
  'bookLabel': {'value': label},
};

Map<String, dynamic> _yearBinding(String year) => {
  'year': {'value': year},
};

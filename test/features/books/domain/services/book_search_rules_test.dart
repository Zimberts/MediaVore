import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/books/data/datasources/book_remote_data_source.dart';
import 'package:mediavore/features/books/domain/entities/book.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/services/book_search_rules.dart';
import 'package:mediavore/features/search/domain/entities/search_filters.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fixture_reader.dart';
import '../../../../helpers/mocks.dart';

void main() {
  group('BookSearchRules.groupEditions', () {
    test('should group the editions of the Open Library fixture', () async {
      final dio = MockDio();
      when(
        () => dio.get<dynamic>(
          any(),
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer(
        (_) async => Response<dynamic>(
          requestOptions: RequestOptions(),
          statusCode: 200,
          data: jsonDecode(fixture('openlibrary/search_dune_fr.json')),
        ),
      );
      final raw = await BookRemoteDataSource(
        dio,
      ).searchBooks('dune', language: 'fr');

      final grouped = BookSearchRules.groupEditions(raw);

      expect(grouped.map((b) => b.title), [
        'Dune',
        'Le Messie de Dune',
        'Dune',
      ]);
      final dune = grouped.first;
      expect(dune.openLibraryKey, '/works/OL893415W');
      expect(dune.authors, ['Frank Herbert']);
      expect(dune.coverUrl, BookRemoteDataSource.coverUrlFromId(12645114));
      expect(dune.isbn, '9782266320481');
      // Page count from the duplicate work, earliest year of the group.
      expect(dune.pageCount, 832);
      expect(dune.publishYear, 1964);
      // Same title by another author stays apart.
      expect(grouped.last.authors, ['Someone Else']);
    });

    test('should group by ISBN-13 across ISBN-10 and ISBN-13 forms', () {
      final grouped = BookSearchRules.groupEditions(const [
        Book(title: 'A', isbn: '0441172717'),
        Book(title: 'B', isbn: '978-0-441-17271-9', coverUrl: 'c'),
      ]);
      expect(grouped, hasLength(1));
      expect(grouped.single.title, 'A');
      expect(grouped.single.coverUrl, 'c');
    });

    test('should not group books without author on their title alone', () {
      final grouped = BookSearchRules.groupEditions(const [
        Book(title: 'Poems', openLibraryKey: '/works/OL1W'),
        Book(title: 'Poems', openLibraryKey: '/works/OL2W'),
      ]);
      expect(grouped, hasLength(2));
    });
  });

  group('BookSearchRules.interleave', () {
    test('should alternate then append the rest of the longer list', () {
      expect(BookSearchRules.interleave([1, 2, 3, 4], [10, 20]), [
        1,
        10,
        2,
        20,
        3,
        4,
      ]);
      expect(BookSearchRules.interleave([1], [10, 20, 30]), [1, 10, 20, 30]);
      expect(BookSearchRules.interleave(<int>[], [10]), [10]);
    });

    test('should keep earlier positions when the first list grows', () {
      final before = BookSearchRules.interleave([1, 2, 3], [10, 20]);
      final after = BookSearchRules.interleave([1, 2, 3, 4, 5], [10, 20]);
      expect(after.take(before.length), before);
    });
  });

  group('BookSearchRules.allowsBooks', () {
    test('should exclude books for filters without book equivalent', () {
      expect(BookSearchRules.allowsBooks(const SearchFilters()), isTrue);
      expect(
        BookSearchRules.allowsBooks(
          const SearchFilters(period: SearchReleasePeriod.d2000s),
        ),
        isTrue,
      );
      for (final filters in const [
        SearchFilters(type: MediaType.movie),
        SearchFilters(minRating: 7),
        SearchFilters(duration: MovieDuration.over150),
        SearchFilters(genreIds: {18}),
        SearchFilters(sort: SearchSort.rating),
      ]) {
        expect(
          BookSearchRules.allowsBooks(filters),
          isFalse,
          reason: '$filters',
        );
      }
    });
  });

  group('BookSearchRules.applyFilters', () {
    const old = Book(title: 'Old', openLibraryKey: 'OL1W', publishYear: 1965);
    const recent = Book(
      title: 'Recent',
      openLibraryKey: 'OL2W',
      publishYear: 2021,
    );
    const unknown = Book(title: 'Unknown', openLibraryKey: 'OL3W');

    test('should filter by period and exact year', () {
      expect(
        BookSearchRules.applyFilters(const [
          old,
          recent,
          unknown,
        ], const SearchFilters(period: SearchReleasePeriod.d2020plus)),
        [recent],
      );
      expect(
        BookSearchRules.applyFilters(const [
          old,
          recent,
        ], const SearchFilters(exactYear: 1965)),
        [old],
      );
    });

    test('should hide read books only with hide seen', () {
      BookStatus? statusOf(Book b) => b == old ? BookStatus.read : null;
      expect(
        BookSearchRules.applyFilters(
          const [old, recent],
          const SearchFilters(hideSeen: true),
          statusOf: statusOf,
        ),
        [recent],
      );
      expect(
        BookSearchRules.applyFilters(
          const [old, recent],
          const SearchFilters(),
          statusOf: statusOf,
        ),
        [old, recent],
      );
    });

    test('should sort by year for release-date sorts, unknown last', () {
      expect(
        BookSearchRules.applyFilters(const [
          unknown,
          old,
          recent,
        ], const SearchFilters(sort: SearchSort.releaseDateDesc)),
        [recent, old, unknown],
      );
      expect(
        BookSearchRules.applyFilters(const [
          unknown,
          recent,
          old,
        ], const SearchFilters(sort: SearchSort.releaseDateAsc)),
        [old, recent, unknown],
      );
    });
  });
}

import 'package:mediavore/features/books/domain/entities/book.dart';
import 'package:mediavore/features/books/domain/entities/book_sources.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/services/isbn.dart';
import 'package:mediavore/features/search/domain/entities/search_filters.dart';

/// Pure rules of the book search in Discover: edition grouping, filters and
/// merging with the TMDB results.
abstract final class BookSearchRules {
  /// Whether books can appear under [filters].
  ///
  /// Rating, duration and TMDB genres have no book equivalent, nor does the
  /// rating sort: any of them excludes books, as does a Films or Series type.
  static bool allowsBooks(SearchFilters filters) =>
      filters.type == null &&
      filters.minRating == null &&
      filters.duration == MovieDuration.all &&
      filters.genreIds.isEmpty &&
      filters.sort != SearchSort.rating;

  /// Groups the editions of a same work, keeping the first (most relevant)
  /// position of each group.
  ///
  /// Two results belong to the same work when they share their Open Library
  /// key, their ISBN-13, or their normalized title and first author (Open
  /// Library often holds duplicate works). The first result of a group wins;
  /// its missing cover, ISBN, page count and publisher are taken from the
  /// others, and its year becomes the earliest of the group.
  static List<Book> groupEditions(List<Book> books) {
    final groups = <Book>[];
    final indexByKey = <String, int>{};
    for (final book in books) {
      final keys = _groupKeys(book);
      final index = keys
          .map((key) => indexByKey[key])
          .firstWhere((i) => i != null, orElse: () => null);
      if (index == null) {
        groups.add(book);
        for (final key in keys) {
          indexByKey[key] = groups.length - 1;
        }
        continue;
      }
      groups[index] = _merge(groups[index], book);
      for (final key in keys) {
        indexByKey.putIfAbsent(key, () => index);
      }
    }
    return groups;
  }

  /// Keeps the [books] that pass the year filters of [filters] and, with
  /// « hide seen », are not read according to [statusOf]. Release-date sorts
  /// order them by publication year (unknown years last); other sorts keep
  /// the source order.
  static List<Book> applyFilters(
    List<Book> books,
    SearchFilters filters, {
    BookStatus? Function(Book book)? statusOf,
  }) {
    final kept = [
      for (final book in books)
        if (matchesYearFilter(book.publishYear, filters) &&
            !(filters.hideSeen && statusOf?.call(book) == BookStatus.read))
          book,
    ];
    final descending = switch (filters.sort) {
      SearchSort.releaseDateDesc => true,
      SearchSort.releaseDateAsc => false,
      _ => null,
    };
    if (descending != null) {
      _stableSortByYear(kept, descending: descending);
    }
    return kept;
  }

  /// Alternates [first] and [second] (`a0 b0 a1 b1 …`), then appends the rest
  /// of the longer list. Relevance scores of two sources are not comparable,
  /// so neither list is reordered; the result only grows at its end while
  /// [first] grows (pagination) and [second] stays the same.
  static List<T> interleave<T>(List<T> first, List<T> second) {
    final result = <T>[];
    final common = first.length < second.length ? first.length : second.length;
    for (var i = 0; i < common; i++) {
      result
        ..add(first[i])
        ..add(second[i]);
    }
    result
      ..addAll(first.skip(common))
      ..addAll(second.skip(common));
    return result;
  }

  static List<String> _groupKeys(Book book) {
    final keys = <String>[];
    final olKey = BookSources.normalizeOpenLibraryKey(book.openLibraryKey);
    if (olKey != null) keys.add('ol:$olKey');
    final isbn13 = Isbn.toIsbn13(book.isbn);
    if (isbn13 != null) keys.add('isbn:$isbn13');
    final title = _normalize(book.title);
    final author = book.authors.isEmpty ? '' : _normalize(book.authors.first);
    if (title.isNotEmpty && author.isNotEmpty) keys.add('ta:$title|$author');
    return keys;
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static Book _merge(Book kept, Book other) {
    final years = [kept.publishYear, other.publishYear].whereType<int>();
    return kept.copyWith(
      coverUrl: kept.coverUrl ?? other.coverUrl,
      isbn: kept.isbn ?? other.isbn,
      pageCount: kept.pageCount ?? other.pageCount,
      publisher: kept.publisher ?? other.publisher,
      publishYear: years.isEmpty ? null : years.reduce((a, b) => a < b ? a : b),
    );
  }

  static void _stableSortByYear(List<Book> books, {required bool descending}) {
    final indexed = [for (var i = 0; i < books.length; i++) (i, books[i])];
    indexed.sort((a, b) {
      final ya = a.$2.publishYear;
      final yb = b.$2.publishYear;
      if (ya != yb) {
        if (ya == null) return 1;
        if (yb == null) return -1;
        return descending ? yb.compareTo(ya) : ya.compareTo(yb);
      }
      return a.$1.compareTo(b.$1);
    });
    books
      ..clear()
      ..addAll(indexed.map((e) => e.$2));
  }
}

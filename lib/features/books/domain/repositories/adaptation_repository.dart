import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/books/domain/entities/adaptation_link.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/domain/entities/source_book_link.dart';

/// Links between books of the library and TMDB films/series.
///
/// Manual links live in `LibraryBook.linkedMedia`; Wikidata results are
/// cached and never written there.
abstract class AdaptationRepository {
  /// Films and series linked to [book].
  ///
  /// Manual links take priority: when the book has at least one, only those
  /// are returned and Wikidata is ignored. Otherwise Wikidata results are
  /// returned from the cache, or fetched once when [onlyCached] is `false`.
  Future<List<AdaptationLink>> adaptationsOfBook(
    LibraryBook book, {
    bool onlyCached = false,
  });

  /// Films and series linked to a book by its `(source, sourceId)` key and
  /// optional ISBN-13; same rules as [adaptationsOfBook] without the manual
  /// links, which only exist for library entries.
  Future<List<AdaptationLink>> adaptationsOfSource({
    required String source,
    required String sourceId,
    String? isbn13,
    bool onlyCached = false,
  });

  /// Books the film or series [tmdbId] is adapted from, library links first.
  Future<List<SourceBookLink>> sourceBooksOfMedia(int tmdbId, MediaType type);

  /// Adds a manual link to the book, deduplicating `id:type`; returns the
  /// updated book.
  Future<LibraryBook> addManualLink(int bookId, int tmdbId, MediaType type);

  /// Removes a manual link from the book; a no-op when it is absent, returns
  /// the updated book.
  Future<LibraryBook> removeManualLink(int bookId, int tmdbId, MediaType type);
}

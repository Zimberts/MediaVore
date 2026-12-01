import 'package:equatable/equatable.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';

/// A finished reading of a [LibraryBook] (one per read, re-reads included).
class BookRead extends Equatable {
  /// Local identifier of this read.
  final int id;

  /// Local identifier of the book this read belongs to.
  final int bookId;

  /// When the reading was finished.
  final DateTime finishedAt;

  const BookRead({
    required this.id,
    required this.bookId,
    required this.finishedAt,
  });

  @override
  List<Object?> get props => [id, bookId, finishedAt];
}

/// A book tracked in the user's library, with its reading state.
///
/// Distinct from `MediaItem`: books are not TMDB titles and have no
/// `MediaType`.
class LibraryBook extends Equatable {
  /// Local identifier (stable on this device only).
  final int id;

  /// Data source, see `BookSources`.
  final String source;

  /// Identifier of the book within [source].
  final String sourceId;

  final String? isbn13;
  final String title;
  final List<String> authors;
  final List<String> authorIds;
  final String? coverUrl;
  final int? firstPublishYear;

  /// Number of pages; `null` when unknown.
  final int? pageCount;

  /// Whether [pageCount] was set by the user (editions differ).
  final bool pageCountIsManual;

  final BookStatus status;

  /// Current page, within `0..pageCount`.
  final int currentPage;

  final DateTime addedAt;

  /// Last change of status or page (drives « En pause »).
  final DateTime updatedAt;

  final String? seriesName;
  final double? seriesPosition;
  final List<String> subjects;

  /// Linked TMDB titles, encoded as `id:type` (e.g. `438631:movie`).
  final List<String> linkedMedia;

  /// Finished reads, oldest first.
  final List<BookRead> reads;

  const LibraryBook({
    required this.id,
    required this.source,
    required this.sourceId,
    this.isbn13,
    required this.title,
    this.authors = const [],
    this.authorIds = const [],
    this.coverUrl,
    this.firstPublishYear,
    this.pageCount,
    this.pageCountIsManual = false,
    required this.status,
    required this.currentPage,
    required this.addedAt,
    required this.updatedAt,
    this.seriesName,
    this.seriesPosition,
    this.subjects = const [],
    this.linkedMedia = const [],
    this.reads = const [],
  });

  /// Number of finished reads, re-reads included.
  int get readCount => reads.length;

  /// Most recent finish date, or `null` if never finished.
  DateTime? get lastFinishedAt => reads.isEmpty ? null : reads.last.finishedAt;

  /// Reading progress in `[0, 1]`, or `null` when [pageCount] is unknown.
  double? get progress {
    final total = pageCount;
    if (total == null || total <= 0) return null;
    return (currentPage / total).clamp(0.0, 1.0);
  }

  @override
  List<Object?> get props => [
    id,
    source,
    sourceId,
    isbn13,
    title,
    authors,
    authorIds,
    coverUrl,
    firstPublishYear,
    pageCount,
    pageCountIsManual,
    status,
    currentPage,
    addedAt,
    updatedAt,
    seriesName,
    seriesPosition,
    subjects,
    linkedMedia,
    reads,
  ];
}

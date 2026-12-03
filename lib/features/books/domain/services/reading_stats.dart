import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';

/// Reading figures of the library, for « Moi » and the Statistics page.
///
/// Counters include re-reads: a book read twice counts two reads and twice
/// its pages. A read of a book whose page count is unknown counts no pages
/// and is left out of [averagePages].
class ReadingStats {
  /// Books in the library, every status.
  final int totalBooks;

  /// Distinct books finished at least once.
  final int booksRead;

  /// Finished reads, re-reads included.
  final int reads;

  /// Pages of every finished read whose book has a page count.
  final int pagesRead;

  /// [pagesRead] over the reads with a page count, rounded; `null` when no
  /// read has one.
  final int? averagePages;

  /// Books being read, most recently updated first.
  final List<LibraryBook> reading;

  const ReadingStats({
    required this.totalBooks,
    required this.booksRead,
    required this.reads,
    required this.pagesRead,
    required this.averagePages,
    required this.reading,
  });

  factory ReadingStats.of(Iterable<LibraryBook> books) {
    var total = 0;
    var booksRead = 0;
    var reads = 0;
    var pages = 0;
    var readsWithPages = 0;
    final reading = <LibraryBook>[];
    for (final book in books) {
      total++;
      if (book.readCount > 0) booksRead++;
      reads += book.readCount;
      final pageCount = book.pageCount;
      if (pageCount != null && pageCount > 0) {
        pages += pageCount * book.readCount;
        readsWithPages += book.readCount;
      }
      if (book.status == BookStatus.reading) reading.add(book);
    }
    reading.sort((a, b) {
      final byDate = b.updatedAt.compareTo(a.updatedAt);
      return byDate != 0 ? byDate : a.id.compareTo(b.id);
    });
    return ReadingStats(
      totalBooks: total,
      booksRead: booksRead,
      reads: reads,
      pagesRead: pages,
      averagePages: readsWithPages == 0
          ? null
          : (pages / readsWithPages).round(),
      reading: reading,
    );
  }

  /// Whether the library holds no book: the reading figures are hidden.
  bool get isEmpty => totalBooks == 0;
}

/// A finished read and the page count of its book (`null` when unknown).
typedef FinishedRead = ({DateTime finishedAt, int? pageCount});

/// Date at which the cumulative pages of [reads] reach [target], or `null`
/// when they never do. [reads] need not be sorted.
DateTime? pagesMilestoneDate(Iterable<FinishedRead> reads, int target) {
  final sorted = reads.toList()
    ..sort((a, b) => a.finishedAt.compareTo(b.finishedAt));
  var pages = 0;
  for (final read in sorted) {
    final count = read.pageCount;
    if (count == null || count <= 0) continue;
    pages += count;
    if (pages >= target) return read.finishedAt;
  }
  return null;
}

/// Pages of [reads] whose page count is known.
int totalPages(Iterable<FinishedRead> reads) => reads.fold(
  0,
  (sum, read) => sum + ((read.pageCount ?? 0) > 0 ? read.pageCount! : 0),
);

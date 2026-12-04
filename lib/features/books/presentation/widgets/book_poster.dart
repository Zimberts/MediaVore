import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/core/widgets/media_poster_card.dart';
import 'package:mediavore/features/books/domain/entities/book.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';

/// « year · n p. » caption of a book cover; parts that are unknown are left
/// out.
String bookCaption(AppLocalizations l10n, {int? year, int? pageCount}) => [
  if (year != null) '$year',
  if (pageCount != null && pageCount > 0) l10n.bookPagesShort(pageCount),
].join(' · ');

/// Seen state of a book cover for its library [status].
MediaSeenState bookSeenState(BookStatus? status) => switch (status) {
  BookStatus.read => MediaSeenState.seen,
  BookStatus.reading => MediaSeenState.inProgress,
  BookStatus.toRead || null => MediaSeenState.none,
};

/// « p. x sur y », or « p. x » when the page count is unknown.
String bookPageLabel(AppLocalizations l10n, LibraryBook book) {
  final total = book.pageCount;
  return total != null && total > 0
      ? l10n.bookPageOf(book.currentPage, total)
      : l10n.bookPageOnly(book.currentPage);
}

/// Display model of a remote [book] for a [MediaPosterCard].
MediaPosterData bookPosterData(
  AppLocalizations l10n,
  Book book, {
  BookStatus? status,
}) => MediaPosterData(
  title: book.title,
  kind: MediaKind.book,
  imageUrl: book.coverUrl,
  caption: bookCaption(l10n, year: book.publishYear, pageCount: book.pageCount),
  seen: bookSeenState(status),
);

/// Display model of a library [book] for a [MediaPosterCard].
MediaPosterData libraryBookPosterData(
  AppLocalizations l10n,
  LibraryBook book,
) => MediaPosterData(
  title: book.title,
  kind: MediaKind.book,
  imageUrl: book.coverUrl,
  caption: bookCaption(
    l10n,
    year: book.firstPublishYear,
    pageCount: book.pageCount,
  ),
  seen: bookSeenState(book.status),
);

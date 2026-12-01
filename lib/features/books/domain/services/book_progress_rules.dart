import 'package:mediavore/features/books/domain/entities/book_status.dart';

/// Result of applying a page or status change to a book.
class BookProgressChange {
  final BookStatus status;
  final int currentPage;

  /// Whether the change finishes a reading (a read must be recorded).
  final bool finishesReading;

  const BookProgressChange({
    required this.status,
    required this.currentPage,
    this.finishesReading = false,
  });
}

/// Pure reading-state transitions (no I/O), shared by the repository and the
/// UI.
///
/// Rules (design V1 + v1.5 amendment of #322):
/// - pages are clamped to `0..pageCount` (no upper bound when unknown);
/// - a page above 0 moves « À lire » to « En cours »;
/// - reaching the last page moves to « Lu » and finishes a reading;
/// - moving a « Lu » book below its last page, or to « En cours », opens a
///   re-read (page kept, resp. reset to 0);
/// - back to « À lire » resets the page to 0;
/// - no transition ever deletes a past read.
abstract final class BookProgressRules {
  /// Clamps [page] to `0..pageCount`.
  static int clampPage(int page, int? pageCount) {
    if (page < 0) return 0;
    if (pageCount != null && pageCount > 0 && page > pageCount) {
      return pageCount;
    }
    return page;
  }

  /// Applies a request to set the current page to [requestedPage].
  static BookProgressChange applyPage({
    required BookStatus status,
    required int? pageCount,
    required int requestedPage,
  }) {
    final page = clampPage(requestedPage, pageCount);
    final atLastPage = pageCount != null && pageCount > 0 && page == pageCount;
    if (atLastPage) {
      return BookProgressChange(
        status: BookStatus.read,
        currentPage: page,
        finishesReading: status != BookStatus.read,
      );
    }
    if (status == BookStatus.read) {
      return BookProgressChange(status: BookStatus.reading, currentPage: page);
    }
    if (status == BookStatus.toRead && page > 0) {
      return BookProgressChange(status: BookStatus.reading, currentPage: page);
    }
    return BookProgressChange(status: status, currentPage: page);
  }

  /// Applies a request to move to [target].
  static BookProgressChange applyStatus({
    required BookStatus status,
    required int currentPage,
    required int? pageCount,
    required BookStatus target,
  }) {
    if (target == status) {
      return BookProgressChange(status: status, currentPage: currentPage);
    }
    switch (target) {
      case BookStatus.toRead:
        return const BookProgressChange(
          status: BookStatus.toRead,
          currentPage: 0,
        );
      case BookStatus.reading:
        return BookProgressChange(
          status: BookStatus.reading,
          currentPage: status == BookStatus.read ? 0 : currentPage,
        );
      case BookStatus.read:
        return BookProgressChange(
          status: BookStatus.read,
          currentPage: pageCount != null && pageCount > 0
              ? pageCount
              : currentPage,
          finishesReading: true,
        );
    }
  }
}

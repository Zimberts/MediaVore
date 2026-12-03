import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/home/presentation/progress_entry.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

final _now = DateTime(2026, 12, 2, 12);

InProgressItem _series(int id, int daysAgo) => InProgressItem(
  next: QuickAddItem(
    tmdbId: id,
    type: MediaType.tv,
    seasonNumber: 1,
    episodeNumber: 1,
    insertedAt: _now,
  ),
  seenEpisodes: 0,
  totalEpisodes: null,
  progress: null,
  lastActivity: _now.subtract(Duration(days: daysAgo)),
  paused: daysAgo > 30,
);

LibraryBook _book(int id, Duration ago) => LibraryBook(
  id: id,
  source: 'openlibrary',
  sourceId: 'OL${id}W',
  title: 'Book $id',
  pageCount: 400,
  status: BookStatus.reading,
  currentPage: 100,
  addedAt: _now,
  updatedAt: _now.subtract(ago),
);

void main() {
  group('mergeInProgress', () {
    test('should mix series and books by most recent activity', () {
      final merged = mergeInProgress(
        [_series(1, 5), _series(2, 1)],
        [_book(7, const Duration(days: 3))],
        _now,
      );
      expect(merged.map((e) => (e.kind, e.id)), [
        (MediaKind.series, 2),
        (MediaKind.book, 7),
        (MediaKind.series, 1),
      ]);
      expect((merged[1] as BookProgress).progress, 0.25);
    });

    test('should pause a book not updated for more than 30 days', () {
      final merged = mergeInProgress(const [], [
        _book(1, const Duration(days: 30)),
        _book(2, const Duration(days: 30, minutes: 1)),
      ], _now);
      expect({for (final e in merged) e.id: e.paused}, {1: false, 2: true});
    });

    test('should be empty without series nor books', () {
      expect(mergeInProgress(const [], const [], _now), isEmpty);
    });
  });
}

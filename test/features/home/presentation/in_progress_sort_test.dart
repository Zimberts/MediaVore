import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/home/presentation/in_progress_sort.dart';
import 'package:mediavore/features/home/presentation/progress_entry.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

final _now = DateTime(2026, 11, 14);

ProgressEntry _item(
  int id,
  String? title, {
  double? progress,
  int daysAgo = 1,
}) => SeriesProgress(_series(id, title, progress: progress, daysAgo: daysAgo));

InProgressItem _series(
  int id,
  String? title, {
  double? progress,
  int daysAgo = 1,
}) => InProgressItem(
  next: QuickAddItem(
    tmdbId: id,
    type: MediaType.tv,
    seasonNumber: 1,
    episodeNumber: 2,
    insertedAt: _now,
    title: title,
  ),
  seenEpisodes: 1,
  totalEpisodes: progress == null ? null : 10,
  progress: progress,
  lastActivity: _now.subtract(Duration(days: daysAgo)),
  paused: daysAgo > 30,
);

List<int> _ids(List<ProgressEntry> items) => [
  for (final item in items) item.id,
];

LibraryBook _book(int id, String title, {int page = 0, int daysAgo = 1}) =>
    LibraryBook(
      id: id,
      source: 'openlibrary',
      sourceId: 'OL${id}W',
      title: title,
      pageCount: 100,
      status: BookStatus.reading,
      currentPage: page,
      addedAt: _now,
      updatedAt: _now.subtract(Duration(days: daysAgo)),
    );

void main() {
  group('sortInProgress', () {
    final items = [
      _item(1, 'severance', progress: 0.2, daysAgo: 3),
      _item(2, 'Andor', progress: 0.9, daysAgo: 40),
      _item(3, 'The Bear'),
      _item(4, 'Dark', progress: 0.9, daysAgo: 2),
    ];

    test('should put the most recent activity first', () {
      expect(_ids(sortInProgress(items, InProgressSort.recent)), [3, 4, 1, 2]);
    });

    test('should put the largest progress first and the unknown last', () {
      expect(_ids(sortInProgress(items, InProgressSort.almostDone)), [
        4,
        2,
        1,
        3,
      ]);
    });

    test('should sort by title whatever the case', () {
      expect(_ids(sortInProgress(items, InProgressSort.alphabetical)), [
        2,
        4,
        1,
        3,
      ]);
    });

    test('should break ties by activity then id, without a title', () {
      final untitled = [
        _item(9, null, daysAgo: 5),
        _item(7, null, daysAgo: 5),
        _item(8, null),
      ];
      expect(_ids(sortInProgress(untitled, InProgressSort.alphabetical)), [
        8,
        7,
        9,
      ]);
    });

    test('should sort books with series by progress and title', () {
      final mixed = [
        _item(1, 'severance', progress: 0.2, daysAgo: 3),
        BookProgress.at(_book(5, 'Dune', page: 50, daysAgo: 4), _now),
      ];
      expect(_ids(sortInProgress(mixed, InProgressSort.almostDone)), [5, 1]);
      expect(_ids(sortInProgress(mixed, InProgressSort.alphabetical)), [5, 1]);
      expect(_ids(sortInProgress(mixed, InProgressSort.recent)), [1, 5]);
    });

    test('should leave the given list untouched', () {
      sortInProgress(items, InProgressSort.alphabetical);
      expect(_ids(items), [1, 2, 3, 4]);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/services/reading_stats.dart';

import '../../../../helpers/library_books.dart';

void main() {
  group('ReadingStats.of', () {
    test('should be empty without books', () {
      final stats = ReadingStats.of(const []);

      expect(stats.isEmpty, isTrue);
      expect(stats.reads, 0);
      expect(stats.pagesRead, 0);
      expect(stats.averagePages, isNull);
      expect(stats.reading, isEmpty);
    });

    test('should count re-reads in reads and pages', () {
      final stats = ReadingStats.of([
        testLibraryBook(1, status: BookStatus.read, pages: 300, reads: 2),
        testLibraryBook(2, status: BookStatus.read, pages: 100, reads: 1),
        testLibraryBook(3),
      ]);

      expect(stats.totalBooks, 3);
      expect(stats.booksRead, 2);
      expect(stats.reads, 3);
      expect(stats.pagesRead, 700);
      expect(stats.averagePages, 233); // 700 / 3, rounded
    });

    test('should leave reads without page count out of pages and average', () {
      final stats = ReadingStats.of([
        testLibraryBook(1, status: BookStatus.read, pages: 200, reads: 1),
        testLibraryBook(2, status: BookStatus.read, reads: 3),
      ]);

      expect(stats.reads, 4);
      expect(stats.pagesRead, 200);
      expect(stats.averagePages, 200);
    });

    test('should list books being read, most recently updated first', () {
      final stats = ReadingStats.of([
        testLibraryBook(
          1,
          status: BookStatus.reading,
          updatedAt: DateTime(2026),
        ),
        testLibraryBook(
          2,
          status: BookStatus.reading,
          updatedAt: DateTime(2026, 3),
        ),
        testLibraryBook(3, status: BookStatus.read, reads: 1),
      ]);

      expect(stats.reading.map((b) => b.id), [2, 1]);
    });
  });

  group('pagesMilestoneDate', () {
    test('should date the read whose pages reach the target', () {
      final reads = [
        (finishedAt: DateTime(2026, 3), pageCount: 400),
        (finishedAt: DateTime(2026), pageCount: 300),
        (finishedAt: DateTime(2026, 2), pageCount: null),
        (finishedAt: DateTime(2026, 4), pageCount: 500),
      ];

      expect(pagesMilestoneDate(reads, 700), DateTime(2026, 3));
      expect(pagesMilestoneDate(reads, 701), DateTime(2026, 4));
      expect(pagesMilestoneDate(reads, 1201), isNull);
      expect(totalPages(reads), 1200);
    });
  });
}

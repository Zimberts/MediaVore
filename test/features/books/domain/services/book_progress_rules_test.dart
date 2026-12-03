import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/services/book_progress_rules.dart';

void main() {
  group('BookProgressRules.clampPage', () {
    test('should clamp to 0 when the page is negative', () {
      expect(BookProgressRules.clampPage(-10, 300), 0);
    });

    test('should clamp to the page count when above it', () {
      expect(BookProgressRules.clampPage(350, 300), 300);
    });

    test('should not cap the page when the page count is unknown', () {
      expect(BookProgressRules.clampPage(350, null), 350);
    });
  });

  group('BookProgressRules.applyPage', () {
    test('should move to reading when a to-read book gets a page', () {
      final change = BookProgressRules.applyPage(
        status: BookStatus.toRead,
        pageCount: 300,
        requestedPage: 10,
      );
      expect(change.status, BookStatus.reading);
      expect(change.currentPage, 10);
      expect(change.finishesReading, isFalse);
    });

    test('should stay to-read when the page stays 0', () {
      final change = BookProgressRules.applyPage(
        status: BookStatus.toRead,
        pageCount: 300,
        requestedPage: -10,
      );
      expect(change.status, BookStatus.toRead);
      expect(change.currentPage, 0);
    });

    test('should finish the reading when the last page is reached', () {
      final change = BookProgressRules.applyPage(
        status: BookStatus.reading,
        pageCount: 300,
        requestedPage: 350,
      );
      expect(change.status, BookStatus.read);
      expect(change.currentPage, 300);
      expect(change.finishesReading, isTrue);
    });

    test(
      'should not finish twice when a read book is set to its last page',
      () {
        final change = BookProgressRules.applyPage(
          status: BookStatus.read,
          pageCount: 300,
          requestedPage: 300,
        );
        expect(change.status, BookStatus.read);
        expect(change.finishesReading, isFalse);
      },
    );

    test('should open a re-read when a read book goes below its last page', () {
      final change = BookProgressRules.applyPage(
        status: BookStatus.read,
        pageCount: 300,
        requestedPage: 290,
      );
      expect(change.status, BookStatus.reading);
      expect(change.currentPage, 290);
      expect(change.finishesReading, isFalse);
    });

    test('should never finish when the page count is unknown', () {
      final change = BookProgressRules.applyPage(
        status: BookStatus.reading,
        pageCount: null,
        requestedPage: 5000,
      );
      expect(change.status, BookStatus.reading);
      expect(change.currentPage, 5000);
      expect(change.finishesReading, isFalse);
    });
  });

  group('BookProgressRules.applyStatus', () {
    test('should reset the page to 0 when going back to to-read', () {
      final change = BookProgressRules.applyStatus(
        status: BookStatus.reading,
        currentPage: 120,
        pageCount: 300,
        target: BookStatus.toRead,
      );
      expect(change.status, BookStatus.toRead);
      expect(change.currentPage, 0);
      expect(change.finishesReading, isFalse);
    });

    test(
      'should open a re-read at page 0 when a read book goes to reading',
      () {
        final change = BookProgressRules.applyStatus(
          status: BookStatus.read,
          currentPage: 300,
          pageCount: 300,
          target: BookStatus.reading,
        );
        expect(change.status, BookStatus.reading);
        expect(change.currentPage, 0);
      },
    );

    test('should keep the page when a to-read book starts', () {
      final change = BookProgressRules.applyStatus(
        status: BookStatus.toRead,
        currentPage: 0,
        pageCount: 300,
        target: BookStatus.reading,
      );
      expect(change.status, BookStatus.reading);
      expect(change.currentPage, 0);
    });

    test('should jump to the last page and finish when marked read', () {
      final change = BookProgressRules.applyStatus(
        status: BookStatus.reading,
        currentPage: 12,
        pageCount: 300,
        target: BookStatus.read,
      );
      expect(change.status, BookStatus.read);
      expect(change.currentPage, 300);
      expect(change.finishesReading, isTrue);
    });

    test('should keep the page when marked read without a page count', () {
      final change = BookProgressRules.applyStatus(
        status: BookStatus.reading,
        currentPage: 12,
        pageCount: null,
        target: BookStatus.read,
      );
      expect(change.currentPage, 12);
      expect(change.finishesReading, isTrue);
    });

    test('should change nothing when the status is unchanged', () {
      final change = BookProgressRules.applyStatus(
        status: BookStatus.read,
        currentPage: 300,
        pageCount: 300,
        target: BookStatus.read,
      );
      expect(change.status, BookStatus.read);
      expect(change.finishesReading, isFalse);
    });
  });
}

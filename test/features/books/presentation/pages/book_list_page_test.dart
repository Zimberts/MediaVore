import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/presentation/pages/book_list_page.dart';

final _day = DateTime(2026, 12, 2);

LibraryBook _book(
  int id,
  String title,
  String author, {
  int hoursAgo = 0,
  BookStatus status = BookStatus.toRead,
}) => LibraryBook(
  id: id,
  source: 'openlibrary',
  sourceId: 'OL${id}W',
  title: title,
  authors: [author],
  status: status,
  currentPage: 0,
  addedAt: _day,
  updatedAt: _day.subtract(Duration(hours: hoursAgo)),
);

void main() {
  final books = [
    _book(1, 'emma', 'Austen', hoursAgo: 3),
    _book(2, 'Dune', 'Herbert', hoursAgo: 1),
    _book(3, 'Ulysses', 'Joyce', hoursAgo: 2),
    _book(4, 'Persuasion', 'Austen', hoursAgo: 1),
  ];

  List<int> ids(List<LibraryBook> list) => [for (final b in list) b.id];

  group('sortBookList', () {
    test('should sort by recent update, ties by id', () {
      expect(ids(sortBookList(books, BookListSort.recent)), [2, 4, 3, 1]);
    });

    test('should sort by title ignoring case', () {
      expect(ids(sortBookList(books, BookListSort.title)), [2, 1, 4, 3]);
    });

    test('should sort by first author, then most recent', () {
      expect(ids(sortBookList(books, BookListSort.author)), [4, 1, 2, 3]);
    });
  });
}

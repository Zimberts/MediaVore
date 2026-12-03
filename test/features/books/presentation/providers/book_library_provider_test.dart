import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/presentation/providers/book_library_provider.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/mocks.dart';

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

  group('BookLibraryProvider', () {
    test('should follow the library and give each status by recency', () async {
      final repository = MockBookLibraryRepository();
      when(repository.watchBooks).thenAnswer(
        (_) => Stream.value([
          ...books,
          _book(5, 'Lu', 'X', status: BookStatus.read),
        ]),
      );
      final provider = BookLibraryProvider(repository);
      await pumpEventQueue();

      expect(provider.books, hasLength(5));
      expect(ids(provider.ofStatus(BookStatus.toRead)), [2, 4, 3, 1]);
      expect(ids(provider.ofStatus(BookStatus.read)), [5]);
      expect(provider.ofStatus(BookStatus.reading), isEmpty);
      provider.dispose();
    });
  });
}

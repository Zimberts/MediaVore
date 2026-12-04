import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/presentation/providers/book_library_provider.dart';
import 'package:mocktail/mocktail.dart';

import 'mocks.dart';

/// Library book [id] with [reads] finished reads, one per month from
/// January 2026. Without [status], a book read at least once is « Lu ».
LibraryBook testLibraryBook(
  int id, {
  BookStatus? status,
  int? pages,
  int currentPage = 0,
  int reads = 0,
  DateTime? updatedAt,
}) => LibraryBook(
  id: id,
  source: 'openlibrary',
  sourceId: 'OL$id',
  title: 'Book $id',
  pageCount: pages,
  status: status ?? (reads > 0 ? BookStatus.read : BookStatus.toRead),
  currentPage: currentPage,
  addedAt: DateTime(2026),
  updatedAt: updatedAt ?? DateTime(2026),
  reads: [
    for (var i = 0; i < reads; i++)
      BookRead(id: id * 100 + i, bookId: id, finishedAt: DateTime(2026, 1 + i)),
  ],
);

/// [BookLibraryProvider] whose library is [books].
BookLibraryProvider bookLibraryProviderOf(List<LibraryBook> books) {
  final repository = MockBookLibraryRepository();
  when(repository.watchBooks).thenAnswer((_) => Stream.value(books));
  return BookLibraryProvider(repository);
}

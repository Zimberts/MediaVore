import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/domain/repositories/book_library_repository.dart';

/// Books of the library, followed live, for the screens that mix them with
/// films and series (Home, Library, History).
class BookLibraryProvider extends ChangeNotifier {
  BookLibraryProvider(this.repository) {
    _subscription = repository.watchBooks().listen(
      (books) {
        _books = books;
        notifyListeners();
      },
      onError: (Object error) =>
          debugPrint('BookLibraryProvider: library stream failed: $error'),
    );
  }

  final BookLibraryRepository repository;
  StreamSubscription<List<LibraryBook>>? _subscription;
  List<LibraryBook> _books = const [];

  /// Every book of the library.
  List<LibraryBook> get books => _books;

  /// Books of [status], most recently updated first.
  List<LibraryBook> ofStatus(BookStatus status) =>
      [
        for (final book in _books)
          if (book.status == status) book,
      ]..sort((a, b) {
        final byDate = b.updatedAt.compareTo(a.updatedAt);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });

  /// Deletes one finished read (history menu).
  Future<void> deleteRead(int readId) => repository.deleteRead(readId);

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

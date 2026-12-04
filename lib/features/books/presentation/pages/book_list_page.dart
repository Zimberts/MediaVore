import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/media_poster_card.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/presentation/pages/book_detail_page.dart';
import 'package:mediavore/features/books/presentation/providers/book_library_provider.dart';
import 'package:mediavore/features/books/presentation/widgets/book_lists_card.dart';
import 'package:mediavore/features/books/presentation/widgets/book_poster.dart';
import 'package:provider/provider.dart';

/// Orders of a fixed book list (no manual order).
enum BookListSort { recent, title, author }

/// Books of [sort] order, as a new list. Ties keep the most recently
/// updated first, then the smallest id.
List<LibraryBook> sortBookList(Iterable<LibraryBook> books, BookListSort sort) {
  int byRecent(LibraryBook a, LibraryBook b) {
    final byDate = b.updatedAt.compareTo(a.updatedAt);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  }

  String firstAuthor(LibraryBook book) =>
      book.authors.isEmpty ? '' : book.authors.first.toLowerCase();

  int compare(LibraryBook a, LibraryBook b) {
    final int primary = switch (sort) {
      BookListSort.recent => 0,
      BookListSort.title => a.title.toLowerCase().compareTo(
        b.title.toLowerCase(),
      ),
      BookListSort.author => firstAuthor(a).compareTo(firstAuthor(b)),
    };
    return primary != 0 ? primary : byRecent(a, b);
  }

  return books.toList()..sort(compare);
}

/// Read-only page of one fixed book list (« À lire », « En cours », « Lus »):
/// a grid of covers that can be sorted, not reordered.
class BookListPage extends StatefulWidget {
  const BookListPage({super.key, required this.status});

  final BookStatus status;

  static Future<void> show(BuildContext context, BookStatus status) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => BookListPage(status: status)),
      );

  @override
  State<BookListPage> createState() => _BookListPageState();
}

class _BookListPageState extends State<BookListPage> {
  BookListSort _sort = BookListSort.recent;

  String _sortLabel(AppLocalizations l10n, BookListSort sort) => switch (sort) {
    BookListSort.recent => l10n.historySortRecent,
    BookListSort.title => l10n.historySortTitleAsc,
    BookListSort.author => l10n.bookListSortAuthor,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final books = sortBookList(
      context.watch<BookLibraryProvider>().ofStatus(widget.status),
      _sort,
    );

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        title: Text(
          l10n.libraryTypeChip(bookListName(l10n, widget.status), books.length),
        ),
        actions: [
          PopupMenuButton<BookListSort>(
            key: const Key('book_list_sort'),
            tooltip: l10n.seenSortBy,
            icon: const Icon(Icons.swap_vert),
            onSelected: (sort) => setState(() => _sort = sort),
            itemBuilder: (context) => [
              for (final sort in BookListSort.values)
                CheckedPopupMenuItem(
                  value: sort,
                  checked: sort == _sort,
                  child: Text(_sortLabel(l10n, sort)),
                ),
            ],
          ),
        ],
      ),
      body: books.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.listsEmpty,
                  key: const Key('book_list_empty'),
                  style: TextStyle(color: colors.text2),
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) => GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                gridDelegate: MediaPosterCard.gridDelegate(
                  context: context,
                  width: constraints.maxWidth - 32,
                  crossAxisCount: 3,
                ),
                itemCount: books.length,
                itemBuilder: (context, index) {
                  final book = books[index];
                  return MediaPosterCard(
                    key: ValueKey('book_list_${book.id}'),
                    data: libraryBookPosterData(l10n, book),
                    onTap: () => BookDetailPage.showLibraryBook(context, book),
                  );
                },
              ),
            ),
    );
  }
}

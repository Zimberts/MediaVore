import 'package:flutter/material.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/navigation/app_tab.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/app_segmented.dart';
import 'package:mediavore/core/widgets/filter_chip_row.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/presentation/pages/book_list_page.dart';
import 'package:mediavore/features/books/presentation/providers/book_library_provider.dart';
import 'package:mediavore/features/books/presentation/widgets/book_lists_card.dart';
import 'package:mediavore/features/library/presentation/pages/list_page.dart';
import 'package:mediavore/features/library/presentation/widgets/list_dialogs.dart';
import 'package:mediavore/features/library/presentation/widgets/lists_overview.dart';
import 'package:mediavore/features/media_details/presentation/pages/seen_history_page.dart';
import 'package:mediavore/features/search/presentation/providers/search_provider.dart';
import 'package:provider/provider.dart';

/// Library tab: Lists and History behind a segment, with a media type filter
/// shared by both.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.scannerBuilder});

  /// Replaces the camera of the QR import (tests).
  final ListScannerBuilder? scannerBuilder;

  /// Media types offered by the filter; books are added when the library
  /// holds at least one.
  static const List<MediaType> filterTypes = [MediaType.movie, MediaType.tv];

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  /// `null` shows every kind.
  MediaKind? _kind;

  /// TMDB type of the filter; `null` for every kind and for books.
  MediaType? get _type => _kind?.mediaType;

  void _openList(String name) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListPage(initialList: name, typeFilter: _type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final libraryProvider = context.watch<LibraryProvider?>();
    final searchProvider = libraryProvider == null
        ? context.watch<SearchProvider>()
        : null;
    final count = libraryProvider != null
        ? libraryProvider.countListEntries
        : searchProvider!.countListEntries;
    final section = context.select<SearchProvider, LibrarySection>(
      (p) => p.librarySection,
    );

    final bookLibrary = context.watch<BookLibraryProvider?>();
    final books = bookLibrary?.books ?? const <LibraryBook>[];
    final hasBooks = books.isNotEmpty;
    // The books filter goes away with the last book.
    final kind = !hasBooks && _kind == MediaKind.book ? null : _kind;
    final booksOnly = kind == MediaKind.book;

    String chipLabel(String label, int count) =>
        l10n.libraryTypeChip(label, count);

    return ColoredBox(
      color: context.appColors.bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.navLibrary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AppSegmented<LibrarySection>(
                segments: [
                  AppSegment(
                    value: LibrarySection.lists,
                    label: l10n.librarySectionLists,
                  ),
                  AppSegment(
                    value: LibrarySection.history,
                    label: l10n.navHistory,
                  ),
                ],
                selected: section,
                onChanged: context.read<SearchProvider>().setLibrarySection,
              ),
            ),
            const SizedBox(height: 4),
            FilterChipRow(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              chips: [
                AppFilterChip(
                  label: chipLabel(
                    l10n.libraryTypeAll,
                    count(null) + books.length,
                  ),
                  selected: kind == null,
                  onTap: () => setState(() => _kind = null),
                ),
                for (final type in LibraryPage.filterTypes)
                  AppFilterChip(
                    label: chipLabel(
                      type == MediaType.tv
                          ? l10n.commonTvShows
                          : l10n.commonMovies,
                      count(type),
                    ),
                    icon: MediaKind.fromMediaType(type).icon,
                    selected: kind == MediaKind.fromMediaType(type),
                    onTap: () =>
                        setState(() => _kind = MediaKind.fromMediaType(type)),
                  ),
                if (hasBooks)
                  AppFilterChip(
                    label: chipLabel(l10n.discoverTypeBooks, books.length),
                    icon: MediaKind.book.icon,
                    selected: booksOnly,
                    onTap: () => setState(() => _kind = MediaKind.book),
                  ),
              ],
            ),
            Expanded(
              // Both sections stay alive so each keeps its state.
              child: IndexedStack(
                index: section.index,
                children: [
                  ListsOverview(
                    type: _type,
                    onOpenList: _openList,
                    scannerBuilder: widget.scannerBuilder,
                    showMediaLists: !booksOnly,
                    books: hasBooks && (kind == null || booksOnly)
                        ? BookListsCard(
                            booksOf: bookLibrary!.ofStatus,
                            onOpen: (status) =>
                                BookListPage.show(context, status),
                          )
                        : null,
                  ),
                  SeenHistoryPage(kindFilter: kind, externalTypeFilter: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

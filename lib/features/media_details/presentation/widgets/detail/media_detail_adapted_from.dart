import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/section_header.dart';
import 'package:mediavore/features/books/domain/entities/source_book_link.dart';

/// "Adapted from" section of a media detail page: the books a film or series
/// is based on, with the ones already in the library flagged.
class MediaDetailAdaptedFrom extends StatelessWidget {
  const MediaDetailAdaptedFrom({
    super.key,
    required this.books,
    required this.onOpen,
  });

  final List<SourceBookLink> books;
  final ValueChanged<SourceBookLink> onOpen;

  @override
  Widget build(BuildContext context) {
    if (books.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: l10n.mediaAdaptedFromTitle),
        for (final book in books)
          ListTile(
            key: ValueKey('adaptedFrom_${book.source}_${book.sourceId}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.menu_book, color: colors.book),
            title: Text(
              book.title.isEmpty ? l10n.bookAdaptationUntitled : book.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: book.year == null ? null : Text('${book.year}'),
            trailing: book.inLibrary
                ? Text(
                    l10n.mediaAdaptedFromInLibrary,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.success,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : const Icon(Icons.chevron_right),
            onTap: () => onOpen(book),
          ),
      ],
    );
  }
}

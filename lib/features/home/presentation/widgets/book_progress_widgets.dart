import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/app_card.dart';
import 'package:mediavore/core/widgets/app_tap_target.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/core/widgets/media_poster_card.dart';
import 'package:mediavore/core/widgets/media_progress_bar.dart';
import 'package:mediavore/core/widgets/type_chip.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/home/presentation/home_formatters.dart';
import 'package:mediavore/features/home/presentation/widgets/in_progress_thumbnail.dart';

/// « p. x sur y », or « p. x » when the page count is unknown.
String bookPageLabel(AppLocalizations l10n, LibraryBook book) {
  final total = book.pageCount;
  return total != null && total > 0
      ? l10n.bookPageOf(book.currentPage, total)
      : l10n.bookPageOnly(book.currentPage);
}

MediaPosterData _cover(LibraryBook book, {String? caption}) => MediaPosterData(
  title: book.title,
  kind: MediaKind.book,
  imageUrl: book.coverUrl,
  caption: caption,
);

Widget? _bar(AppLocalizations l10n, LibraryBook book, {double height = 6}) {
  final progress = book.progress;
  if (progress == null) return null;
  return MediaProgressBar(
    value: progress,
    kind: MediaKind.book,
    height: height,
    semanticLabel: bookPageLabel(l10n, book),
  );
}

/// Round button that opens the book page with the focus in its page field.
class _UpdatePageButton extends StatelessWidget {
  const _UpdatePageButton({
    required this.title,
    required this.onPressed,
    this.filled = true,
  });

  final String title;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return IconButton(
      constraints: const BoxConstraints(
        minWidth: kMinTapTarget,
        minHeight: kMinTapTarget,
      ),
      tooltip: context.l10n.homeUpdateBookPage(title),
      onPressed: onPressed,
      style: filled
          ? IconButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
            )
          : null,
      icon: const Icon(Icons.edit_note, size: 22),
    );
  }
}

/// "Resume" card of a book being read: cover, « p. x sur y », progress and
/// the button that opens the page update.
class BookProgressCard extends StatelessWidget {
  const BookProgressCard({
    super.key,
    required this.book,
    required this.onOpen,
    required this.onUpdatePage,
  });

  final LibraryBook book;
  final VoidCallback onOpen;
  final VoidCallback onUpdatePage;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final bar = _bar(l10n, book);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: MediaPosterCard(
              compact: true,
              onTap: onOpen,
              data: _cover(book),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const TypeChip(kind: MediaKind.book),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(bookPageLabel(l10n, book), style: textTheme.bodySmall),
                if (bar != null) ...[const SizedBox(height: 6), bar],
              ],
            ),
          ),
          const SizedBox(width: 12),
          _UpdatePageButton(title: book.title, onPressed: onUpdatePage),
        ],
      ),
    );
  }
}

/// Thumbnail of a book being read in the "Also in progress" row.
class BookProgressThumbnail extends StatelessWidget {
  const BookProgressThumbnail({
    super.key,
    required this.book,
    required this.now,
    required this.onOpen,
  });

  final LibraryBook book;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final caption = [
      bookPageLabel(l10n, book),
      formatLastActivity(l10n, book.updatedAt, now),
    ].join(' · ');
    return SizedBox(
      width: kInProgressThumbnailWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          MediaPosterCard(
            compact: true,
            onTap: onOpen,
            data: _cover(book, caption: caption),
          ),
          const SizedBox(height: 4),
          _bar(l10n, book, height: 4) ?? const SizedBox(height: 4),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Row of the "In progress" page for a book being read.
class BookProgressRow extends StatelessWidget {
  const BookProgressRow({
    super.key,
    required this.book,
    required this.now,
    required this.onOpen,
    required this.onUpdatePage,
  });

  final LibraryBook book;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback onUpdatePage;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final bar = _bar(l10n, book);
    final label = [
      bookPageLabel(l10n, book),
      formatLastActivity(l10n, book.updatedAt, now),
    ].join(' · ');
    return Material(
      color: colors.surface,
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: InkWell(
                onTap: onOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: kMinTapTarget),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      12,
                      10,
                      8,
                      10,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 40,
                          child: ExcludeSemantics(
                            child: MediaPosterCard(
                              compact: true,
                              data: _cover(book),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  const TypeChip(kind: MediaKind.book),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      book.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(label, style: textTheme.bodySmall),
                              if (bar != null) ...[
                                const SizedBox(height: 6),
                                bar,
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _UpdatePageButton(
            title: book.title,
            onPressed: onUpdatePage,
            filled: false,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

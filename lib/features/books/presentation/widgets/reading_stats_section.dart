import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/core/widgets/media_progress_bar.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/services/reading_stats.dart';
import 'package:mediavore/features/books/presentation/widgets/book_lists_card.dart';
import 'package:mediavore/features/books/presentation/widgets/book_poster.dart';

/// « Lecture » section of the Statistics page: reads, titles finished out of
/// the library, pages, average and the books being read.
class ReadingStatsSection extends StatelessWidget {
  const ReadingStatsSection({super.key, required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final number = NumberFormat.decimalPattern(l10n.localeName);
    final average = stats.averagePages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Row(
          key: const Key('reading_stats_reads'),
          label: l10n.statsReadingReads,
          value: number.format(stats.reads),
        ),
        _Row(
          key: const Key('reading_stats_finished'),
          label: l10n.statsReadingFinished,
          value: l10n.statsReadingFinishedValue(
            stats.booksRead,
            stats.totalBooks,
          ),
        ),
        _Row(
          key: const Key('reading_stats_pages'),
          label: l10n.statsReadingPages,
          value: number.format(stats.pagesRead),
        ),
        if (average != null)
          _Row(
            key: const Key('reading_stats_average'),
            label: l10n.statsReadingAverage,
            value: l10n.readingPages(average),
          ),
        if (stats.reading.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            bookListName(l10n, BookStatus.reading),
            style: textTheme.labelLarge?.copyWith(color: colors.text2),
          ),
          for (final book in stats.reading)
            Padding(
              key: ValueKey('reading_stats_book_${book.id}'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        bookPageLabel(l10n, book),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.text2,
                        ),
                      ),
                    ],
                  ),
                  if (book.progress case final progress?) ...[
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                      child: MediaProgressBar(
                        value: progress,
                        kind: MediaKind.book,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 8),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

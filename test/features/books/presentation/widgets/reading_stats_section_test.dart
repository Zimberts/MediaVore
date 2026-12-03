import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/media_progress_bar.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/services/reading_stats.dart';
import 'package:mediavore/features/books/presentation/widgets/reading_stats_section.dart';
import 'package:mediavore/l10n/generated/app_localizations.dart';

import '../../../../helpers/library_books.dart';

void main() {
  Widget wrap(ReadingStats stats) => MaterialApp(
    locale: const Locale('fr'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: const DefaultLightPalette().toThemeData(),
    home: Scaffold(body: ReadingStatsSection(stats: stats)),
  );

  String valueOf(WidgetTester tester, String key) => tester
      .widgetList<Text>(
        find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)),
      )
      .last
      .data!;

  group('ReadingStatsSection', () {
    testWidgets('should show reads, titles finished, pages and average', (
      tester,
    ) async {
      final stats = ReadingStats.of([
        testLibraryBook(1, pages: 1200, reads: 2),
        testLibraryBook(2, pages: 300, reads: 1),
        testLibraryBook(3),
      ]);

      await tester.pumpWidget(wrap(stats));

      final number = NumberFormat.decimalPattern('fr');
      expect(valueOf(tester, 'reading_stats_reads'), '3');
      expect(valueOf(tester, 'reading_stats_finished'), '2 sur 3');
      expect(valueOf(tester, 'reading_stats_pages'), number.format(2700));
      expect(valueOf(tester, 'reading_stats_average'), '900 pages');
      expect(find.text('Livres lus, relectures comprises'), findsOneWidget);
    });

    testWidgets('should hide the average when no read has a page count', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(ReadingStats.of([testLibraryBook(1, reads: 1)])),
      );

      expect(find.byKey(const Key('reading_stats_average')), findsNothing);
      expect(valueOf(tester, 'reading_stats_pages'), '0');
    });

    testWidgets('should list books being read with their progress', (
      tester,
    ) async {
      final stats = ReadingStats.of([
        testLibraryBook(
          1,
          status: BookStatus.reading,
          pages: 400,
          currentPage: 100,
        ),
        testLibraryBook(2, status: BookStatus.reading, currentPage: 30),
      ]);

      await tester.pumpWidget(wrap(stats));

      expect(find.text('En cours'), findsOneWidget);
      expect(find.text('p. 100 sur 400'), findsOneWidget);
      expect(find.text('p. 30'), findsOneWidget);
      // Only the book with a page count has a bar.
      expect(find.byType(MediaProgressBar), findsOneWidget);
    });
  });
}

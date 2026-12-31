import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/utils/formatters.dart';
import 'package:mediavore/features/media_details/domain/entities/stats_types.dart';
import 'package:mediavore/features/media_details/domain/services/stats_calculator.dart';
import 'package:mediavore/features/media_details/presentation/pages/hall_of_fame_ranking_page.dart';
import 'package:mediavore/l10n/generated/app_localizations.dart';

void main() {
  const movieEntries = [
    HallOfFameEntry(
      title: 'Dune 2',
      count: 3,
      runtime: 510,
      tmdbId: 222,
      mediaType: MediaType.movie,
      posterPath: '/dune2.jpg',
      mediaTitle: 'Dune 2',
      rank: 1,
    ),
    HallOfFameEntry(
      title: 'Dune 1',
      count: 2,
      runtime: 330,
      tmdbId: 111,
      mediaType: MediaType.movie,
      posterPath: '/dune1.jpg',
      mediaTitle: 'Dune 1',
      rank: 2,
    ),
  ];

  const episodeEntries = [
    HallOfFameEntry(
      title: 'Breaking Bad S1E1',
      count: 4,
      runtime: 232,
      tmdbId: 201,
      mediaType: MediaType.tv,
      posterPath: '/breakingbad.jpg',
      seasonNumber: 1,
      episodeNumber: 1,
      mediaTitle: 'Breaking Bad',
      rank: 1,
    ),
  ];

  Widget wrap(Widget child) {
    return MaterialApp(
      locale: const Locale('fr'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );
  }

  group('HallOfFameRankingPage', () {
    testWidgets('renders ranks, titles and values in sorted order', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          const HallOfFameRankingPage(
            category: HallOfFameCategory.movie,
            entries: movieEntries,
            metric: StatsMetric.entries,
            periodLabel: '2026',
          ),
        ),
      );

      expect(find.text('Classement : films les plus vus'), findsOneWidget);
      expect(find.text('entrées · 2026'), findsOneWidget);

      // Ranks
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      // Trailing values (entries metric): counts.
      expect(find.text('3 entrées'), findsOneWidget);
      expect(find.text('2 entrées'), findsOneWidget);

      // Secondary metric as subtitle: watch time.
      expect(find.text('8 h 30 min'), findsOneWidget);
      expect(find.text('5 h 30 min'), findsOneWidget);

      // Sorted: Dune 2 (rank 1) above Dune 1 (rank 2).
      expect(
        tester.getTopLeft(find.text('Dune 2')).dy,
        lessThan(tester.getTopLeft(find.text('Dune 1')).dy),
      );
    });

    testWidgets('draws the runtime value with formatWatchTime when metric is '
        'runtime', (tester) async {
      await tester.pumpWidget(
        wrap(
          const HallOfFameRankingPage(
            category: HallOfFameCategory.movie,
            entries: movieEntries,
            metric: StatsMetric.runtime,
          ),
        ),
      );

      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(find.text('durée'), findsOneWidget);
      // Trailing values: watch time; subtitles: counts.
      expect(find.text(Formatters.formatWatchTime(510, fr)), findsOneWidget);
      expect(find.text(Formatters.formatWatchTime(330, fr)), findsOneWidget);
      expect(find.text('3 entrées'), findsOneWidget);
      expect(find.text('2 entrées'), findsOneWidget);
    });

    testWidgets('forwards the tapped entry as a MediaItem to onOpen', (
      tester,
    ) async {
      MediaItem? opened;
      await tester.pumpWidget(
        wrap(
          HallOfFameRankingPage(
            category: HallOfFameCategory.movie,
            entries: movieEntries,
            metric: StatsMetric.entries,
            onOpen: (context, item) => opened = item,
          ),
        ),
      );

      await tester.tap(find.text('Dune 1'));
      expect(opened, isNotNull);
      expect(opened!.id, 111);
      expect(opened!.title, 'Dune 1');
      expect(opened!.mediaType, MediaType.movie);
      expect(opened!.posterPath, '/dune1.jpg');
    });

    testWidgets('opens the series for an episode row', (tester) async {
      MediaItem? opened;
      await tester.pumpWidget(
        wrap(
          HallOfFameRankingPage(
            category: HallOfFameCategory.episode,
            entries: episodeEntries,
            metric: StatsMetric.runtime,
            onOpen: (context, item) => opened = item,
          ),
        ),
      );

      expect(find.text('Classement : épisodes les plus vus'), findsOneWidget);
      await tester.tap(find.text('Breaking Bad S1E1'));

      expect(opened, isNotNull);
      expect(opened!.id, 201);
      expect(opened!.title, 'Breaking Bad');
      expect(opened!.mediaType, MediaType.tv);
      expect(opened!.posterPath, '/breakingbad.jpg');
    });

    testWidgets('shows the no-data text for an empty ranking', (tester) async {
      await tester.pumpWidget(
        wrap(
          const HallOfFameRankingPage(
            category: HallOfFameCategory.series,
            entries: [],
            metric: StatsMetric.entries,
          ),
        ),
      );

      expect(find.text('Classement : séries les plus vues'), findsOneWidget);
      expect(
        find.text('Aucune donnée de visionnage pour cette période'),
        findsOneWidget,
      );
      expect(find.byType(ListTile), findsNothing);
    });
  });
}

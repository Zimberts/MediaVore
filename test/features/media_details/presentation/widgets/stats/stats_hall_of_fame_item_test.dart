import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/media_details/domain/services/stats_calculator.dart';
import 'package:mediavore/features/media_details/presentation/widgets/stats/stats_hall_of_fame_item.dart';
import 'package:mediavore/features/media_details/presentation/widgets/stats/stats_types.dart';
import 'package:mediavore/l10n/generated/app_localizations.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      locale: const Locale('fr'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SizedBox(height: 300, child: child)),
    );
  }

  group('HallOfFameItem runtime metric', () {
    testWidgets('should format the runtime with the watch-time formatter', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          const HallOfFameItem(
            label: 'Most Watched Movie',
            entry: HallOfFameEntry(
              title: 'Inception',
              count: 3,
              runtime: 90,
              tmdbId: 101,
              mediaType: MediaType.movie,
              mediaTitle: 'Inception',
              rank: 1,
            ),
            metric: StatsMetric.runtime,
          ),
        ),
      );

      expect(find.text('1 h 30 min'), findsOneWidget);
      expect(find.text('1.5 h'), findsNothing);
    });

    testWidgets('should be tappable only when onTap is set', (tester) async {
      await tester.pumpWidget(
        wrap(
          const HallOfFameItem(
            label: 'Most Watched Movie',
            entry: HallOfFameEntry(
              title: 'Inception',
              count: 3,
              runtime: 90,
              tmdbId: 101,
              mediaType: MediaType.movie,
              mediaTitle: 'Inception',
              rank: 1,
            ),
            metric: StatsMetric.entries,
          ),
        ),
      );

      expect(find.byType(InkWell), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);

      var taps = 0;
      await tester.pumpWidget(
        wrap(
          HallOfFameItem(
            label: 'Most Watched Movie',
            entry: const HallOfFameEntry(
              title: 'Inception',
              count: 3,
              runtime: 90,
              tmdbId: 101,
              mediaType: MediaType.movie,
              mediaTitle: 'Inception',
              rank: 1,
            ),
            metric: StatsMetric.entries,
            onTap: () => taps++,
          ),
        ),
      );

      expect(find.byType(InkWell), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await tester.tap(find.byType(InkWell));
      expect(taps, 1);
    });
  });
}

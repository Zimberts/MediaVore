import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/features/media_details/presentation/widgets/stats/stats_activity_chart.dart';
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

  BarTooltipItem? tooltipItem(WidgetTester tester, double value) {
    final barChart = tester.widget<BarChart>(find.byType(BarChart));
    return barChart.data.barTouchData.touchTooltipData.getTooltipItem(
      BarChartGroupData(x: 0, barRods: [BarChartRodData(toY: value)]),
      0,
      BarChartRodData(toY: value),
      0,
    );
  }

  group('ActivityChart tooltip', () {
    testWidgets('should show a readable duration for the time metric', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          ActivityChart(
            items: [
              SeenItem(
                tmdbId: 1,
                type: MediaType.movie,
                title: 'Long Film',
                runtime: 2340,
                seenDate: DateTime(2026, 5, 10),
              ),
            ],
            metric: StatsMetric.runtime,
            scope: StatsScope.specificMonth,
            year: '2026',
            month: 'May',
          ),
        ),
      );

      final tooltip = tooltipItem(tester, 2340.0);

      expect(tooltip, isNotNull);
      expect(tooltip!.text, contains('1 j 15 h'));
    });

    testWidgets('should show the log count on the entries metric', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          ActivityChart(
            items: [
              SeenItem(
                tmdbId: 1,
                type: MediaType.movie,
                title: 'Long Film',
                runtime: 90,
                seenDate: DateTime(2026, 5, 10),
              ),
            ],
            metric: StatsMetric.entries,
            scope: StatsScope.specificMonth,
            year: '2026',
            month: 'May',
          ),
        ),
      );

      final single = tooltipItem(tester, 1.0);
      final several = tooltipItem(tester, 3.0);

      expect(single, isNotNull);
      expect(single!.text, endsWith('1 entrée'));
      expect(several, isNotNull);
      expect(several!.text, endsWith('3 entrées'));
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
            data: ('Inception', 3, 90),
            metric: StatsMetric.runtime,
          ),
        ),
      );

      expect(find.text('1 h 30 min'), findsOneWidget);
      expect(find.text('1.5 h'), findsNothing);
    });
  });
}

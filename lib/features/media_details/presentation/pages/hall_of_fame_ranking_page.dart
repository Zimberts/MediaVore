import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/utils/formatters.dart';
import 'package:mediavore/features/media_details/domain/services/stats_calculator.dart';
import 'package:mediavore/features/media_details/presentation/pages/media_detail_page.dart';
import 'package:mediavore/features/media_details/presentation/widgets/stats/stats_types.dart';

/// Full ranking behind one Hall of Fame row of the stats page: lists every
/// candidate of [category] best first for [metric].
///
/// [entries] is a snapshot computed by the stats page when opening the page.
class HallOfFameRankingPage extends StatelessWidget {
  final HallOfFameCategory category;
  final List<HallOfFameEntry> entries;
  final StatsMetric metric;
  final String? periodLabel;

  /// Replaces the default "open the detail page" tap action (tests).
  final void Function(BuildContext, MediaItem)? onOpen;

  /// Name of the route pushed by [show].
  static const String routeName = '/stats/hall_of_fame';

  const HallOfFameRankingPage({
    super.key,
    required this.category,
    required this.entries,
    required this.metric,
    this.periodLabel,
    this.onOpen,
  });

  /// Opens the ranking of [category] as a pushed page with a back button,
  /// listing the [entries] snapshot for [metric]. Completes when closed.
  static Future<void> show(
    BuildContext context, {
    required HallOfFameCategory category,
    required List<HallOfFameEntry> entries,
    required StatsMetric metric,
    String? periodLabel,
    void Function(BuildContext, MediaItem)? onOpen,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: routeName),
        builder: (context) => HallOfFameRankingPage(
          category: category,
          entries: entries,
          metric: metric,
          periodLabel: periodLabel,
          onOpen: onOpen,
        ),
      ),
    );
  }

  String _title(AppLocalizations l10n) {
    switch (category) {
      case HallOfFameCategory.movie:
        return l10n.statsRankingMovies;
      case HallOfFameCategory.series:
        return l10n.statsRankingSeries;
      case HallOfFameCategory.episode:
        return l10n.statsRankingEpisodes;
    }
  }

  void _open(BuildContext context, HallOfFameEntry entry) {
    final open = onOpen ?? _openDetail;
    open(
      context,
      MediaItem(
        id: entry.tmdbId,
        title: entry.mediaTitle,
        overview: '',
        releaseDate: '',
        mediaType: entry.mediaType,
        posterPath: entry.posterPath,
      ),
    );
  }

  static void _openDetail(BuildContext context, MediaItem item) {
    unawaited(MediaDetailPage.show(context, item));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final metricLabel = statsMetricLabel(context, metric);
    final period = periodLabel;
    final headerLine = (period == null || period.isEmpty)
        ? metricLabel
        : '$metricLabel · $period';

    final byRuntime = metric == StatsMetric.runtime;

    return Scaffold(
      appBar: AppBar(title: Text(_title(l10n))),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              headerLine,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(child: Text(l10n.statsNoDataForPeriod))
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        key: Key('hof_ranking_row_$index'),
                        leading: Text(
                          '${entry.rank}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        title: Text(
                          titleOrUnknown(entry.title, l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          byRuntime
                              ? l10n.statsLogCount(entry.count)
                              : Formatters.formatWatchTime(entry.runtime, l10n),
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: Text(
                          byRuntime
                              ? Formatters.formatWatchTime(entry.runtime, l10n)
                              : l10n.statsLogCount(entry.count),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        onTap: () => _open(context, entry),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

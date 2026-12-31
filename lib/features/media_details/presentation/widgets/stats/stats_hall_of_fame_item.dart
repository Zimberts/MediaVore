import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/utils/formatters.dart';
import 'package:mediavore/features/media_details/domain/services/stats_calculator.dart';
import 'package:mediavore/features/media_details/presentation/widgets/stats/stats_types.dart';

class HallOfFameItem extends StatelessWidget {
  final String label;
  final HallOfFameEntry? entry;
  final StatsMetric metric;

  /// When set, the row is a tappable button opening the full ranking.
  final VoidCallback? onTap;

  const HallOfFameItem({
    super.key,
    required this.label,
    this.entry,
    required this.metric,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final title = entry?.title;
    final count = entry?.count;
    final runtime = entry?.runtime;

    if (title == null || count == null || runtime == null) {
      return const SizedBox.shrink();
    }

    final valueDisplay = metric == StatsMetric.entries
        ? context.l10n.statsLogCount(count)
        : Formatters.formatWatchTime(runtime, context.l10n);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueDisplay,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ],
    );

    if (onTap == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: content,
      );
    }

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
            child: Center(child: content),
          ),
        ),
      ),
    );
  }
}

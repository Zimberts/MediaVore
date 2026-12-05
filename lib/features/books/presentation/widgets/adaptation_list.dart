import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/books/domain/entities/adaptation_link.dart';

/// Rows of films and series linked to a book (book page, author page).
class AdaptationList extends StatelessWidget {
  const AdaptationList({
    super.key,
    required this.links,
    required this.onOpen,
    this.onRemove,
    this.isSeen,
  });

  final List<AdaptationLink> links;
  final ValueChanged<AdaptationLink> onOpen;

  /// Shows a remove action on each row when given (manual links only).
  final ValueChanged<AdaptationLink>? onRemove;

  /// Whether the user already saw the linked title.
  final bool Function(AdaptationLink link)? isSeen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final link in links)
          ListTile(
            key: ValueKey('adaptation_${link.encoded}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              MediaKind.fromMediaType(link.type).icon,
              color: MediaKind.fromMediaType(link.type).color(colors),
            ),
            title: Text(
              _label(l10n, link),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSeen?.call(link) ?? false) ...[
                  Icon(Icons.check_circle, size: 16, color: colors.success),
                  const SizedBox(width: 4),
                  Text(
                    l10n.bookAdaptationSeen,
                    style: Theme.of(
                      context,
                    ).textTheme.labelSmall?.copyWith(color: colors.success),
                  ),
                  const SizedBox(width: 8),
                ],
                if (onRemove != null && link.manual)
                  IconButton(
                    key: ValueKey('adaptationRemove_${link.encoded}'),
                    tooltip: l10n.bookAdaptationRemove,
                    icon: Icon(Icons.link_off, color: colors.danger),
                    onPressed: () => onRemove!(link),
                  ),
              ],
            ),
            onTap: () => onOpen(link),
          ),
      ],
    );
  }

  String _label(AppLocalizations l10n, AdaptationLink link) {
    final kind = MediaKind.fromMediaType(link.type).label(l10n);
    final title = link.title?.trim();
    final shown = title == null || title.isEmpty
        ? l10n.bookAdaptationUntitled
        : title;
    final year = link.year;
    return '$kind · $shown${year == null ? '' : ' ($year)'}';
  }
}

import 'package:flutter/material.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/app_message.dart';
import 'package:mediavore/core/widgets/media_poster_card.dart';
import 'package:mediavore/features/search/presentation/providers/search_provider.dart';
import 'package:provider/provider.dart';

class WatchlistIconButton extends StatelessWidget {
  final MediaItem item;
  final double? iconSize;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;

  /// Drawn over a poster: white icon on a dark disc instead of the theme
  /// colors. The disc is pulled into the top end corner at the same inset as
  /// the badges ([MediaPosterCard.badgeInset]) while the button keeps its
  /// 48 dp tap target.
  final bool onImage;

  const WatchlistIconButton({
    super.key,
    required this.item,
    this.iconSize,
    this.padding,
    this.constraints,
    this.onImage = false,
  });

  @override
  Widget build(BuildContext context) {
    final libraryProvider = context.watch<LibraryProvider?>();
    final searchProvider = libraryProvider == null
        ? context.watch<SearchProvider>()
        : null;
    final isInWatchlist = libraryProvider != null
        ? libraryProvider.isItemInList(item, 'watchlist')
        : searchProvider!.isItemInList(item, 'watchlist');
    final colors = context.appColors;

    return IconButton(
      iconSize: iconSize,
      // On an image the disc anchors to the top end corner at the same inset
      // as the badges; the 48 dp tap target itself stays put.
      padding: onImage
          ? (padding ??
                const EdgeInsetsDirectional.only(
                  top: MediaPosterCard.badgeInset,
                  end: MediaPosterCard.badgeInset,
                ))
          : (padding ?? const EdgeInsets.all(8.0)),
      alignment: onImage ? AlignmentDirectional.topEnd : null,
      constraints: constraints,
      icon: onImage
          ? Container(
              padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(
                color: MediaPosterCard.badgeBackground,
                shape: BoxShape.circle,
              ),
              child: Icon(
                isInWatchlist ? Icons.bookmark : Icons.bookmark_border,
                color: MediaPosterCard.onImage,
              ),
            )
          : Icon(
              isInWatchlist ? Icons.bookmark : Icons.bookmark_border,
              color: isInWatchlist ? colors.onWatchlist : null,
            ),
      onPressed: () async {
        try {
          if (libraryProvider != null) {
            await libraryProvider.toggleInList(item, 'watchlist');
          } else {
            await context.read<SearchProvider>().toggleInList(
              item,
              'watchlist',
            );
          }
        } catch (_) {
          if (context.mounted) {
            showAppMessage(context.l10n.searchErrorUnknown);
          }
        }
      },
      tooltip: isInWatchlist
          ? context.l10n.watchlistRemove
          : context.l10n.watchlistAdd,
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/widgets/media_poster_card.dart';
import 'package:mediavore/core/widgets/section_header.dart';

/// Selects and orders the TMDB `videos` shown in the trailers section.
///
/// Keeps YouTube videos with a non-empty `key`, then `type == 'Trailer'`
/// (falling back to `'Teaser'` when no trailer exists), and orders them by
/// [preferredLanguage] first, then English, then other or missing languages;
/// within a language, `official == true` first, then `published_at`
/// descending (missing last). The order is stable for equal keys.
List<Map<String, dynamic>> selectTrailerVideos(
  List<Map<String, dynamic>>? videos, {
  String? preferredLanguage,
}) {
  final candidates = (videos ?? const <Map<String, dynamic>>[]).where((v) {
    final key = v['key'];
    return v['site'] == 'YouTube' && key is String && key.isNotEmpty;
  }).toList();
  var selected = candidates.where((v) => v['type'] == 'Trailer').toList();
  if (selected.isEmpty) {
    selected = candidates.where((v) => v['type'] == 'Teaser').toList();
  }
  if (selected.length < 2) return selected;

  final indexed = <(int, Map<String, dynamic>)>[
    for (var i = 0; i < selected.length; i++) (i, selected[i]),
  ];
  indexed.sort((a, b) {
    final byOrder = _compareTrailerVideos(a.$2, b.$2, preferredLanguage);
    return byOrder != 0 ? byOrder : a.$1.compareTo(b.$1);
  });
  return [for (final entry in indexed) entry.$2];
}

/// Orders [a] before [b] by preferred language, English, official flag, then
/// `published_at` descending. Equal keys (no language, not official, no date)
/// compare as equal so the caller can keep the input order.
int _compareTrailerVideos(
  Map<String, dynamic> a,
  Map<String, dynamic> b,
  String? preferredLanguage,
) {
  final byLanguage = _trailerLanguageRank(
    a,
    preferredLanguage,
  ).compareTo(_trailerLanguageRank(b, preferredLanguage));
  if (byLanguage != 0) return byLanguage;
  final byOfficial = (a['official'] == true ? 0 : 1).compareTo(
    b['official'] == true ? 0 : 1,
  );
  if (byOfficial != 0) return byOfficial;
  final aDate = a['published_at'] as String?;
  final bDate = b['published_at'] as String?;
  if (aDate == null && bDate == null) return 0;
  if (aDate == null) return 1;
  if (bDate == null) return -1;
  return bDate.compareTo(aDate);
}

/// Lower is better: the preferred language, then English, then any other or
/// missing language.
int _trailerLanguageRank(Map<String, dynamic> video, String? preferred) {
  final language = video['iso_639_1'];
  if (preferred != null && language == preferred) return 0;
  if (language == 'en') return 1;
  return 2;
}

/// "Trailers" section: YouTube trailers of the title, ordered so the
/// preferred language comes first. Draws nothing when there is no trailer
/// (or teaser) on YouTube.
class MediaDetailTrailers extends StatelessWidget {
  const MediaDetailTrailers({
    super.key,
    required this.videos,
    required this.onOpen,
    this.onShare,
    this.preferredLanguage,
  });

  /// TMDB `videos` entries.
  final List<Map<String, dynamic>>? videos;

  /// Called with the YouTube link of the tapped trailer.
  final ValueChanged<String> onOpen;

  /// Called with the YouTube link of the long-pressed trailer (sharing it).
  final ValueChanged<String>? onShare;

  /// ISO 639-1 code of the preferred language; its videos come first.
  final String? preferredLanguage;

  @override
  Widget build(BuildContext context) {
    final trailers = selectTrailerVideos(
      videos,
      preferredLanguage: preferredLanguage,
    );
    if (trailers.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: context.l10n.detailTrailers),
        SizedBox(
          height: 100,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: trailers.length,
            itemBuilder: (context, index) {
              final key = trailers[index]['key'];
              final name = trailers[index]['name'];
              final url = 'https://www.youtube.com/watch?v=$key';
              return Semantics(
                button: true,
                label: name is String ? name : context.l10n.detailTrailers,
                child: GestureDetector(
                  onTap: () => onOpen(url),
                  onLongPress: onShare == null ? null : () => onShare!(url),
                  child: Container(
                    width: 160,
                    margin: const EdgeInsetsDirectional.only(end: 8),
                    decoration: BoxDecoration(
                      color: MediaPosterCard.badgeBackground,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedNetworkImage(
                            imageUrl:
                                'https://img.youtube.com/vi/$key/mqdefault.jpg',
                            fit: BoxFit.cover,
                            width: 160,
                          ),
                        ),
                        const Icon(
                          Icons.play_circle_fill,
                          color: MediaPosterCard.onImage,
                          size: 40,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

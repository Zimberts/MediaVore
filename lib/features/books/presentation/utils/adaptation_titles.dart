import 'package:flutter/foundation.dart';
import 'package:mediavore/features/books/domain/entities/adaptation_link.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

/// Fills the title (and release year) of every untitled [links] entry.
///
/// Manual links read from `LibraryBook.linkedMedia` carry no metadata until
/// now; their title comes from the media cache first, with live TMDB details
/// as a fallback. A link whose title cannot be resolved keeps its untitled
/// form so it is never hidden from the list.
Future<List<AdaptationLink>> completeAdaptationTitles(
  List<AdaptationLink> links,
  MediaRepository mediaRepository,
) async {
  final untitled = <int>[];
  for (var i = 0; i < links.length; i++) {
    final title = links[i].title;
    if (title == null || title.trim().isEmpty) untitled.add(i);
  }
  if (untitled.isEmpty) return links;

  final cached = await mediaRepository.getCachedMediaItems([
    for (final i in untitled) (links[i].tmdbId, links[i].type),
  ]);

  final result = [...links];
  final pending = <(int index, AdaptationLink link)>[];
  for (var i = 0; i < untitled.length; i++) {
    final link = links[untitled[i]];
    final item = i < cached.length ? cached[i] : null;
    if (item == null) {
      pending.add((untitled[i], link));
    } else {
      result[untitled[i]] = link.copyWith(
        title: item.title,
        year: item.releaseYearNumber,
      );
    }
  }

  await Future.wait([
    for (final (index, link) in pending)
      mediaRepository
          .getMediaDetails(link.tmdbId, type: link.type)
          .then(
            (details) => result[index] = link.copyWith(
              title: details.item.title,
              year: details.item.releaseYearNumber,
            ),
            onError: (Object error) {
              debugPrint(
                'completeAdaptationTitles: failed for ${link.encoded}: $error',
              );
              // Keep the untitled link so it is never hidden from the list.
              return link;
            },
          ),
  ]);
  return result;
}

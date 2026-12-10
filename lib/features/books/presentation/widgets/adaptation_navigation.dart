import 'package:flutter/material.dart';
import 'package:mediavore/features/books/domain/entities/adaptation_link.dart';
import 'package:mediavore/features/media_details/presentation/pages/media_detail_page.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

/// Opens the TMDB detail page of an [AdaptationLink].
///
/// Loads the full details first so the page shows the canonical item; a
/// failure is logged and leaves the current page in place.
Future<void> openAdaptationLink(
  BuildContext context,
  AdaptationLink link,
  MediaRepository? repository,
) async {
  if (repository == null) return;
  try {
    final details = await repository.getMediaDetails(
      link.tmdbId,
      type: link.type,
    );
    if (!context.mounted) return;
    await MediaDetailPage.show(context, details.item);
  } catch (error) {
    debugPrint('openAdaptationLink: failed for ${link.encoded}: $error');
  }
}

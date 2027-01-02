import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/media_details/presentation/pages/media_detail_page.dart';

/// Opens the media described by a release-notification [payload]
/// (`{"id":…,"type":"movie|tv"}`) on the app's [navigatorKey].
///
/// No-op when the payload is malformed or the navigator is not ready yet
/// (before the first frame, background isolates).
Future<void> openReleaseNotification(
  GlobalKey<NavigatorState> navigatorKey,
  String? payload,
) async {
  final context = navigatorKey.currentContext;
  if (context == null || payload == null || payload.isEmpty) return;
  final item = releaseItemFromPayload(payload);
  if (item == null) return;
  await MediaDetailPage.show(context, item);
}

/// The [MediaItem] a tapped notification refers to; `null` for a payload that
/// is not a `{"id":…,"type":"movie|tv"}` JSON object. `title` and `posterPath`
/// are read from the payload when present (legacy payloads without them still
/// parse; the detail page loads everything else from the network by id).
MediaItem? releaseItemFromPayload(String payload) {
  Object? decoded;
  try {
    decoded = jsonDecode(payload);
  } catch (_) {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final id = decoded['id'];
  final type = decoded['type'];
  if (id is! int || type is! String) return null;
  final mediaType = switch (type) {
    'movie' => MediaType.movie,
    'tv' => MediaType.tv,
    _ => null,
  };
  if (mediaType == null) return null;
  final title = decoded['title'];
  final posterPath = decoded['posterPath'];
  return MediaItem(
    id: id,
    title: title is String ? title : '',
    overview: '',
    releaseDate: '',
    mediaType: mediaType,
    posterPath: posterPath is String ? posterPath : null,
  );
}

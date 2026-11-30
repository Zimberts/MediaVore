import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:mediavore/core/utils/manual_poster_store.dart';
import 'package:mediavore/core/utils/tmdb_image_utils.dart';

/// Returns a [FileImage] when [posterPath] is a local file path, or `null`
/// for TMDB relative paths, HTTP(S) URLs, or empty values.
ImageProvider? localPosterImageProvider(String? posterPath) {
  if (!TmdbImageUtils.isLocalPath(posterPath)) return null;
  return FileImage(File(ManualPosterStore.resolve(posterPath!)));
}

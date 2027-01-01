import 'dart:io';

import 'package:injectable/injectable.dart';
import 'package:mediavore/core/images/app_image_cache.dart';
import 'package:mediavore/core/utils/tmdb_image_utils.dart';

/// Resolves a poster so a widget can display it from disk.
abstract class WidgetPosterResolver {
  /// Absolute path of the image of [posterPath] on disk, or `null` when the
  /// path is missing or no file can be obtained.
  Future<String?> resolve(String posterPath);
}

/// [WidgetPosterResolver] reading the poster from [AppImageCacheManager]: a
/// cached poster is shown without a network round trip; an uncached one is
/// fetched during the sync, and a failure simply drops the poster.
@LazySingleton(as: WidgetPosterResolver)
class PosterCacheResolver implements WidgetPosterResolver {
  @override
  Future<String?> resolve(String posterPath) async {
    // A local path (a book cover, a manual media local poster) is used
    // directly: the widgets only need a file on disk, not a TMDB URL.
    if (TmdbImageUtils.isLocalPath(posterPath)) {
      final file = File(_stripFileScheme(posterPath));
      if (file.existsSync()) return file.path;
      return null;
    }
    final url = TmdbImageUtils.buildUrl(posterPath);
    if (url == null) return null;
    try {
      final file = await AppImageCacheManager().getSingleFile(url);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// [path] without a leading `file://` scheme, so it can open as a [File].
  static String _stripFileScheme(String path) {
    return path.startsWith('file://') ? path.substring('file://'.length) : path;
  }
}

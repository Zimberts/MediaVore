import 'package:mediavore/core/domain/entities/media_item.dart';

/// An action requested by a tap on one of the Android home-screen widgets.
///
/// The widgets open the app with `mediavore://widget/<route>` URIs
/// (`media`, `home`, `upcoming`, `search`). [parse] turns such a URI into a
/// typed [WidgetLaunchRoute]; anything else — a share link, another host, an
/// unknown or malformed route — returns `null` and the app opens normally.
sealed class WidgetLaunchRoute {
  const WidgetLaunchRoute();

  /// Parses the URI a widget launch was opened with, or `null` when it is
  /// not one.
  ///
  /// `Uri.parse` lower-cases the scheme and the host of the URI, whatever
  /// casing the widget wrote them with, so only [uri.scheme] and [uri.host]
  /// match case-insensitively here; the path segment and the query keep
  /// theirs and are matched exactly.
  static WidgetLaunchRoute? parse(Uri uri) {
    if (uri.scheme != 'mediavore' || uri.host != 'widget') return null;
    final segments = uri.pathSegments;
    if (segments.length != 1) return null;
    return switch (segments.single) {
      'media' => _parseMedia(uri),
      'home' => const HomeLaunchRoute(),
      'upcoming' => const UpcomingLaunchRoute(),
      'search' => const SearchLaunchRoute(),
      _ => null,
    };
  }

  /// `mediavore://widget/media?type=movie|tv&id=<non-negative int>[&title=<urlencoded>]`.
  static MediaLaunchRoute? _parseMedia(Uri uri) {
    final type = switch (uri.queryParameters['type']) {
      'movie' => MediaType.movie,
      'tv' => MediaType.tv,
      _ => null,
    };
    if (type == null) return null;
    final id = int.tryParse(uri.queryParameters['id'] ?? '');
    if (id == null || id < 0) return null;
    final rawTitle = uri.queryParameters['title'];
    final title = (rawTitle == null || rawTitle.isEmpty) ? null : rawTitle;
    return MediaLaunchRoute(id: id, type: type, title: title);
  }
}

/// Opens the detail page of a TMDB title.
final class MediaLaunchRoute extends WidgetLaunchRoute {
  const MediaLaunchRoute({required this.id, required this.type, this.title});

  final int id;
  final MediaType type;

  /// Title baked into the URI by the widget, so the detail page's first frame
  /// is not empty until the network fetch completes; `null` for payloads
  /// without it.
  final String? title;
}

/// Selects the Home tab.
final class HomeLaunchRoute extends WidgetLaunchRoute {
  const HomeLaunchRoute();
}

/// Selects the Home tab and opens the Upcoming page.
final class UpcomingLaunchRoute extends WidgetLaunchRoute {
  const UpcomingLaunchRoute();
}

/// Selects the Discover tab and focuses its search field.
final class SearchLaunchRoute extends WidgetLaunchRoute {
  const SearchLaunchRoute();
}

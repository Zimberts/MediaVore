import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/features/home_widgets/presentation/launch/widget_launch_route.dart';

void main() {
  group('WidgetLaunchRoute.parse', () {
    test('should parse a media route with a tv id', () {
      final route = WidgetLaunchRoute.parse(
        Uri.parse('mediavore://widget/media?type=tv&id=123'),
      );
      expect(route, isA<MediaLaunchRoute>());
      expect((route as MediaLaunchRoute).id, 123);
      expect(route.type, MediaType.tv);
    });

    test('should parse a media route with a movie id', () {
      final route = WidgetLaunchRoute.parse(
        Uri.parse('mediavore://widget/media?type=movie&id=1'),
      );
      expect(route, isA<MediaLaunchRoute>());
      expect((route as MediaLaunchRoute).id, 1);
      expect(route.type, MediaType.movie);
    });

    test('should parse a media route with a url-encoded title', () {
      final route = WidgetLaunchRoute.parse(
        Uri.parse(
          'mediavore://widget/media?type=tv&id=123&title=Breaking%20Bad',
        ),
      );
      expect(route, isA<MediaLaunchRoute>());
      expect((route as MediaLaunchRoute).title, 'Breaking Bad');
    });

    test('should parse a media route without a title', () {
      final route = WidgetLaunchRoute.parse(
        Uri.parse('mediavore://widget/media?type=tv&id=123'),
      );
      expect(route, isA<MediaLaunchRoute>());
      expect((route as MediaLaunchRoute).title, isNull);
    });

    test('should treat a blank title as absent', () {
      final route = WidgetLaunchRoute.parse(
        Uri.parse('mediavore://widget/media?type=tv&id=123&title='),
      );
      expect(route, isA<MediaLaunchRoute>());
      expect((route as MediaLaunchRoute).title, isNull);
    });

    test('should parse the home route', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/home')),
        isA<HomeLaunchRoute>(),
      );
    });

    test('should parse the upcoming route', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/upcoming')),
        isA<UpcomingLaunchRoute>(),
      );
    });

    test('should parse the search route', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/search')),
        isA<SearchLaunchRoute>(),
      );
    });

    test('should ignore a media route with a missing id', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/media?type=tv')),
        isNull,
      );
    });

    test('should ignore a media route with a non-numeric id', () {
      expect(
        WidgetLaunchRoute.parse(
          Uri.parse('mediavore://widget/media?type=tv&id=abc'),
        ),
        isNull,
      );
    });

    test('should ignore a media route with a negative id', () {
      expect(
        WidgetLaunchRoute.parse(
          Uri.parse('mediavore://widget/media?type=tv&id=-1'),
        ),
        isNull,
      );
    });

    test('should ignore a media route with an unknown type', () {
      expect(
        WidgetLaunchRoute.parse(
          Uri.parse('mediavore://widget/media?type=show&id=123'),
        ),
        isNull,
      );
    });

    test('should ignore a media route missing both params', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/media')),
        isNull,
      );
    });

    test('should ignore an unknown host', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://other/home')),
        isNull,
      );
      expect(
        WidgetLaunchRoute.parse(Uri.parse('https://mediavore.app/')),
        isNull,
      );
    });

    test('should ignore an unknown route path', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/foo')),
        isNull,
      );
    });

    test('should ignore extra path segments', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/home/extra')),
        isNull,
      );
      expect(
        WidgetLaunchRoute.parse(
          Uri.parse('mediavore://widget/media/extra?type=tv&id=1'),
        ),
        isNull,
      );
    });

    test('should ignore a share link', () {
      expect(
        WidgetLaunchRoute.parse(
          Uri.parse('mediavore://share?name=Weekend&items=1:movie'),
        ),
        isNull,
      );
      expect(
        WidgetLaunchRoute.parse(
          Uri.parse('https://mediavore.app/share?name=Weekend&items=1:movie'),
        ),
        isNull,
      );
    });

    test('should accept an up-cased scheme and host (Uri.parse normalizes '
        'them), matching the path exactly', () {
      expect(
        WidgetLaunchRoute.parse(Uri.parse('MEDIAVORE://WIDGET/upcoming')),
        isA<UpcomingLaunchRoute>(),
      );
      // The path keeps its case: an up-cased segment is not a known route.
      expect(
        WidgetLaunchRoute.parse(Uri.parse('mediavore://widget/UPCOMING')),
        isNull,
      );
    });
  });
}

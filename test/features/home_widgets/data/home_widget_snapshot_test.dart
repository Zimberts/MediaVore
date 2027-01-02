import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/features/home_widgets/data/home_widget_snapshot.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final fr = lookupAppLocalizations(const Locale('fr'));
  final now = DateTime(2026, 6, 15, 12);

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('fr');
  });

  InProgressItem seriesItem({
    int tmdbId = 1,
    String title = 'Series',
    String? posterPath,
    int season = 1,
    int episode = 2,
    double? progress = 0.5,
    DateTime? lastActivity,
    bool paused = false,
  }) => InProgressItem(
    next: QuickAddItem(
      tmdbId: tmdbId,
      type: MediaType.tv,
      seasonNumber: season,
      episodeNumber: episode,
      insertedAt: DateTime(2026),
      title: title,
      posterPath: posterPath,
    ),
    seenEpisodes: progress == null ? 0 : (progress * 100).round(),
    totalEpisodes: progress == null ? null : 100,
    progress: progress,
    lastActivity: lastActivity ?? DateTime(2026, 6),
    paused: paused,
  );

  NotifiedItem releaseItem({
    int tmdbId = 1,
    MediaType type = MediaType.movie,
    String title = 'Release',
    String? posterPath,
    DateTime? releaseDate,
    int? seasonNumber,
    int? episodeNumber,
  }) => NotifiedItem(
    tmdbId: tmdbId,
    type: type,
    title: title,
    posterPath: posterPath,
    releaseDate: releaseDate,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
  );

  SeenItem seenEntry(int tmdbId, {MediaType type = MediaType.movie}) =>
      SeenItem(
        tmdbId: tmdbId,
        type: type,
        title: 'Seen',
        seenDate: DateTime(2026, 6),
      );

  HomeWidgetSnapshot build({
    List<InProgressItem> inProgress = const [],
    List<NotifiedItem> notified = const [],
    List<SeenItem> seen = const [],
    AppLocalizations? l10n,
  }) => buildHomeWidgetSnapshot(
    inProgress: inProgress,
    notified: notified,
    seen: seen,
    now: now,
    l10n: l10n ?? en,
  );

  group('HomeWidgetKind', () {
    test(
      'should expose the shared preferences key and provider of each widget',
      () {
        expect(HomeWidgetKind.upNext.key, 'up_next');
        expect(
          HomeWidgetKind.upNext.provider,
          'fr.zimberts.mediavore.widgets.UpNextWidgetProvider',
        );
        expect(HomeWidgetKind.upcoming.key, 'upcoming');
        expect(
          HomeWidgetKind.upcoming.provider,
          'fr.zimberts.mediavore.widgets.UpcomingWidgetProvider',
        );
        expect(HomeWidgetKind.search.key, 'search');
        expect(
          HomeWidgetKind.search.provider,
          'fr.zimberts.mediavore.widgets.SearchWidgetProvider',
        );
      },
    );
  });

  group('buildHomeWidgetSnapshot · Up next', () {
    test(
      'should order non-paused series by last activity, then paused ones',
      () {
        final snapshot = build(
          inProgress: [
            seriesItem(title: 'Old', lastActivity: DateTime(2026)),
            seriesItem(
              tmdbId: 4,
              title: 'Paused old',
              lastActivity: DateTime(2026, 2),
              paused: true,
            ),
            seriesItem(
              tmdbId: 3,
              title: 'Paused recent',
              lastActivity: DateTime(2026, 5),
              paused: true,
            ),
            seriesItem(
              tmdbId: 2,
              title: 'Recent',
              lastActivity: DateTime(2026, 6),
            ),
          ],
        );

        expect(
          [for (final row in snapshot.upNext.items) row.tmdbId],
          [2, 1, 3, 4],
        );
      },
    );

    test('should cap the list at 10 rows', () {
      final items = [for (var i = 0; i < 12; i++) seriesItem(tmdbId: i + 1)];
      final snapshot = build(inProgress: items);

      expect(snapshot.upNext.items, hasLength(10));
    });

    test('should label each row with its next episode', () {
      final snapshot = build(inProgress: [seriesItem(season: 2, episode: 5)]);
      final frSnapshot = build(
        inProgress: [seriesItem(season: 2, episode: 5)],
        l10n: fr,
      );

      expect(snapshot.upNext.items.single.subtitle, 'S2 E5');
      expect(frSnapshot.upNext.items.single.subtitle, 'S2 É5');
      expect(snapshot.upNext.items.single.type, MediaType.tv);
    });

    test(
      'should keep progress when known and null it when the total is unknown',
      () {
        final snapshot = build(
          inProgress: [seriesItem(), seriesItem(tmdbId: 2, progress: null)],
        );

        expect(snapshot.upNext.items[0].progress, 0.5);
        expect(snapshot.upNext.items[1].progress, isNull);
      },
    );

    test('should skip manual media with a negative tmdb id', () {
      final snapshot = build(
        inProgress: [
          seriesItem(tmdbId: -7, title: 'Manual'),
          seriesItem(tmdbId: 2, title: 'Real'),
        ],
      );

      expect([for (final row in snapshot.upNext.items) row.tmdbId], [2]);
    });

    test('should localize the title, the empty text and the description', () {
      final snapshot = build();

      expect(snapshot.upNext.header, 'Up next');
      expect(snapshot.upNext.empty, 'Nothing in progress.');
      expect(build(l10n: en).upNext.header, 'Up next');
      expect(build(l10n: fr).upNext.header, 'À regarder');
      expect(build(l10n: fr).upNext.empty, 'Rien en cours.');
    });
  });

  group('buildHomeWidgetSnapshot · Upcoming', () {
    test('should hide seen releases and TV releases older than 30 days', () {
      final snapshot = build(
        notified: [
          releaseItem(title: 'Seen movie'),
          releaseItem(
            tmdbId: 2,
            type: MediaType.tv,
            title: 'Old TV',
            releaseDate: DateTime(2026, 5),
          ),
          releaseItem(
            tmdbId: 3,
            title: 'Fresh',
            releaseDate: DateTime(2026, 7),
          ),
        ],
        seen: [seenEntry(1)],
      );

      expect([for (final row in snapshot.upcoming.items) row.tmdbId], [3]);
    });

    test('should drop releases without a date', () {
      final snapshot = build(
        notified: [
          releaseItem(title: 'Undated'),
          releaseItem(
            tmdbId: 2,
            title: 'Dated',
            releaseDate: DateTime(2026, 7),
          ),
        ],
      );

      expect([for (final row in snapshot.upcoming.items) row.tmdbId], [2]);
    });

    test('should order released, this week, this month, then later', () {
      final snapshot = build(
        notified: [
          releaseItem(title: 'Later', releaseDate: DateTime(2026, 10)),
          releaseItem(
            tmdbId: 2,
            title: 'Released',
            releaseDate: DateTime(2026, 6),
          ),
          releaseItem(
            tmdbId: 3,
            title: 'This week',
            releaseDate: DateTime(2026, 6, 16),
          ),
          releaseItem(
            tmdbId: 4,
            title: 'This month',
            releaseDate: DateTime(2026, 7),
          ),
        ],
      );

      expect(
        [for (final row in snapshot.upcoming.items) row.tmdbId],
        [2, 3, 4, 1],
      );
    });

    test('should cap the list at 10 rows', () {
      final notified = [
        for (var i = 0; i < 12; i++)
          releaseItem(tmdbId: i + 1, releaseDate: DateTime(2026, 6, 16 + i)),
      ];
      final snapshot = build(notified: notified);

      expect(snapshot.upcoming.items, hasLength(10));
    });

    test(
      'should label an already released row without a date, and date the rest',
      () {
        final released = releaseItem(
          title: 'Out',
          releaseDate: DateTime(2026, 6),
        );
        final upcoming = releaseItem(
          tmdbId: 9,
          title: 'Later',
          releaseDate: DateTime(2026, 7, 7),
        );
        final snapshot = build(notified: [released, upcoming]);
        final frSnapshot = build(notified: [released, upcoming], l10n: fr);
        final enRows = snapshot.upcoming.items;
        final frRows = frSnapshot.upcoming.items;

        expect(enRows[0].subtitle, 'Already released');
        expect(frRows[0].subtitle, 'Déjà sorties');
        expect(enRows[0].date, isNull);
        expect(frRows[0].date, isNull);
        expect(enRows[1].date, 'Tue, Jul 7');
        expect(frRows[1].date, 'mar. 7 juil.');
      },
    );

    test('should subtitle a future TV episode with its episode code', () {
      final snapshot = build(
        notified: [
          releaseItem(
            type: MediaType.tv,
            seasonNumber: 3,
            episodeNumber: 7,
            releaseDate: DateTime(2026, 7),
          ),
        ],
      );

      expect(snapshot.upcoming.items.single.subtitle, 'S3 E7');
    });

    test(
      'should subtitle an already released TV episode with its episode code',
      () {
        final releasedTv = releaseItem(
          type: MediaType.tv,
          seasonNumber: 3,
          episodeNumber: 7,
          releaseDate: DateTime(2026, 6),
        );
        final snapshot = build(notified: [releasedTv]);
        final frSnapshot = build(notified: [releasedTv], l10n: fr);
        final enRow = snapshot.upcoming.items.single;
        final frRow = frSnapshot.upcoming.items.single;

        expect(enRow.subtitle, 'Already released · S3 E7');
        expect(frRow.subtitle, 'Déjà sorti · S3 É7');
        // Still an already-released row: no date.
        expect(enRow.date, isNull);
        expect(frRow.date, isNull);
      },
    );

    test(
      'should localize the title and reuse the "Nothing planned" empty text',
      () {
        final snapshot = build();

        expect(snapshot.upcoming.header, 'Upcoming');
        expect(snapshot.upcoming.empty, 'Nothing planned.');
        expect(build(l10n: en).upcoming.header, 'Upcoming');
        expect(build(l10n: fr).upcoming.header, 'Prochaines sorties');
        expect(build(l10n: fr).upcoming.empty, 'Rien de prévu.');
      },
    );
  });

  group('buildHomeWidgetSnapshot · Search and empty state', () {
    test('should give the search widget its title and no rows', () {
      final snapshot = build();

      expect(snapshot.search.header, 'Search');
      expect(build(l10n: en).search.header, 'Search');
      expect(build(l10n: fr).search.header, 'Recherche');
      expect(snapshot.search.items, isEmpty);
    });

    test('should produce empty item lists when there is nothing to show', () {
      final snapshot = build();

      expect(snapshot.upNext.items, isEmpty);
      expect(snapshot.upcoming.items, isEmpty);
      expect(snapshot.search.items, isEmpty);
      expect(snapshot.upNext.empty, 'Nothing in progress.');
      expect(snapshot.upcoming.empty, 'Nothing planned.');
    });
  });

  group('Serialization', () {
    test('should round-trip a row through JSON', () {
      const row = HomeWidgetRow(
        tmdbId: 42,
        type: MediaType.tv,
        title: 'Severance',
        subtitle: 'S2 E5',
        date: 'Mon, Jun 1',
        progress: 0.25,
        posterFile: '/cache/w185.jpg',
      );

      expect(HomeWidgetRow.fromJson(row.toJson()), row);
    });

    test('should omit empty fields of a row', () {
      const row = HomeWidgetRow(
        tmdbId: 1,
        type: MediaType.movie,
        title: 'A movie',
        subtitle: 'Movie',
      );

      expect(row.toJson(), {
        'tmdbId': 1,
        'type': 'movie',
        'title': 'A movie',
        'subtitle': 'Movie',
      });
    });

    test(
      'should serialize a widget payload with labels, items and updatedAt',
      () {
        final snapshot = build(inProgress: [seriesItem(title: 'Show')]);
        final updatedAt = DateTime.utc(2026, 6, 15, 10);
        final payload =
            jsonDecode(snapshot.upNext.toPayload(updatedAt))
                as Map<String, dynamic>;

        expect(payload['header'], 'Up next');
        expect(payload['empty'], 'Nothing in progress.');
        expect(payload['description'], isNotEmpty);
        expect(payload['updatedAt'], '2026-06-15T10:00:00.000Z');
        final items = payload['items'] as List<dynamic>;
        expect(items, hasLength(1));
        expect((items.single as Map<String, dynamic>)['tmdbId'], 1);
      },
    );

    test('should round-trip the snapshot through its per-widget JSON', () {
      final snapshot = build(
        inProgress: [seriesItem()],
        notified: [releaseItem(tmdbId: 2, releaseDate: DateTime(2026, 7))],
      );
      final updatedAt = DateTime(2026, 6, 15, 12);

      expect(
        HomeWidgetSnapshot.fromJson(snapshot.toJson(updatedAt: updatedAt)),
        snapshot,
      );
    });
  });
}

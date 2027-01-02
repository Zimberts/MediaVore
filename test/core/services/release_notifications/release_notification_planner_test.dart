import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/services/release_notifications/release_notification_planner.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Standard FNV-1a 32-bit, duplicated here as an independent check that the
/// planner really does apply the offset basis, the prime and the 31-bit mask.
int fnv1a31(String seed) {
  final bytes = utf8.encode(seed);
  var hash = 0x811c9dc5;
  for (final byte in bytes) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

NotifiedItem _item({
  required int tmdbId,
  MediaType type = MediaType.movie,
  String title = 'Release',
  DateTime? releaseDate,
  int? season,
  int? episode,
}) => NotifiedItem(
  tmdbId: tmdbId,
  type: type,
  title: title,
  releaseDate: releaseDate,
  seasonNumber: season,
  episodeNumber: episode,
);

/// The planner fires at 09:00 in `tz.local`; this suite pins it to UTC so the
/// expected instants are `DateTime.utc` values (matching the service test).
void expectSameMoment(DateTime actual, DateTime expected) {
  expect(
    actual.isAtSameMomentAs(expected),
    true,
    reason:
        'expected ${actual.toIso8601String()} '
        'to be the same moment as ${expected.toIso8601String()}',
  );
}

void main() {
  late final tz.Location paris;
  setUpAll(() {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.UTC);
    paris = tz.getLocation('Europe/Paris');
  });

  const planner = ReleaseNotificationPlanner();

  group('ReleaseNotificationPlanner', () {
    test('should schedule a movie at 09:00 local on its release day', () {
      final plan = planner.buildPlan(
        items: [
          _item(
            tmdbId: 123,
            title: 'Dune',
            releaseDate: DateTime.utc(2025, 2, 10),
          ),
        ],
        now: DateTime.utc(2025, 1, 15, 12),
      );

      expect(plan.immediate, isEmpty);
      final entry = plan.upcoming.single;
      expect(entry.showImmediately, false);
      expect(entry.title, 'Dune');
      expect(entry.mediaType, MediaType.movie);
      expect(entry.seasonNumber, isNull);
      expect(entry.episodeNumber, isNull);
      expectSameMoment(entry.fireAt, DateTime.utc(2025, 2, 10, 9));
      expect(entry.fireAt.isAfter(DateTime.utc(2025, 1, 15, 12)), true);

      // Key: `<type>:<tmdbId>:<S>x<E>:<yyyy-mm-dd>` — empty S/E for movies.
      expect(entry.key, 'movie:123:x:2025-02-10');

      // Payload: what the tap handler needs to open the item.
      final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
      expect(payload['id'], 123);
      expect(payload['type'], 'movie');
      expect(payload['at'], entry.fireAt.millisecondsSinceEpoch);
      expect(payload['key'], entry.key);
      expect(payload['title'], 'Dune');
      expect(payload['posterPath'], isNull);
    });

    test('should build episode keys with season x episode for TV', () {
      final plan = planner.buildPlan(
        items: [
          _item(
            tmdbId: 7,
            type: MediaType.tv,
            title: 'Severance',
            releaseDate: DateTime.utc(2025, 2, 10),
            season: 2,
            episode: 4,
          ),
        ],
        now: DateTime.utc(2025, 1, 15, 12),
      );

      expect(plan.upcoming.single.key, 'tv:7:2x4:2025-02-10');
      expect(plan.upcoming.single.seasonNumber, 2);
      expect(plan.upcoming.single.episodeNumber, 4);
    });

    test(
      'should have stable bounded 31-bit ids derived from type and tmdbId',
      () {
        final first = planner.buildPlan(
          items: [
            _item(tmdbId: 123, releaseDate: DateTime.utc(2025, 2, 10)),
            _item(tmdbId: 456, releaseDate: DateTime.utc(2025, 2, 11)),
          ],
          now: DateTime.utc(2025, 1, 15, 12),
        );
        // Same items, shuffled: the plan sorts by fire time, so ids line up
        // position by position regardless of input order.
        final second = planner.buildPlan(
          items: [
            _item(tmdbId: 456, releaseDate: DateTime.utc(2025, 2, 11)),
            _item(tmdbId: 123, releaseDate: DateTime.utc(2025, 2, 10)),
          ],
          now: DateTime.utc(2025, 1, 15, 12),
        );

        expect(second.upcoming.first.id, first.upcoming.first.id);
        expect(second.upcoming.last.id, first.upcoming.last.id);

        for (final entry in first.upcoming) {
          final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
          expect(entry.id, fnv1a31('movie:${payload['id']}'));
          expect(entry.id, greaterThanOrEqualTo(0));
          expect(entry.id, lessThanOrEqualTo(0x7FFFFFFF));
        }
        // Movies and TV of the same tmdb id are distinct notifications.
        final crossType = planner.buildPlan(
          items: [
            _item(tmdbId: 123, releaseDate: DateTime.utc(2025, 2, 10)),
            _item(
              tmdbId: 123,
              type: MediaType.tv,
              releaseDate: DateTime.utc(2025, 2, 10),
            ),
          ],
          now: DateTime.utc(2025, 1, 15, 12),
        );
        expect(crossType.upcoming.map((e) => e.id).toSet().length, 2);
      },
    );

    test('should drop release days that are already over', () {
      final plan = planner.buildPlan(
        items: [
          _item(tmdbId: 1, releaseDate: DateTime.utc(2025, 1, 10)),
          _item(tmdbId: 2, releaseDate: DateTime.utc(2025, 1, 11)),
        ],
        now: DateTime.utc(2025, 1, 15, 12),
      );

      expect(plan.upcoming, isEmpty);
      expect(plan.immediate, isEmpty);
    });

    test('should schedule today before 09:00 and show now after 09:00', () {
      final beforeNine = planner.buildPlan(
        items: [_item(tmdbId: 3, releaseDate: DateTime.utc(2025, 1, 15))],
        now: DateTime.utc(2025, 1, 15, 8),
      );
      expect(beforeNine.upcoming, hasLength(1));
      expectSameMoment(
        beforeNine.upcoming.single.fireAt,
        DateTime.utc(2025, 1, 15, 9),
      );
      expect(beforeNine.immediate, isEmpty);

      final afterNine = planner.buildPlan(
        items: [_item(tmdbId: 3, releaseDate: DateTime.utc(2025, 1, 15))],
        now: DateTime.utc(2025, 1, 15, 18, 30),
      );
      expect(afterNine.upcoming, isEmpty);
      final immediate = afterNine.immediate.single;
      expect(immediate.showImmediately, true);
      expectSameMoment(immediate.fireAt, DateTime.utc(2025, 1, 15, 18, 30));
      expect(immediate.key, 'movie:3:x:2025-01-15');
    });

    test('should not re-announce a delivered release (history key)', () {
      final item = _item(tmdbId: 3, releaseDate: DateTime.utc(2025, 1, 15));
      final delivered = planner.buildPlan(
        items: [item],
        now: DateTime.utc(2025, 1, 15, 18, 30),
        deliveredKeys: const {'movie:3:x:2025-01-15'},
      );
      expect(delivered.upcoming, isEmpty);
      expect(delivered.immediate, isEmpty);

      // A key for a *different* release must not suppress this one.
      final deliveredOther = planner.buildPlan(
        items: [item],
        now: DateTime.utc(2025, 1, 15, 18, 30),
        deliveredKeys: const {'movie:4:x:2025-01-15'},
      );
      expect(deliveredOther.immediate, hasLength(1));
    });

    test('should cap at 50 upcoming and 50 immediate, soonest first', () {
      final many = [
        for (var i = 0; i < 60; i++)
          _item(
            tmdbId: 1000 + i,
            releaseDate: DateTime.utc(2025, 1, 16).add(Duration(days: i)),
          ),
      ];
      final plan = planner.buildPlan(
        items: many,
        now: DateTime.utc(2025, 1, 15, 12),
      );

      expect(
        plan.upcoming,
        hasLength(ReleaseNotificationPlanner.maxNotifications),
      );
      // Soonest first.
      for (var i = 1; i < plan.upcoming.length; i++) {
        expect(
          plan.upcoming[i].fireAt.isBefore(plan.upcoming[i - 1].fireAt),
          false,
        );
      }
      expectSameMoment(
        plan.upcoming.first.fireAt,
        DateTime.utc(2025, 1, 16, 9),
      );
      expectSameMoment(plan.upcoming.last.fireAt, DateTime.utc(2025, 3, 6, 9));

      final manyToday = [
        for (var i = 0; i < 60; i++)
          _item(tmdbId: 2000 + i, releaseDate: DateTime.utc(2025, 1, 15)),
      ];
      final immediatePlan = planner.buildPlan(
        items: manyToday,
        now: DateTime.utc(2025, 1, 15, 18),
      );
      expect(immediatePlan.upcoming, isEmpty);
      expect(
        immediatePlan.immediate,
        hasLength(ReleaseNotificationPlanner.maxNotifications),
      );
    });

    test('should skip manual items and items without a release date', () {
      final plan = planner.buildPlan(
        items: [
          _item(
            tmdbId: -1,
            title: 'manual',
            releaseDate: DateTime.utc(2025, 1, 30),
          ),
          _item(tmdbId: 5, title: 'no date'),
          NotifiedItem(tmdbId: -2, type: MediaType.movie, title: 'x'),
        ],
        now: DateTime.utc(2025, 1, 15, 12),
      );

      expect(plan.upcoming, isEmpty);
      expect(plan.immediate, isEmpty);
    });

    group('earlyReleaseDays (TV only)', () {
      // The hook is a per-series function: only series 10 shifts 3 days early.
      final early = ReleaseNotificationPlanner(
        earlyReleaseDays: (tmdbId) => tmdbId == 10 ? 3 : 0,
      );

      test('should shift TV fire days earlier and never movies', () {
        final plan = early.buildPlan(
          items: [
            _item(
              tmdbId: 10,
              type: MediaType.tv,
              releaseDate: DateTime.utc(2025, 1, 20),
            ),
            _item(
              tmdbId: 11,
              type: MediaType.tv,
              releaseDate: DateTime.utc(2025, 1, 20),
            ),
            _item(tmdbId: 13, releaseDate: DateTime.utc(2025, 1, 20)),
          ],
          now: DateTime.utc(2025, 1, 15, 12),
        );

        ReleaseNotificationPlanEntry byId(int id) => plan.upcoming.firstWhere(
          (e) => (jsonDecode(e.payload) as Map<String, dynamic>)['id'] == id,
        );
        expectSameMoment(byId(10).fireAt, DateTime.utc(2025, 1, 17, 9));
        expectSameMoment(byId(11).fireAt, DateTime.utc(2025, 1, 20, 9));
        expectSameMoment(byId(13).fireAt, DateTime.utc(2025, 1, 20, 9));
        // The history key keeps referencing the *release* date.
        expect(byId(10).key, 'tv:10:x:2025-01-20');
      });

      test('should drop a TV release whose shifted day is already over', () {
        final plan = early.buildPlan(
          items: [
            _item(
              tmdbId: 10,
              type: MediaType.tv,
              releaseDate: DateTime.utc(2025, 1, 17),
            ),
          ],
          now: DateTime.utc(2025, 1, 15, 12),
        );
        // 3 days early is 2025-01-14: past.
        expect(plan.upcoming, isEmpty);
        expect(plan.immediate, isEmpty);
      });

      test('should fire on the release day when no hook is provided', () {
        const plain = ReleaseNotificationPlanner();
        final plan = plain.buildPlan(
          items: [
            _item(
              tmdbId: 10,
              type: MediaType.tv,
              releaseDate: DateTime.utc(2025, 1, 20),
            ),
          ],
          now: DateTime.utc(2025, 1, 15, 12),
        );
        expectSameMoment(
          plan.upcoming.single.fireAt,
          DateTime.utc(2025, 1, 20, 9),
        );
      });
    });

    test('keysDueToday should report only releases due on the local day', () {
      final keys = planner.keysDueToday(
        items: [
          _item(tmdbId: 1, releaseDate: DateTime.utc(2025, 1, 15)),
          _item(tmdbId: 2, releaseDate: DateTime.utc(2025, 1, 16)),
          _item(
            tmdbId: 3,
            type: MediaType.tv,
            releaseDate: DateTime.utc(2025, 1, 15),
            season: 2,
            episode: 4,
          ),
        ],
        now: DateTime.utc(2025, 1, 15, 9, 5),
      );
      expect(keys, {'movie:1:x:2025-01-15', 'tv:3:2x4:2025-01-15'});
    });

    group('DST (Europe/Paris)', () {
      test(
        'should fire at 09:00 local wall time on both sides of the switch',
        () {
          // Winter: CET is UTC+1.
          final winter = planner.buildPlan(
            items: [_item(tmdbId: 1, releaseDate: DateTime.utc(2025, 2, 10))],
            now: DateTime.utc(2025),
            location: paris,
          );
          final winterFire = winter.upcoming.single.fireAt;
          expect(winterFire.hour, 9);
          expect(winterFire.timeZoneOffset, const Duration(hours: 1));
          expect(winterFire.toUtc(), DateTime.utc(2025, 2, 10, 8));

          // Summer: CEST is UTC+2.
          final summer = planner.buildPlan(
            items: [_item(tmdbId: 1, releaseDate: DateTime.utc(2025, 7, 10))],
            now: DateTime.utc(2025),
            location: paris,
          );
          final summerFire = summer.upcoming.single.fireAt;
          expect(summerFire.hour, 9);
          expect(summerFire.timeZoneOffset, const Duration(hours: 2));
          expect(summerFire.toUtc(), DateTime.utc(2025, 7, 10, 7));
        },
      );

      test('should fire on the DST transition day without drifting', () {
        // 2025-03-30: clocks jump 02:00 → 03:00 in Paris. 09:00 exists and is
        // CEST (UTC+2): the plan must not produce 08:00/10:00 or an exception.
        final plan = planner.buildPlan(
          items: [_item(tmdbId: 1, releaseDate: DateTime.utc(2025, 3, 30))],
          now: DateTime.utc(2025),
          location: paris,
        );
        final fire = plan.upcoming.single.fireAt;
        expect(fire.hour, 9);
        expect(fire.minute, 0);
        // The March night the clocks jump 02:00 → 03:00: 09:00 is CEST (+2).
        expect(fire.timeZoneOffset, const Duration(hours: 2));
        expect(fire.toUtc(), DateTime.utc(2025, 3, 30, 7));
      });
    });
  });
}

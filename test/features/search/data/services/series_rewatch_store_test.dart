import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/search/data/services/series_rewatch_store.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SeriesRewatchStore> storeWith(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    return SeriesRewatchStore(await SharedPreferences.getInstance());
  }

  group('SeriesRewatchStore', () {
    test('should read a rewatch start back, and clear it', () async {
      final store = await storeWith({
        '${SeriesRewatchStore.keyPrefix}100': '2025-01-15T08:00:00.000Z',
      });

      expect(store.get(100), DateTime.parse('2025-01-15T08:00:00.000Z'));
      expect(store.get(200), isNull);

      await store.clear(100);
      expect(store.get(100), isNull);
      expect(store.get(200), isNull);
    });

    test('should store a rewatch start as an ISO-8601 string', () async {
      final store = await storeWith({});
      final start = DateTime.utc(2025, 6, 1, 21, 30);

      await store.set(100, start);

      expect(store.get(100), start);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('${SeriesRewatchStore.keyPrefix}100'),
        '2025-06-01T21:30:00.000Z',
      );
    });

    test(
      'should read every rewatch start, skipping unparsable entries',
      () async {
        final store = await storeWith({
          '${SeriesRewatchStore.keyPrefix}100': '2025-01-15T08:00:00.000Z',
          '${SeriesRewatchStore.keyPrefix}200': '2024-03-01T00:00:00.000Z',
          // Unparsable id and date are skipped.
          '${SeriesRewatchStore.keyPrefix}abc': '2025-01-01T00:00:00.000Z',
          '${SeriesRewatchStore.keyPrefix}300': 'not-a-date',
          // A key without the prefix is left alone.
          'somethingElse': '2025-01-01T00:00:00.000Z',
        });

        expect(store.getAll(), {
          100: DateTime.parse('2025-01-15T08:00:00.000Z'),
          200: DateTime.parse('2024-03-01T00:00:00.000Z'),
        });
      },
    );

    test('should replace every stored start in replace mode', () async {
      final store = await storeWith({
        '${SeriesRewatchStore.keyPrefix}100': '2024-01-01T00:00:00.000Z',
        '${SeriesRewatchStore.keyPrefix}200': '2024-01-02T00:00:00.000Z',
      });

      await store.importAll({
        100: DateTime.utc(2025),
        300: DateTime.utc(2025, 1, 2),
      }, mode: ImportMode.replace);

      expect(store.getAll(), {
        100: DateTime.utc(2025),
        300: DateTime.utc(2025, 1, 2),
      });
    });

    test('should keep the most recent of the stored and imported start in '
        'merge mode', () async {
      final store = await storeWith({
        '${SeriesRewatchStore.keyPrefix}100': '2025-06-01T00:00:00.000Z',
        '${SeriesRewatchStore.keyPrefix}200': '2025-01-01T00:00:00.000Z',
      });

      // Imported 100 is older, imported 200 is newer, 300 is new.
      await store.importAll({
        100: DateTime.utc(2025),
        200: DateTime.utc(2025, 6, 15),
        300: DateTime.utc(2025, 3, 3),
      }, mode: ImportMode.merge);

      expect(store.getAll(), {
        100: DateTime.utc(2025, 6),
        200: DateTime.utc(2025, 6, 15),
        300: DateTime.utc(2025, 3, 3),
      });
    });

    test('should keep the most recent of the stored and imported start in '
        'append mode too', () async {
      final store = await storeWith({
        '${SeriesRewatchStore.keyPrefix}100': '2025-06-01T00:00:00.000Z',
      });

      await store.importAll({
        100: DateTime.utc(2025, 3, 3),
      }, mode: ImportMode.append);

      expect(store.get(100), DateTime.utc(2025, 6));
    });
  });
}

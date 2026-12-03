import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mediavore/core/di/definitions_loader.dart';
import 'package:mediavore/features/achievements/data/models/achievement_model.dart';
import 'package:mediavore/features/achievements/data/repositories/achievement_repository_impl.dart';
import 'package:mediavore/features/achievements/domain/entities/achievement.dart';
import 'package:mediavore/features/books/domain/services/reading_stats.dart';
import 'package:mediavore/features/media_details/data/models/media_list_item.dart';
import 'package:mediavore/features/media_details/data/models/seen_item_model.dart';
import 'package:mediavore/features/media_details/data/models/swipe_decision_model.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/mocks.dart';

class _Loader implements DefinitionsLoader {
  final List<Map<String, dynamic>> defs;
  _Loader(this.defs);
  @override
  Future<List<Map<String, dynamic>>> load() async => defs;
}

Map<String, dynamic> _def(String type, int target) => {
  'id': '${type}_$target',
  'title': 'T',
  'description': 'D',
  'iconPath': 'I',
  'type': type,
  'params': {'target': target},
};

FinishedRead _read(DateTime at, [int? pages]) =>
    (finishedAt: at, pageCount: pages);

void main() {
  late Isar isar;
  late MockMediaListLocalDataSource local;
  late MockBookLocalDataSource books;
  late String tempPath;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
    tempPath = '${Directory.current.path}/test/tmp_book_achievements';
    Directory(tempPath).createSync(recursive: true);
  });

  setUp(() async {
    isar = await Isar.open(
      [
        AchievementModelSchema,
        SeenItemModelSchema,
        MediaListItemSchema,
        SwipeDecisionModelSchema,
      ],
      directory: tempPath,
      name: 'test_book_achievements_db',
    );
    local = MockMediaListLocalDataSource();
    books = MockBookLocalDataSource();
    when(() => local.getAllSeenItems()).thenAnswer((_) async => []);
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
  });

  AchievementRepositoryImpl repo(
    List<Map<String, dynamic>> defs, {
    List<FinishedRead> reads = const [],
    bool withBooks = true,
  }) {
    when(() => books.getFinishedReads()).thenAnswer((_) async => reads);
    return AchievementRepositoryImpl(
      isar,
      local,
      definitionsLoader: _Loader(defs),
      bookSource: withBooks ? books : null,
    );
  }

  Future<Map<String, Achievement>> evaluate(
    AchievementRepositoryImpl r,
  ) async => {for (final a in await r.getAchievements()) a.id: a};

  group('books_read', () {
    test('should unlock the first tier on the first finished read', () async {
      final result = await evaluate(
        repo(
          [_def('books_read', 1), _def('books_read', 10)],
          reads: [_read(DateTime(2026, 5, 2), 300)],
        ),
      );

      expect(result['books_read_1']!.isUnlocked, isTrue);
      expect(result['books_read_1']!.unlockedAt, DateTime(2026, 5, 2));
      expect(result['books_read_10']!.isUnlocked, isFalse);
      expect(result['books_read_10']!.progressLabel, '1/10');
    });

    test('should count re-reads and date the target-th read', () async {
      final result = await evaluate(
        repo(
          [_def('books_read', 3)],
          reads: [
            _read(DateTime(2026, 3)),
            _read(DateTime(2026)),
            _read(DateTime(2026, 2)), // re-read of the same book
          ],
        ),
      );

      expect(result['books_read_3']!.isUnlocked, isTrue);
      expect(result['books_read_3']!.unlockedAt, DateTime(2026, 3));
    });

    test('should stay at 0 without a book source', () async {
      final result = await evaluate(
        repo([_def('books_read', 1)], withBooks: false),
      );

      expect(result['books_read_1']!.isUnlocked, isFalse);
      expect(result['books_read_1']!.progressLabel, '0/1');
    });

    test('should stay at 0 when the reads cannot be read', () async {
      final r = repo([_def('books_read', 1)]);
      when(() => books.getFinishedReads()).thenThrow(StateError('closed'));

      final result = await evaluate(r);

      expect(result['books_read_1']!.isUnlocked, isFalse);
    });

    test('should not read books when no book type is defined', () async {
      await evaluate(repo([_def('count', 1)]));

      verifyNever(() => books.getFinishedReads());
    });
  });

  group('pages_read', () {
    test(
      'should sum page counts and date the read reaching the target',
      () async {
        final result = await evaluate(
          repo(
            [_def('pages_read', 1000), _def('pages_read', 10000)],
            reads: [
              _read(DateTime(2026), 600),
              _read(DateTime(2026, 2)), // unknown page count
              _read(DateTime(2026, 3), 600), // re-read counts again
            ],
          ),
        );

        expect(result['pages_read_1000']!.isUnlocked, isTrue);
        expect(result['pages_read_1000']!.unlockedAt, DateTime(2026, 3));
        expect(result['pages_read_10000']!.isUnlocked, isFalse);
        expect(result['pages_read_10000']!.progressLabel, '1200/10000');
        expect(result['pages_read_10000']!.progress, closeTo(0.12, 1e-9));
      },
    );

    test('should relock when a read is deleted (not sticky)', () async {
      final r = repo(
        [_def('pages_read', 1000)],
        reads: [_read(DateTime(2026), 1200)],
      );
      final first = await evaluate(r);
      await r.unlockAchievement('pages_read_1000', DateTime(2026));
      when(() => books.getFinishedReads()).thenAnswer((_) async => []);

      final second = await evaluate(r);

      expect(first['pages_read_1000']!.isUnlocked, isTrue);
      expect(second['pages_read_1000']!.isUnlocked, isFalse);
    });
  });

  group('watchAchievements', () {
    test('should re-evaluate when the books change', () async {
      final changes = StreamController<void>.broadcast();
      when(() => books.watchChanges()).thenAnswer((_) => changes.stream);
      final r = repo([_def('books_read', 1)]);
      final emitted = <bool>[];
      final sub = r.watchAchievements().listen(
        (list) => emitted.add(list.single.isUnlocked),
      );

      when(
        () => books.getFinishedReads(),
      ).thenAnswer((_) async => [_read(DateTime(2026))]);
      changes.add(null);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(emitted, [true]);
      await sub.cancel();
      await changes.close();
    });
  });
}

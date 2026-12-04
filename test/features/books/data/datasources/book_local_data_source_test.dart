import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mediavore/features/books/data/datasources/book_local_data_source.dart';
import 'package:mediavore/features/books/data/models/book_model.dart';
import 'package:mediavore/features/books/data/models/book_read_model.dart';

void main() {
  const dirPath = 'test/tmp_book_local_data_source';
  late Isar isar;
  late BookLocalDataSource source;

  BookModel book(String sourceId, {int? pages}) => BookModel()
    ..source = 'openlibrary'
    ..sourceId = sourceId
    ..title = sourceId
    ..pageCount = pages
    ..addedAt = DateTime(2026)
    ..updatedAt = DateTime(2026);

  BookReadModel read(int bookId, DateTime at) => BookReadModel()
    ..bookId = bookId
    ..finishedAt = at;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    final dir = Directory(dirPath);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    isar = await Isar.open([
      BookModelSchema,
      BookReadModelSchema,
    ], directory: dirPath);
    source = BookLocalDataSource(isar);
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    final dir = Directory(dirPath);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  group('BookLocalDataSource.getFinishedReads', () {
    test('should list reads oldest first with their book page count', () async {
      await isar.writeTxn(() async {
        final dune = await isar.bookModels.put(book('dune', pages: 600));
        final manual = await isar.bookModels.put(book('m1'));
        await isar.bookReadModels.putAll([
          read(dune, DateTime(2026, 3)),
          read(manual, DateTime(2026)),
          read(dune, DateTime(2026, 2)),
          read(999, DateTime(2025)), // orphan
        ]);
      });

      final reads = await source.getFinishedReads();

      expect(reads, [
        (finishedAt: DateTime(2026), pageCount: null),
        (finishedAt: DateTime(2026, 2), pageCount: 600),
        (finishedAt: DateTime(2026, 3), pageCount: 600),
      ]);
    });
  });

  group('BookLocalDataSource.watchChanges', () {
    test('should fire when a book or a read changes', () async {
      var events = 0;
      final sub = source.watchChanges().listen((_) => events++);
      late int id;
      await isar.writeTxn(() async {
        id = await isar.bookModels.put(book('dune', pages: 600));
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, 1);

      await isar.writeTxn(() async {
        await isar.bookReadModels.put(read(id, DateTime(2026)));
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, 2);
      await sub.cancel();
    });
  });
}

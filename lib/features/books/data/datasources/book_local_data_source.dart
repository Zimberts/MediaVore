import 'package:injectable/injectable.dart';
import 'package:isar_community/isar.dart';
import 'package:mediavore/features/books/data/models/book_model.dart';
import 'package:mediavore/features/books/data/models/book_read_model.dart';
import 'package:mediavore/features/books/data/models/book_read_record.dart';
import 'package:mediavore/features/books/domain/services/book_progress_rules.dart';
import 'package:mediavore/features/books/domain/services/reading_stats.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:rxdart/rxdart.dart';

/// Raw access to the book collections for export, import and achievements.
@lazySingleton
class BookLocalDataSource {
  final Isar _isar;

  BookLocalDataSource(this._isar);

  /// Two reads of the same book closer than this are the same read on merge.
  static const mergeWindow = Duration(seconds: 1);

  Future<List<BookModel>> getAllModels() =>
      _isar.bookModels.where().sortBySource().thenBySourceId().findAll();

  /// Every read keyed by its book's `(source, sourceId)`, oldest first.
  /// Reads whose book no longer exists are left out.
  Future<List<BookReadRecord>> getAllReadRecords() async => [
    for (final (read, book) in await _readsWithBook())
      BookReadRecord(
        source: book.source,
        sourceId: book.sourceId,
        finishedAt: read.finishedAt,
      ),
  ];

  /// Every finished read with its book's page count, oldest first. Reads
  /// whose book no longer exists are left out.
  Future<List<FinishedRead>> getFinishedReads() async => [
    for (final (read, book) in await _readsWithBook())
      (finishedAt: read.finishedAt, pageCount: book.pageCount),
  ];

  /// Reads oldest first, each with its book; orphan reads are left out.
  Future<List<(BookReadModel, BookModel)>> _readsWithBook() async {
    final books = {
      for (final b in await _isar.bookModels.where().findAll()) b.id: b,
    };
    final reads = await _isar.bookReadModels
        .where()
        .sortByFinishedAt()
        .findAll();
    return [
      for (final r in reads)
        if (books[r.bookId] case final book?) (r, book),
    ];
  }

  /// Fires on any change to the books or their reads.
  Stream<void> watchChanges() => Rx.merge([
    _isar.bookModels.watchLazy(),
    _isar.bookReadModels.watchLazy(),
  ]);

  /// Imports [books] and [reads]. Must run inside a write transaction.
  ///
  /// The books category is present when [books] is non-empty: only then does
  /// [ImportMode.replace] clear the books and their reads.
  /// - Books are unique by `(source, sourceId)`: in append and merge modes an
  ///   existing book is kept; merge also keeps the more advanced progress
  ///   (higher current page, then further status, see [_isAhead]).
  /// - Reads attach to the book with the same key (imported or local) and are
  ///   skipped when none exists. Append writes them all; merge skips a read of
  ///   the same book within [mergeWindow].
  static Future<void> importInTxn(
    Isar isar, {
    required ImportMode mode,
    required List<BookModel> books,
    required List<BookReadRecord> reads,
  }) async {
    if (books.isEmpty && reads.isEmpty) return;
    if (mode == ImportMode.replace && books.isNotEmpty) {
      await isar.bookReadModels.clear();
      await isar.bookModels.clear();
    }

    final idsByKey = <String, int>{};
    for (final incoming in books) {
      final key = _key(incoming.source, incoming.sourceId);
      if (idsByKey.containsKey(key)) continue; // duplicate row in the file
      final existing = await isar.bookModels.getBySourceSourceId(
        incoming.source,
        incoming.sourceId,
      );
      if (existing == null) {
        incoming.id = Isar.autoIncrement;
        idsByKey[key] = await isar.bookModels.put(incoming);
        continue;
      }
      idsByKey[key] = existing.id;
      if (mode == ImportMode.merge && _isAhead(incoming, existing)) {
        // The local page count wins (it may be a manual correction): the
        // imported progress is re-applied within it.
        final change = BookProgressRules.applyPage(
          status: incoming.status,
          pageCount: existing.pageCount,
          requestedPage: incoming.currentPage,
        );
        existing
          ..currentPage = change.currentPage
          ..status = change.status
          ..updatedAt = incoming.updatedAt.isAfter(existing.updatedAt)
              ? incoming.updatedAt
              : existing.updatedAt;
        await isar.bookModels.put(existing);
      }
    }

    for (final read in reads) {
      final key = _key(read.source, read.sourceId);
      var bookId = idsByKey[key];
      if (bookId == null) {
        final local = await isar.bookModels.getBySourceSourceId(
          read.source,
          read.sourceId,
        );
        if (local == null) continue;
        bookId = idsByKey[key] = local.id;
      }
      if (mode == ImportMode.merge) {
        final duplicate = await isar.bookReadModels
            .where()
            .bookIdEqualTo(bookId)
            .filter()
            .finishedAtBetween(
              read.finishedAt.subtract(mergeWindow),
              read.finishedAt.add(mergeWindow),
            )
            .findFirst();
        if (duplicate != null) continue;
      }
      await isar.bookReadModels.put(
        BookReadModel()
          ..bookId = bookId
          ..finishedAt = read.finishedAt,
      );
    }
  }

  /// Whether [a] is further in its reading than [b]: higher page first, then
  /// « Lu » over « En cours » over « À lire » at the same page.
  static bool _isAhead(BookModel a, BookModel b) {
    if (a.currentPage != b.currentPage) return a.currentPage > b.currentPage;
    return a.status.index > b.status.index;
  }

  static String _key(String source, String sourceId) =>
      '$source\u0000$sourceId';
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/core/utils/history_grouping.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/media_details/presentation/history_entry.dart';

void main() {
  final day = DateTime(2026, 12, 2);

  final film = SeenItem(
    id: 1,
    tmdbId: 550,
    type: MediaType.movie,
    title: 'Fight Club',
    seenDate: day.add(const Duration(hours: 21)),
    runtime: 139,
  );
  final dune = LibraryBook(
    id: 7,
    source: 'openlibrary',
    sourceId: 'OL893415W',
    title: 'Dune',
    pageCount: 512,
    status: BookStatus.read,
    currentPage: 512,
    addedAt: day,
    updatedAt: day,
    reads: [
      BookRead(id: 1, bookId: 7, finishedAt: DateTime(2020, 5, 2)),
      BookRead(id: 2, bookId: 7, finishedAt: day.add(const Duration(hours: 9))),
    ],
  );

  group('historyEntries', () {
    test('should add one entry per finished read with its ordinal', () {
      final entries = historyEntries([film], [dune]);

      expect(entries.map((e) => e.kind), [
        MediaKind.movie,
        MediaKind.book,
        MediaKind.book,
      ]);
      final reads = entries.whereType<BookReadHistoryEntry>().toList();
      expect(reads.map((e) => e.ordinal), [1, 2]);
      expect(reads.last.date, day.add(const Duration(hours: 9)));
    });

    test('should skip books never finished', () {
      final reading = LibraryBook(
        id: 8,
        source: 'openlibrary',
        sourceId: 'OL1W',
        title: 'Ulysses',
        status: BookStatus.reading,
        currentPage: 10,
        addedAt: day,
        updatedAt: day,
      );
      expect(historyEntries(const [], [reading]), isEmpty);
    });
  });

  group('groupHistoryByDay', () {
    test('should put a finished book in its day without adding minutes', () {
      final entries = historyEntries([film], [dune])
        ..sort((a, b) => b.date.compareTo(a.date));

      final groups = groupHistoryByDay(
        entries,
        dateOf: (e) => e.date,
        runtimeOf: (e) => e.runtime,
      );

      expect(groups, hasLength(2));
      expect(groups.first.date, day);
      expect(groups.first.itemCount, 2);
      expect(groups.first.totalRuntimeMinutes, 139);
      expect(groups.last.date, DateTime(2020, 5, 2));
      expect(groups.last.hasAnyKnownRuntime, isFalse);
    });
  });
}

import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';

/// One line of the chronological history: a viewing, or a finished read of
/// a book.
sealed class HistoryEntry {
  const HistoryEntry();

  DateTime get date;
  String get title;
  MediaKind get kind;

  /// Minutes added to the day; books add none.
  int? get runtime;
}

final class SeenHistoryEntry extends HistoryEntry {
  const SeenHistoryEntry(this.item);

  final SeenItem item;

  @override
  DateTime get date => item.seenDate;

  @override
  String get title => item.title;

  @override
  MediaKind get kind => MediaKind.fromMediaType(item.type);

  @override
  int? get runtime => item.runtime;
}

final class BookReadHistoryEntry extends HistoryEntry {
  const BookReadHistoryEntry({
    required this.book,
    required this.read,
    required this.ordinal,
  });

  final LibraryBook book;
  final BookRead read;

  /// 1 for the first read of [book], 2 for the first re-read…
  final int ordinal;

  @override
  DateTime get date => read.finishedAt;

  @override
  String get title => book.title;

  @override
  MediaKind get kind => MediaKind.book;

  @override
  int? get runtime => null;
}

/// History entries of [seen] and of every finished read of [books].
List<HistoryEntry> historyEntries(
  List<SeenItem> seen,
  List<LibraryBook> books,
) => [
  for (final item in seen) SeenHistoryEntry(item),
  for (final book in books)
    for (var i = 0; i < book.reads.length; i++)
      BookReadHistoryEntry(book: book, read: book.reads[i], ordinal: i + 1),
];

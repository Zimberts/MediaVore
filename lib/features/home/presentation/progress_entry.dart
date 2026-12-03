import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';

/// A title in progress on Home and on the « En cours » page: a series with
/// its next episode, or a book being read.
sealed class ProgressEntry {
  const ProgressEntry();

  MediaKind get kind;

  /// Last viewing of the series, or last change of the book's page or
  /// status.
  DateTime get lastActivity;

  /// No activity for more than [InProgressItem.pauseAfter].
  bool get paused;

  /// Share done, from 0 to 1; `null` when the total is unknown.
  double? get progress;

  String? get title;

  /// Stable id within [kind] (TMDB id or local book id), for ties and keys.
  int get id;
}

final class SeriesProgress extends ProgressEntry {
  const SeriesProgress(this.item);

  final InProgressItem item;

  @override
  MediaKind get kind => MediaKind.series;

  @override
  DateTime get lastActivity => item.lastActivity;

  @override
  bool get paused => item.paused;

  @override
  double? get progress => item.progress;

  @override
  String? get title => item.title;

  @override
  int get id => item.tmdbId;
}

final class BookProgress extends ProgressEntry {
  const BookProgress(this.book, {required this.paused});

  /// [book] as an entry at [now].
  factory BookProgress.at(LibraryBook book, DateTime now) => BookProgress(
    book,
    paused: now.difference(book.updatedAt) > InProgressItem.pauseAfter,
  );

  final LibraryBook book;

  @override
  final bool paused;

  @override
  MediaKind get kind => MediaKind.book;

  @override
  DateTime get lastActivity => book.updatedAt;

  @override
  double? get progress => book.progress;

  @override
  String? get title => book.title;

  @override
  int get id => book.id;
}

/// Series and books being read (`BookStatus.reading`), most recent activity
/// first; ties by kind, then id.
List<ProgressEntry> mergeInProgress(
  List<InProgressItem> series,
  List<LibraryBook> readingBooks,
  DateTime now,
) => [
  for (final item in series) SeriesProgress(item),
  for (final book in readingBooks) BookProgress.at(book, now),
]..sort(compareByRecentActivity);

/// Most recent activity first; ties by kind, then id (stable order).
int compareByRecentActivity(ProgressEntry a, ProgressEntry b) {
  final byDate = b.lastActivity.compareTo(a.lastActivity);
  if (byDate != 0) return byDate;
  final byKind = a.kind.index.compareTo(b.kind.index);
  return byKind != 0 ? byKind : a.id.compareTo(b.id);
}

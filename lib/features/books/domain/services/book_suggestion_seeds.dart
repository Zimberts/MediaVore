import 'package:mediavore/features/books/domain/entities/library_book.dart';

/// Open Library subjects and authors to ask for swipe suggestions, most
/// frequent first.
class BookSuggestionSeeds {
  const BookSuggestionSeeds({
    this.subjects = const [],
    this.authorIds = const [],
  });

  final List<String> subjects;

  /// Bare Open Library author keys (`OL23919A`).
  final List<String> authorIds;
}

/// Picks the subjects and authors that appear most often across [books].
///
/// Ties keep the most recently seen spelling/key first. Empty values are
/// ignored.
BookSuggestionSeeds bookSuggestionSeeds(
  List<LibraryBook> books, {
  int maxSubjects = 3,
  int maxAuthors = 2,
}) {
  final subjects = <String, int>{};
  final authors = <String, int>{};
  for (final book in books) {
    for (final subject in book.subjects) {
      final value = subject.trim();
      if (value.isEmpty) continue;
      subjects[value] = (subjects[value] ?? 0) + 1;
    }
    for (final author in book.authorIds) {
      final value = author.trim();
      if (value.isEmpty) continue;
      authors[value] = (authors[value] ?? 0) + 1;
    }
  }
  return BookSuggestionSeeds(
    subjects: _mostFrequent(subjects, maxSubjects),
    authorIds: _mostFrequent(authors, maxAuthors),
  );
}

List<String> _mostFrequent(Map<String, int> counts, int limit) {
  final entries = counts.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return [for (final entry in entries.take(limit)) entry.key];
}

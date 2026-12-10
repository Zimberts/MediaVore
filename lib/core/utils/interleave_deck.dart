/// Interleaves [books] into [media], one book after every [every] media.
///
/// The deck starts with up to [every] media titles, then one book, and so on.
/// Leftovers of either list keep their order: a deck whose books run out is
/// the rest of [media], and a deck with no media is [books].
List<T> interleaveDeck<T>(List<T> media, List<T> books, {int every = 3}) {
  if (every < 1) {
    throw ArgumentError.value(every, 'every', 'must be at least 1');
  }
  if (books.isEmpty) return List<T>.of(media);
  if (media.isEmpty) return List<T>.of(books);

  final deck = <T>[];
  var mediaIndex = 0;
  var bookIndex = 0;
  while (mediaIndex < media.length || bookIndex < books.length) {
    for (var i = 0; i < every && mediaIndex < media.length; i++) {
      deck.add(media[mediaIndex++]);
    }
    if (bookIndex < books.length) {
      deck.add(books[bookIndex++]);
    }
  }
  return deck;
}

/// Whether a book slot is due after [mediaSinceBook] titles have been shown
/// since the last book.
///
/// This is the step [interleaveDeck] applies when building a mixed deck, made
/// available for streaming decks that insert books one at a time: the deck
/// starts with media, so the first book appears once [every] titles have
/// passed (the counter starts at 0).
bool bookSlotDue(int mediaSinceBook, {int every = 3}) =>
    mediaSinceBook >= every;

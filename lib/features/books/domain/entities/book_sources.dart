/// Known values of `LibraryBook.source`.
///
/// `(source, sourceId)` identifies a book across devices, exports and imports.
abstract final class BookSources {
  /// Open Library; `sourceId` is the bare work or edition key (`OL45804W`).
  static const openLibrary = 'openlibrary';

  /// Open Library result without a work key; `sourceId` is the ISBN-13.
  static const isbn = 'isbn';

  /// Book entered by hand; `sourceId` is a locally generated identifier.
  static const manual = 'manual';

  /// Normalizes an Open Library key (`/works/OL45804W`) to its last segment
  /// (`OL45804W`). Returns `null` for a blank key.
  static String? normalizeOpenLibraryKey(String? key) {
    if (key == null) return null;
    final segments = key.split('/').where((s) => s.trim().isNotEmpty);
    if (segments.isEmpty) return null;
    return segments.last.trim();
  }
}

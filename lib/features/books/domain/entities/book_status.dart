/// Reading status of a book in the user's library.
///
/// Persisted by name: renaming a value is a data migration.
enum BookStatus {
  /// In the « À lire » list, not started.
  toRead,

  /// Currently being read (or re-read).
  reading,

  /// Finished at least once; see the book's reads.
  read,
}

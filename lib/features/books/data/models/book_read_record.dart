/// A finished read identified by its book's portable key, as exchanged in
/// export archives (`book_reads.csv`), where local book ids are meaningless.
class BookReadRecord {
  final String source;
  final String sourceId;
  final DateTime finishedAt;

  const BookReadRecord({
    required this.source,
    required this.sourceId,
    required this.finishedAt,
  });
}

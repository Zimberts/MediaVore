import 'package:isar_community/isar.dart';

part 'book_read_model.g.dart';

/// Isar collection of finished reads: one row per read, re-reads included.
@collection
class BookReadModel {
  Id id = Isar.autoIncrement;

  /// [BookModel.id] of the book read.
  @Index()
  late int bookId;

  late DateTime finishedAt;
}

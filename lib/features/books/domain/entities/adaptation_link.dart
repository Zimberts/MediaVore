import 'package:equatable/equatable.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';

/// A film or series linked to a book of the library.
///
/// [manual] is `true` for a link the user picked; those are stored in
/// `LibraryBook.linkedMedia`. Wikidata results are shown but never stored.
class AdaptationLink extends Equatable {
  const AdaptationLink({
    required this.tmdbId,
    required this.type,
    this.title,
    this.year,
    this.manual = false,
  });

  final int tmdbId;
  final MediaType type;
  final String? title;
  final int? year;
  final bool manual;

  /// `id:type` form stored in `LibraryBook.linkedMedia` (`438631:movie`).
  String get encoded => '$tmdbId:${type.name}';

  AdaptationLink copyWith({String? title, int? year}) => AdaptationLink(
    tmdbId: tmdbId,
    type: type,
    title: title ?? this.title,
    year: year ?? this.year,
    manual: manual,
  );

  @override
  List<Object?> get props => [tmdbId, type, title, year, manual];
}

import 'package:equatable/equatable.dart';

/// A book Wikidata knows as the source of a film or series.
class WikidataBook extends Equatable {
  const WikidataBook({
    required this.label,
    this.openLibraryWorkId,
    this.openLibraryEditionId,
    this.isbn13,
    this.year,
  });

  /// Book title in the requested language (English fallback).
  final String label;

  /// Open Library work key (`OL893415W`), when Wikidata knows it.
  final String? openLibraryWorkId;

  /// Open Library edition key (`OL893527M`), when Wikidata knows it.
  final String? openLibraryEditionId;

  /// ISBN-13 of an edition, when Wikidata knows it.
  final String? isbn13;

  /// First publication year, when Wikidata knows it.
  final int? year;

  factory WikidataBook.fromJson(Map<String, dynamic> json) => WikidataBook(
    label: json['label'] as String? ?? '',
    openLibraryWorkId: json['openLibraryWorkId'] as String?,
    openLibraryEditionId: json['openLibraryEditionId'] as String?,
    isbn13: json['isbn13'] as String?,
    year: (json['year'] as num?)?.toInt(),
  );

  Map<String, dynamic> toJson() => {
    'label': label,
    'openLibraryWorkId': openLibraryWorkId,
    'openLibraryEditionId': openLibraryEditionId,
    'isbn13': isbn13,
    'year': year,
  };

  @override
  List<Object?> get props => [
    label,
    openLibraryWorkId,
    openLibraryEditionId,
    isbn13,
    year,
  ];
}

/// A film or series Wikidata knows as adapted from a book.
class WikidataAdaptation extends Equatable {
  const WikidataAdaptation({
    required this.tmdbId,
    required this.isTv,
    this.label,
    this.year,
  });

  /// TMDB identifier.
  final int tmdbId;

  /// Whether this is a TV series (`P4983`) rather than a film (`P4947`).
  final bool isTv;

  /// Title in the requested language (English fallback).
  final String? label;

  /// First release year, when Wikidata knows it.
  final int? year;

  factory WikidataAdaptation.fromJson(Map<String, dynamic> json) =>
      WikidataAdaptation(
        tmdbId: (json['tmdbId'] as num?)?.toInt() ?? 0,
        isTv: json['isTv'] == true,
        label: json['label'] as String?,
        year: (json['year'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
    'tmdbId': tmdbId,
    'isTv': isTv,
    'label': label,
    'year': year,
  };

  @override
  List<Object?> get props => [tmdbId, isTv, label, year];
}

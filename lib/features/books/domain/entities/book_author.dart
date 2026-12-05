import 'package:equatable/equatable.dart';

/// An author known to Open Library.
class BookAuthor extends Equatable {
  const BookAuthor({
    required this.key,
    required this.name,
    this.bio,
    this.photoUrl,
    this.birthDate,
    this.deathDate,
  });

  /// Open Library author key (`/authors/OL23919A`).
  final String key;

  final String name;
  final String? bio;
  final String? photoUrl;
  final String? birthDate;
  final String? deathDate;

  @override
  List<Object?> get props => [key, name, bio, photoUrl, birthDate, deathDate];
}

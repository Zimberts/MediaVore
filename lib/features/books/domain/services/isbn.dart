/// ISBN validation and ISBN-10 to ISBN-13 conversion.
abstract final class Isbn {
  /// Returns the ISBN-13 for [raw] (ISBN-10 or ISBN-13, hyphens and spaces
  /// allowed), or `null` when [raw] is not a valid ISBN (bad length or
  /// check digit).
  static String? toIsbn13(String? raw) {
    if (raw == null) return null;
    final value = raw.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (RegExp(r'^\d{13}$').hasMatch(value)) {
      return _isbn13CheckDigit(value.substring(0, 12)) == value[12]
          ? value
          : null;
    }
    if (RegExp(r'^\d{9}[\dX]$').hasMatch(value)) {
      if (!_isValidIsbn10(value)) return null;
      final stem = '978${value.substring(0, 9)}';
      return '$stem${_isbn13CheckDigit(stem)}';
    }
    return null;
  }

  static bool _isValidIsbn10(String value) {
    var sum = 0;
    for (var i = 0; i < 10; i++) {
      final char = value[i];
      final digit = char == 'X' ? 10 : int.parse(char);
      sum += digit * (10 - i);
    }
    return sum % 11 == 0;
  }

  static String _isbn13CheckDigit(String stem) {
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(stem[i]) * (i.isEven ? 1 : 3);
    }
    return ((10 - sum % 10) % 10).toString();
  }
}

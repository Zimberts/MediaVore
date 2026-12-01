import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/features/books/domain/services/isbn.dart';

void main() {
  group('Isbn.toIsbn13', () {
    test('should keep a valid ISBN-13 and strip hyphens', () {
      expect(Isbn.toIsbn13('978-0-441-17271-9'), '9780441172719');
    });

    test('should convert a valid ISBN-10 to ISBN-13', () {
      expect(Isbn.toIsbn13('0441172717'), '9780441172719');
    });

    test('should accept an X check digit in an ISBN-10', () {
      expect(Isbn.toIsbn13('080442957X'), '9780804429573');
    });

    test('should return null when the check digit is wrong', () {
      expect(Isbn.toIsbn13('9780441172710'), isNull);
      expect(Isbn.toIsbn13('0441172718'), isNull);
    });

    test('should return null when the length is wrong or input is null', () {
      expect(Isbn.toIsbn13('12345'), isNull);
      expect(Isbn.toIsbn13(null), isNull);
    });
  });
}

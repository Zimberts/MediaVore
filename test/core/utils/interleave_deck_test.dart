import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/utils/interleave_deck.dart';

void main() {
  group('interleaveDeck', () {
    const media = ['M1', 'M2', 'M3', 'M4', 'M5', 'M6', 'M7', 'M8'];
    const books = ['B1', 'B2', 'B3'];

    test('should put one book after every three media, by default', () {
      expect(interleaveDeck(media, books), [
        'M1',
        'M2',
        'M3',
        'B1',
        'M4',
        'M5',
        'M6',
        'B2',
        'M7',
        'M8',
        'B3',
      ]);
    });

    test('should follow a custom step for the books', () {
      expect(interleaveDeck(media, books, every: 2), [
        'M1',
        'M2',
        'B1',
        'M3',
        'M4',
        'B2',
        'M5',
        'M6',
        'B3',
        'M7',
        'M8',
      ]);
    });

    test('should alternate with every === 1', () {
      expect(interleaveDeck(['M1', 'M2'], ['B1', 'B2'], every: 1), [
        'M1',
        'B1',
        'M2',
        'B2',
      ]);
    });

    test('should start with media when both lists hold items', () {
      final deck = interleaveDeck(media, books);
      expect(deck.first, 'M1');
      expect(deck.take(3), ['M1', 'M2', 'M3']);
    });

    test('should append the remaining media once the books run out', () {
      final deck = interleaveDeck(media, const ['B1']);
      expect(deck, ['M1', 'M2', 'M3', 'B1', 'M4', 'M5', 'M6', 'M7', 'M8']);
    });

    test('should return the media unchanged when there are no books', () {
      expect(interleaveDeck(media, const []), media);
      expect(interleaveDeck(media, const []), isNot(same(media)));
    });

    test('should return the books unchanged when there is no media', () {
      expect(interleaveDeck(const [], books), books);
    });

    test('should keep the input order within each list', () {
      final deck = interleaveDeck(media, books);
      expect(
        deck.where(media.contains),
        media,
        reason: 'the media keep their relative order',
      );
      expect(
        deck.skip(3).where(books.contains),
        books,
        reason: 'the books keep their relative order',
      );
    });

    test('should preserve the element type', () {
      final deck = interleaveDeck<num>([1, 2, 3, 4], [10, 20], every: 2);
      expect(deck, [1, 2, 10, 3, 4, 20]);
      expect(deck, isA<List<num>>());
    });

    test('should reject a step below one', () {
      expect(() => interleaveDeck(media, books, every: 0), throwsArgumentError);
      expect(
        () => interleaveDeck(media, books, every: -2),
        throwsArgumentError,
      );
    });
  });

  group('bookSlotDue', () {
    test('should be due only once a full step of media titles has passed', () {
      expect(bookSlotDue(0), isFalse);
      expect(bookSlotDue(2), isFalse);
      expect(bookSlotDue(3), isTrue);
      expect(bookSlotDue(5), isTrue);
    });

    test('should honour a custom step', () {
      expect(bookSlotDue(1, every: 2), isFalse);
      expect(bookSlotDue(2, every: 2), isTrue);
      expect(bookSlotDue(4), isTrue);
      expect(bookSlotDue(4, every: 5), isFalse);
    });
  });
}

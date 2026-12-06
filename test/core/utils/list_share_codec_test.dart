import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/utils/list_share_codec.dart';

void main() {
  group('ListShareCodec', () {
    test('encodeV2 and decodeV2 roundtrip with movies and tv shows', () {
      final original = [
        const SharedMediaEntry(100, MediaType.movie),
        const SharedMediaEntry(105, MediaType.movie),
        const SharedMediaEntry(200, MediaType.movie),
        const SharedMediaEntry(
          100,
          MediaType.tv,
        ), // Same numeric ID, different type
        const SharedMediaEntry(350, MediaType.tv),
      ];

      final encoded = ListShareCodec.encodeV2(original);
      expect(encoded, isNotEmpty);
      expect(encoded.contains('='), isFalse); // padding stripped

      final decoded = ListShareCodec.decodeV2(encoded);
      expect(decoded.length, 5);
      expect(decoded, contains(const SharedMediaEntry(100, MediaType.movie)));
      expect(decoded, contains(const SharedMediaEntry(105, MediaType.movie)));
      expect(decoded, contains(const SharedMediaEntry(200, MediaType.movie)));
      expect(decoded, contains(const SharedMediaEntry(100, MediaType.tv)));
      expect(decoded, contains(const SharedMediaEntry(350, MediaType.tv)));
    });

    test('encodeV2 handles empty entries', () {
      final encoded = ListShareCodec.encodeV2([]);
      final decoded = ListShareCodec.decodeV2(encoded);
      expect(decoded, isEmpty);
    });

    test('decodeV2 handles malformed data gracefully without throwing', () {
      expect(ListShareCodec.decodeV2(''), isEmpty);
      expect(ListShareCodec.decodeV2('not-valid-base64!@#%^&*'), isEmpty);
      expect(ListShareCodec.decodeV2('dG9vLXNob3J0'), isEmpty);
    });

    test('decodeV1 parses comma-separated id:type correctly', () {
      const v1String = '101:movie,202:tv,invalid,303:movie';
      final entries = ListShareCodec.decodeV1(v1String);

      expect(entries.length, 3);
      expect(entries[0], const SharedMediaEntry(101, MediaType.movie));
      expect(entries[1], const SharedMediaEntry(202, MediaType.tv));
      expect(entries[2], const SharedMediaEntry(303, MediaType.movie));
    });

    test('decodeUri handles both v1 and v2 URLs and custom schemes', () {
      // v1
      final uriV1 = Uri.parse(
        'https://mediavore.app/share?name=TestList&items=10:movie,20:tv',
      );
      final payloadV1 = ListShareCodec.decodeUri(uriV1);
      expect(payloadV1, isNotNull);
      expect(payloadV1!.name, 'TestList');
      expect(payloadV1.entries.length, 2);

      // v2
      final entries = [
        const SharedMediaEntry(55, MediaType.movie),
        const SharedMediaEntry(77, MediaType.tv),
      ];
      final urlV2 = ListShareCodec.createShareUrl(
        listName: 'Summer Watchlist',
        entries: entries,
        customScheme: true,
      );
      expect(urlV2, startsWith('mediavore://share?v=2'));

      final uriV2 = Uri.parse(urlV2);
      final payloadV2 = ListShareCodec.decodeUri(uriV2);
      expect(payloadV2, isNotNull);
      expect(payloadV2!.name, 'Summer Watchlist');
      expect(payloadV2.version, 2);
      expect(
        payloadV2.entries,
        contains(const SharedMediaEntry(55, MediaType.movie)),
      );
      expect(
        payloadV2.entries,
        contains(const SharedMediaEntry(77, MediaType.tv)),
      );
    });

    test('v2 encoding size is much more compact than v1 for large lists', () {
      final entries = List.generate(
        100,
        (i) => SharedMediaEntry(
          1000 + i * 5,
          i % 2 == 0 ? MediaType.movie : MediaType.tv,
        ),
      );

      final v1Url = ListShareCodec.createShareUrl(
        listName: 'Huge',
        entries: entries,
        version: 1,
      );
      final v2Url = ListShareCodec.createShareUrl(
        listName: 'Huge',
        entries: entries,
      );

      // v1 is typically > 1500 chars, v2 is ~150-250 chars
      expect(v2Url.length, lessThan(v1Url.length ~/ 4));
    });

    test('createTogetherUrls chunks lists exceeding chunkSize', () {
      final entries = List.generate(
        350,
        (i) => SharedMediaEntry(i + 1, MediaType.movie),
      );

      final urls = ListShareCodec.createTogetherUrls(
        name: 'My Watchlist',
        entries: entries,
      );

      // 350 / 150 -> 3 chunks
      expect(urls.length, 3);
      expect(urls[0], contains('part=1/3'));
      expect(urls[1], contains('part=2/3'));
      expect(urls[2], contains('part=3/3'));

      // Parse each chunk and aggregate entries
      final allDecoded = <SharedMediaEntry>[];
      for (final url in urls) {
        final payload = ListShareCodec.parse(url);
        expect(payload, isNotNull);
        expect(payload!.name, 'My Watchlist');
        expect(payload.totalParts, 3);
        allDecoded.addAll(payload.entries);
      }

      expect(allDecoded.length, 350);
      expect(allDecoded.map((e) => e.id), List.generate(350, (i) => i + 1));
    });

    test('parse handles invalid or null safely', () {
      expect(ListShareCodec.parse(''), isNull);
      expect(ListShareCodec.parse('not a valid url'), isNull);
    });

    group('book work ids', () {
      test('encodeV2/decodeV2Payload round trip with book work ids', () {
        const entries = [
          SharedMediaEntry(100, MediaType.movie),
          SharedMediaEntry(200, MediaType.tv),
        ];
        // The section is delta-encoded, so ids come back sorted
        // numerically, whatever the input order.
        const bookWorkIds = ['OL45804W', 'OL893415W'];

        final encoded = ListShareCodec.encodeV2(
          entries,
          bookWorkIds: bookWorkIds,
        );
        final payload = ListShareCodec.decodeV2Payload(encoded);

        expect(payload.entries, entries);
        expect(payload.bookWorkIds, bookWorkIds);
      });

      test('encodeV2 sorts, dedupes and filters book work ids', () {
        final encoded = ListShareCodec.encodeV2(
          const [],
          bookWorkIds: [
            'OL45804W',
            'OL893415W',
            'OL45804W',
            'OL42W',
            'not-a-work-id',
            '',
          ],
        );
        final payload = ListShareCodec.decodeV2Payload(encoded);

        expect(payload.entries, isEmpty);
        expect(payload.bookWorkIds, ['OL42W', 'OL45804W', 'OL893415W']);
      });

      test(
        'backward compatible: old v2 reader ignores the trailing book section',
        () {
          const entries = [
            SharedMediaEntry(55, MediaType.movie),
            SharedMediaEntry(77, MediaType.tv),
          ];
          final withBooks = ListShareCodec.encodeV2(
            entries,
            bookWorkIds: const ['OL893415W', 'OL45804W'],
          );
          final withoutBooks = ListShareCodec.encodeV2(entries);

          // decodeV2 (the pre-books reader) sees exactly the same movies/tv
          // whether or not the payload carries a book section.
          expect(ListShareCodec.decodeV2(withBooks), entries);
          expect(
            ListShareCodec.decodeV2(withBooks),
            ListShareCodec.decodeV2(withoutBooks),
          );

          // A legacy payload (no book section) decodes to no book ids.
          final legacy = ListShareCodec.decodeV2Payload(withoutBooks);
          expect(legacy.entries, entries);
          expect(legacy.bookWorkIds, isEmpty);
        },
      );

      test('decodeUri fills bookWorkIds from a together URL', () {
        final url = ListShareCodec.createTogetherUrls(
          name: 'Léa',
          entries: const [SharedMediaEntry(1, MediaType.movie)],
          bookWorkIds: const ['OL893415W'],
        ).single;

        final payload = ListShareCodec.decodeUri(Uri.parse(url));
        expect(payload, isNotNull);
        expect(payload!.name, 'Léa');
        expect(payload.entries, const [SharedMediaEntry(1, MediaType.movie)]);
        expect(payload.bookWorkIds, ['OL893415W']);
      });

      test('createTogetherUrls works with only book work ids', () {
        final url = ListShareCodec.createTogetherUrls(
          entries: const [],
          bookWorkIds: const ['OL45804W', 'OL893415W'],
        ).single;

        final payload = ListShareCodec.parse(url);
        expect(payload, isNotNull);
        expect(payload!.entries, isEmpty);
        expect(payload.bookWorkIds, ['OL45804W', 'OL893415W']);
      });

      test('createTogetherUrls chunks book work ids together with entries', () {
        final entries = List.generate(
          200,
          (i) => SharedMediaEntry(
            i + 1,
            i.isEven ? MediaType.movie : MediaType.tv,
          ),
        );
        final bookWorkIds = List.generate(200, (i) => 'OL${1000 + i}W');

        final urls = ListShareCodec.createTogetherUrls(
          entries: entries,
          bookWorkIds: bookWorkIds,
        );

        // 200 / 150 -> 2 chunks, each carrying the same slice of both.
        expect(urls.length, 2);
        expect(urls[0], contains('part=1/2'));
        expect(urls[1], contains('part=2/2'));

        final allBooks = <String>[];
        for (final url in urls) {
          final payload = ListShareCodec.parse(url);
          expect(payload, isNotNull);
          allBooks.addAll(payload!.bookWorkIds);
        }
        expect(allBooks, bookWorkIds);
      });
    });
  });
}

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/utils/export_import_serializer.dart';

/// Archive holding [files] (name to CSV text).
List<int> _zip(Map<String, String> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    final bytes = utf8.encode(value);
    archive.addFile(ArchiveFile(key, bytes.length, bytes));
  }
  return ZipEncoder().encode(archive);
}

void main() {
  group('ExportEnvelope series rewatch starts', () {
    test('should restore every rewatch start when an envelope round-trips', () {
      final original = ExportEnvelope(
        version: 1,
        exportedAt: DateTime.utc(2025),
        rewatchStarts: {
          100: DateTime.utc(2025, 1, 15, 8),
          200: DateTime.utc(2024, 3),
        },
      );

      final parsed = ExportEnvelope.fromZipBytes(original.toZipBytes());

      expect(parsed.rewatchStarts, {
        100: DateTime.utc(2025, 1, 15, 8),
        200: DateTime.utc(2024, 3),
      });
      expect(parsed.warnings, isEmpty);
    });

    test('should write no rewatch.csv when nothing is being rewatched', () {
      final original = ExportEnvelope(
        version: 1,
        exportedAt: DateTime.utc(2025),
        rewatchStarts: <int, DateTime>{},
      );

      final names = ZipDecoder()
          .decodeBytes(original.toZipBytes())
          .map((f) => f.name);
      expect(names, isNot(contains('rewatch.csv')));
      expect(
        ExportEnvelope.fromZipBytes(original.toZipBytes()).rewatchStarts,
        isEmpty,
      );
    });

    test('should read an archive without rewatch.csv as empty, with no '
        'warning', () {
      final parsed = ExportEnvelope.fromZipBytes(
        _zip({
          'meta.csv':
              'version,exportedAt,source\r\n1,2025-06-01T10:00:00.000Z,\r\n',
          'seen.csv':
              'tmdbId,type,title,posterPath,seenDate,seasonNumber,'
              'episodeNumber,runtime,genres\r\n'
              '1,movie,A,,2025-01-01T00:00:00.000Z,,,,\r\n',
        }),
      );

      expect(parsed.rewatchStarts, isEmpty);
      expect(parsed.warnings, isEmpty);
    });

    test('should skip a row with a missing id or an unparsable date', () {
      final parsed = ExportEnvelope.fromZipBytes(
        _zip({
          'meta.csv':
              'version,exportedAt,source\r\n1,2025-06-01T10:00:00.000Z,\r\n',
          'rewatch.csv':
              'tmdbId,rewatchStart\r\n'
              '300,2025-01-15T08:00:00.000Z\r\n'
              'abc,2025-01-01T00:00:00.000Z\r\n'
              '400,not-a-date\r\n',
        }),
      );

      expect(parsed.rewatchStarts, {300: DateTime.utc(2025, 1, 15, 8)});
      expect(parsed.warnings, [
        'rewatch.csv row 3: invalid tmdbId "abc"',
        'rewatch.csv row 4: invalid rewatchStart "not-a-date"',
      ]);
    });
  });
}

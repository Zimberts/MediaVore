import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mediavore/core/utils/manual_poster_store.dart';

void main() {
  group('ManualPosterStore', () {
    const docs = 'test/tmp_manual_poster_store';
    final sep = Platform.pathSeparator;

    setUp(() {
      ManualPosterStore.docsDirForTesting = docs;
      final dir = Directory(docs);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
    });

    tearDown(() {
      ManualPosterStore.docsDirForTesting = null;
      final dir = Directory(docs);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('should resolve a relative path on the documents directory', () {
      expect(
        ManualPosterStore.resolve('manual_posters/p.jpg'),
        '$docs${sep}manual_posters${sep}p.jpg',
      );
    });

    test('should re-anchor a legacy absolute path on the current container', () {
      // iOS moves the app container on update: the old prefix is dropped.
      expect(
        ManualPosterStore.resolve(
          '/var/mobile/Containers/Data/Application/OLD/Documents/manual_posters/p.jpg',
        ),
        '$docs${sep}manual_posters${sep}p.jpg',
      );
    });

    test('should leave foreign paths and file URIs as plain paths', () {
      expect(ManualPosterStore.resolve('/sdcard/x/p.jpg'), '/sdcard/x/p.jpg');
      expect(ManualPosterStore.resolve('file:///tmp/p.jpg'), '/tmp/p.jpg');
      expect(ManualPosterStore.isManaged('/sdcard/x/p.jpg'), isFalse);
      expect(ManualPosterStore.isManaged(null), isFalse);
    });

    test('should copy a picked image and return a relative path', () async {
      final source = File('$docs${sep}picked.png')..writeAsBytesSync([1, 2]);

      final stored = await ManualPosterStore.importPicked(source.path);

      expect(stored, startsWith('manual_posters/poster_'));
      expect(stored, endsWith('.png'));
      expect(File(ManualPosterStore.resolve(stored)).readAsBytesSync(), [1, 2]);
    });

    test('should delete managed files only', () async {
      final source = File('$docs${sep}picked.png')..writeAsBytesSync([1]);
      final stored = await ManualPosterStore.importPicked(source.path);

      await ManualPosterStore.deleteIfManaged(source.path);
      await ManualPosterStore.deleteIfManaged(stored);

      expect(source.existsSync(), isTrue);
      expect(File(ManualPosterStore.resolve(stored)).existsSync(), isFalse);
    });
  });
}

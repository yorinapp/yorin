import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/book_file_detector.dart';

import 'novel_fixtures.dart';

void main() {
  test('replays the signature cases', () {
    final fixture = fixtureJson('bookfiles/signature-cases.json') as Map<String, dynamic>;
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases, isNotEmpty);
    for (final c in cases) {
      final file = c['file'] as String;
      final data = fixtureBytes('bookfiles/$file');
      final sha = c['sha256'] as String?;
      if (sha != null) expect(sha256.convert(data).toString(), sha, reason: '$file sha256');
      final path = '${novelFixtureRoot().path}/bookfiles/$file';
      expect(BookFileDetector.detectFile(path).name, c['expected'], reason: '$file (path)');
      expect(BookFileDetector.detect(data).name, c['expected'], reason: '$file (bytes)');
    }
  });

  test('hints and missing files', () {
    expect(BookFormat.fromHint(' AZW3 '), BookFormat.mobi);
    expect(BookFormat.fromHint('fb2.zip'), BookFormat.fb2Zip);
    expect(BookFormat.fromHint('exe'), isNull);
    expect(BookFormat.fromHint(null), isNull);
    expect(BookFormat.epub.readsInApp && BookFormat.pdf.readsInApp && !BookFormat.mobi.readsInApp, isTrue);
    final missing = '${novelFixtureRoot().path}/bookfiles/none.epub';
    expect(File(missing).existsSync(), isFalse);
    expect(BookFileDetector.detectFile(missing).rejection, BookFileRejection.unknown);
    expect(BookFileDetector.detect(Uint8List(0)).rejection, BookFileRejection.unknown);
    // A character cut by the 4096 limit is still text.
    final cut = Uint8List.fromList([...List.filled(4095, 0x61), 0xC3]);
    expect(BookFileDetector.detect(cut).format, BookFormat.txt);
  });
}

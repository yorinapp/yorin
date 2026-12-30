import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/epub.dart';
import 'package:yorin/domain/novels/novel_ids.dart';

import 'novel_fixtures.dart';

List<String> describe(List<EpubTocEntry> entries) =>
    [for (final e in entries) ...['${e.level}|${e.title}|${e.href}', ...describe(e.children)]];

List<String> describeJson(List<dynamic> entries) => [
      for (final e in entries.cast<Map<String, dynamic>>()) ...[
        '${e['level']}|${e['title']}|${e['href']}',
        ...describeJson(e['children'] as List),
      ],
    ];

void main() {
  for (final name in ['epub2-ncx', 'epub3-nav']) {
    test('$name parses like the fixture', () {
      final expected = fixtureJson('epub/$name.expected.json') as Map<String, dynamic>;
      final data = fixtureBytes('epub/$name.epub');
      final book = EpubBook.parse(data);

      final package = expected['package'] as Map<String, dynamic>;
      expect(book.packagePath, package['path']);
      expect(book.packageVersion, package['version']);
      expect(book.tocSource.name, package['tocSource']);

      final metadata = expected['metadata'] as Map<String, dynamic>;
      expect(book.metadata.title, metadata['title']);
      expect(book.metadata.author, metadata['author']);
      expect(book.metadata.language, metadata['language']);
      expect(book.metadata.identifier, metadata['identifier']);

      expect(book.coverHref, expected['cover']);
      expect(book.coverData()!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      final spine = (expected['spine'] as List).cast<Map<String, dynamic>>();
      expect(book.spine.map((s) => s.idref), spine.map((s) => s['idref']));
      expect(book.spine.map((s) => s.href), spine.map((s) => s['href']));
      expect(book.spine.map((s) => s.linear), spine.map((s) => s['linear'] ?? true));

      expect(describe(book.toc), describeJson(expected['toc'] as List));

      final chapters = (expected['chapters'] as List).cast<Map<String, dynamic>>();
      expect(book.chapters.length, chapters.length);
      for (var i = 0; i < chapters.length; i++) {
        expect(book.chapters[i].number, chapters[i]['number']);
        expect(book.chapters[i].name, chapters[i]['name']);
        expect(book.chapters[i].href, chapters[i]['href']);
        expect(book.chapters[i].volume, chapters[i]['volume']);
      }
      expect(book.fileUrl, NovelIds.localBookUrl(data));
    });
  }

  test('resources are found by href', () {
    final book = EpubBook.parse(fixtureBytes('epub/epub3-nav.epub'));
    final chapter = book.resource('EPUB/text/v1c2.xhtml#tide')!;
    expect(String.fromCharCodes(chapter), contains('<html'));
    expect(book.resource('EPUB/images/map.png'), isNotNull);
    expect(book.resource('EPUB/missing.xhtml'), isNull);
  });

  test('rejects non-EPUBs', () {
    expect(() => EpubBook.parse(utf8Bytes('not a zip')), throwsA(isA<EpubException>()));
    expect(() => EpubBook.parse(Uint8List(0)), throwsA(isA<EpubException>()));
  });

  test('a zip without container.xml (notes.zip) is missing it', () {
    expect(
      () => EpubBook.parse(fixtureBytes('bookfiles/notes.zip')),
      throwsA(isA<EpubException>().having((e) => e.kind, 'kind', EpubFailureKind.missing)),
    );
  });

  test('path folding', () {
    expect(
      EpubBook.resolve('../images/map%20one.png', 'EPUB/text/v1c1.xhtml', keepFragment: false),
      'EPUB/images/map one.png',
    );
    expect(EpubBook.resolve('a.xhtml#x', 'content.opf', keepFragment: true), 'a.xhtml#x');
    expect(EpubBook.resolve('/abs/x.css', 'a/b.xhtml', keepFragment: false), 'abs/x.css');
    expect(EpubBook.resolve('bad%zz.png', 'a/b.xhtml', keepFragment: false), 'a/bad%zz.png');
  });

  test('finds linked and inline styles in order', () {
    const html = '''
<html><head>
<link rel="stylesheet" type="text/css" href="../styles/main.css"/>
<link href='alt.css' rel='alternate stylesheet'>
<link rel="icon" href="x.png">
<STYLE type="text/css">p { text-indent: 1em; }</STYLE>
</head><body></body></html>''';
    expect(EpubBook.styleSources(html), [
      const EpubStyleSource.file('../styles/main.css'),
      const EpubStyleSource.file('alt.css'),
      const EpubStyleSource.inline('p { text-indent: 1em; }'),
    ]);
    expect(EpubBook.styleSources('<p>no head</p>'), isEmpty);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/novel_page_state.dart';

import 'novel_fixtures.dart';

void main() {
  test('every case of page-states.json', () {
    final cases = ((fixtureJson('page/page-states.json') as Map<String, dynamic>)['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThanOrEqualTo(10));
    for (final c in cases) {
      final i = c['input'] as Map<String, dynamic>;
      final want = c['expected'] as Map<String, dynamic>;
      final state = NovelPageState.of(NovelPageInput(
        url: i['url'] as String,
        fileFormat: i['fileFormat'] as String?,
        hasBookFiles: i['hasBookFiles'] as bool,
        chapterCount: i['chapterCount'] as int,
        fileMissing: i['fileMissing'] as bool,
      ));
      final name = c['name'] as String;
      expect(state.entry.name, want['entry'], reason: '$name: entry');
      expect(state.primary.name, want['primary'], reason: '$name: primary');
      expect(state.reader.name, want['reader'], reason: '$name: reader');
      expect(state.chapterList, want['chapterList'], reason: '$name: chapterList');
      expect(state.contents.name, want['contents'], reason: '$name: contents');
      expect(state.updates, want['updates'], reason: '$name: updates');
      expect(state.bookFilesAction, want['bookFilesAction'], reason: '$name: bookFilesAction');
      expect(state.badge, want['badge'], reason: '$name: badge');
    }
  });

  test('stored format from the fields the database keeps', () {
    String? f({String? path, String url = 'sha256:ab', String? sha, String? first}) =>
        NovelPageState.storedFormat(filePath: path, url: url, fileSha256: sha, firstChapterUrl: first);
    expect(f(path: 'books/ab.fb2.zip'), 'fb2.zip');
    expect(f(path: 'books/ab.PDF'), 'pdf');
    expect(f(path: 'books/ab'), 'epub');
    expect(f(first: 'doc.pdf'), 'pdf');
    expect(f(first: 'OEBPS/a.xhtml'), 'epub');
    expect(f(url: 'novel/x'), isNull);
    expect(f(url: 'novel/x#file:https://f/1', first: null), 'epub');
    expect(f(url: 'novel/x', sha: 'ab'), 'epub');
  });
}

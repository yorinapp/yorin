import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/domain/novels/epub.dart';
import 'package:yorin/domain/novels/novel_ids.dart';
import 'package:yorin/domain/novels/novel_page_state.dart';
import 'package:yorin/features/novels/books/book_files.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart';
import 'package:yorin/features/novels/details/novel_downloads.dart';
import 'package:yorin/features/novels/novel_hooks.dart';
import 'package:yorin/features/novels/reader/novel_reader_content.dart';

import '../../domain/novels/novel_fixtures.dart';

const _sha = '5d41402abc4b2a76b9719d911017c592a4b2a76b9719d911017c592cafe0001';

/// A Project Gutenberg book as the native app stores it (`NovelImporter.store`): the catalog's ebook number as the url,
/// `books/<sha>.epub` relative to `novels/`, the hash beside it.
NovelRecord gutenberg({String? path = 'books/$_sha.epub', String? sha = _sha}) => NovelRecord(
      id: 1,
      sourceId: NovelIds.gutenbergSourceId,
      url: '2701',
      title: 'Moby Dick',
      kind: NovelKind.book,
      filePath: path,
      fileSha256: sha,
    );

void main() {
  late Directory root;
  late ProviderContainer container;
  late NovelContentLoader loader;
  late NovelHub hub;

  setUp(() {
    root = Directory.systemTemp.createTempSync('book_sources');
    container = ProviderContainer();
    hub = container.read(novelHubProvider);
    loader = NovelContentLoader(hub: hub, downloads: NovelDownloads(container.read(Provider((ref) => ref)), root));
  });

  tearDown(() {
    container.dispose();
    root.deleteSync(recursive: true);
  });

  test('a Gutenberg row is a book entry whatever its url (native bookSha)', () {
    final novel = gutenberg();
    final url = NovelPageState.entryUrl(url: novel.url, filePath: novel.filePath, fileSha256: novel.fileSha256);
    expect(url, 'sha256:$_sha');
    final state = NovelPageState.of(NovelPageInput(
      url: url,
      fileFormat: const DefaultNovelPlatform().fileFormat(novel),
      hasBookFiles: false,
      chapterCount: 12,
      fileMissing: false,
    ));
    expect(state.isBook, isTrue);
    expect(state.primary, NovelPrimary.openEpub);
    expect(state.updates, isFalse);
  });

  test('a row with only a path still names its hash from the file name', () {
    expect(NovelPageState.entryUrl(url: '2701', filePath: 'books/$_sha.pdf'), 'sha256:$_sha');
    expect(NovelPageState.entryUrl(url: '/novel/1'), '/novel/1');
  });

  test('the book file is found under novels/books by the relative path or by the hash', () {
    final files = NovelFiles(Directory('${root.path}/novels'));
    files.books.createSync(recursive: true);
    expect(files.bookFile(gutenberg()), isNull);
    File('${files.books.path}/$_sha.epub').writeAsBytesSync(fixtureBytes('epub/epub3-nav.epub'));
    expect(files.bookFile(gutenberg())?.path, endsWith('$_sha.epub'));
    expect(files.bookFile(gutenberg(path: null)), isNotNull);
  });

  test('Gutenberg, OPDS-style and imported rows count as books, a plugin novel does not', () {
    expect(hub.isFileBook(gutenberg()), isTrue);
    // Hash and path both lost (a restore): still a book of the app's own source
    expect(hub.isFileBook(gutenberg(path: null, sha: null)), isTrue);
    const web = NovelRecord(id: 2, sourceId: 123456, url: '/novel/1', title: 'Web');
    expect(hub.isFileBook(web), isFalse);
  });

  test('a Gutenberg chapter opens from its book file', () async {
    final book = EpubBook.parse(fixtureBytes('epub/epub3-nav.epub'));
    final first = book.chapters.first;
    final chapter = NovelChapterRecord(id: 9, novelId: 1, url: first.href, name: first.name);
    final loaded = await loader.load(novel: gutenberg(), chapter: chapter, book: book, isFileBook: hub.isFileBook(gutenberg()));
    expect(loaded.html, isNotEmpty);
  });

  test('a Gutenberg chapter without its file says the file is missing, never that the plugin is not installed', () async {
    final novel = gutenberg(path: null, sha: null);
    const chapter = NovelChapterRecord(id: 9, novelId: 1, url: 'ch1.xhtml', name: 'Chapter 1');
    await expectLater(
      loader.load(novel: novel, chapter: chapter, book: null, isFileBook: hub.isFileBook(novel)),
      throwsA(isA<NovelContentException>()),
    );
    // Downloads and the plugin fetch behind them
    await expectLater(NovelDownloads(container.read(Provider((ref) => ref)), root).fetch(novel, chapter), throwsA(isA<NovelContentException>()));
  });
}

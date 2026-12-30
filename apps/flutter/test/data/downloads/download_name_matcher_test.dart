// Downloads whose folder or chapter file has a numeric id in brackets after the name are found (Android
// `DownloadNameMatcherTest` and `DownloadProvider.findFileLoosely`); nothing is renamed.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/downloads/chapter_download_manager.dart';
import 'package:yorin/data/downloads/download_paths.dart';
import 'package:yorin/data/downloads/download_settings.dart';
import 'package:yorin/data/downloads/downloaded_library.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';

void main() {
  group('DownloadNameMatcher', () {
    test('strips the id from series folders', () {
      expect(DownloadNameMatcher.stripIdSuffix('As Your Heart Leads You [1768]'), 'As Your Heart Leads You');
      expect(DownloadNameMatcher.stripIdSuffix("I Am in a Secret Relationship With the Emperor, But I Don't Know It [53]"),
          "I Am in a Secret Relationship With the Emperor, But I Don't Know It");
      expect(DownloadNameMatcher.stripIdSuffix('Loved'), isNull);
      expect(DownloadNameMatcher.stripIdSuffix('Duchess in Ruins'), isNull);
    });

    test('strips the id from arabic chapter files before the extension', () {
      expect(DownloadNameMatcher.stripIdSuffix('الفصل 39 [169933].cbz'), 'الفصل 39.cbz');
      expect(DownloadNameMatcher.stripIdSuffix('الفصل 26 [153177]'), 'الفصل 26');
      expect(DownloadNameMatcher.stripIdSuffix('[1] الفصل'), isNull);
      expect(DownloadNameMatcher.stripIdSuffix('Series_[7]'), 'Series');
    });

    test('ignores brackets that are not a numeric id at the end', () {
      expect(DownloadNameMatcher.stripIdSuffix('Title [abc]'), isNull);
      expect(DownloadNameMatcher.stripIdSuffix('[53]'), isNull);
      expect(DownloadNameMatcher.stripIdSuffix('Title [53] Part 2'), isNull);
    });

    test('an exact name wins over an id name', () {
      final available = ['Chapter 2 [2]', 'Chapter 2 [2] [88]', 'Chapter 2'];
      expect(DownloadNameMatcher.resolve(['Chapter 2 [2]'], available), 'Chapter 2 [2]');
      expect(DownloadNameMatcher.resolve(['Chapter 2'], available), 'Chapter 2');
    });

    test('finds an id name when the exact one is missing', () {
      final available = {'الفصل 39 [169933].cbz', 'الفصل 26 [153177].cbz', 'Loved'};
      expect(DownloadNameMatcher.resolve(['الفصل 39.cbz'], available), 'الفصل 39 [169933].cbz');
      expect(DownloadNameMatcher.resolve(['الفصل 40.cbz'], available), isNull);
      expect(DownloadNameMatcher.resolve(['loved'], available), isNull);
      expect(DownloadNameMatcher.resolve(['the grand duchess'], {'The Grand Duchess [1771]'}), 'The Grand Duchess [1771]');
    });
  });

  group('on disk', () {
    late Directory root;
    final manga = MangaRecord(id: 1, source: 1, url: '/m', title: 'Loved');
    ChapterRecord chapter(int id, String name) => ChapterRecord(id: id, mangaId: 1, url: '/c/$id', name: name, sourceOrder: id);

    setUp(() async => root = await Directory.systemTemp.createTemp('yorin_loose_names'));
    tearDown(() async => root.delete(recursive: true));

    ChapterDownloadManager manager({bool cbz = false}) => ChapterDownloadManager(
          rootFactory: () async => root,
          sources: (_) => null,
          fetch: (url, headers) async => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1]),
          settings: () => DownloadSettings(SettingsStore(MemorySettingsBackend({DownloadKeys.saveAsCbz.name: cbz}))),
        );

    Future<void> page(String dir) async {
      await Directory(dir).create(recursive: true);
      await File(p.join(dir, '001.png')).writeAsBytes([0x89, 0x50, 0x4E, 0x47, 1]);
    }

    test('a manga folder and chapter folders with ids are scanned as downloaded, and nothing is renamed', () async {
      await page(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [169933]'));
      await File(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 2 [5].cbz')).writeAsBytes([1, 2, 3]);
      final m = manager();
      final chapters = [chapter(1, 'Chapter 1'), chapter(2, 'Chapter 2'), chapter(3, 'Chapter 3')];
      await m.scan(chapters, manga, 'Src');
      expect(m.snapshot.downloaded, {1, 2});
      expect(await m.isDownloaded(chapters[2], manga, 'Src'), isFalse);
      // The folders keep their names.
      expect(Directory(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [169933]')).existsSync(), isTrue);
      expect(Directory(p.join(root.path, 'Src', 'Loved')).existsSync(), isFalse);
      expect(await DownloadPaths.hasChapters(await DownloadPaths.resolvedMangaDirectory(root, sourceName: 'Src', manga: manga)), isTrue);
    });

    test('the exact folder wins over one with an id', () async {
      await page(p.join(root.path, 'Src', 'Loved', 'Chapter 1'));
      await page(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [9]'));
      final dir = await DownloadPaths.resolvedMangaDirectory(root, sourceName: 'Src', manga: manga);
      expect(p.basename(dir.path), 'Loved');
    });

    test('pages of a chapter with an id are read, and deleting it removes that entry only', () async {
      await page(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [169933]'));
      await page(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 2 [170000]'));
      final m = manager();
      final pages = await m.localPages(chapter(1, 'Chapter 1'), manga, 'Src', cacheDirectory: root);
      expect(pages, hasLength(1));
      await m.delete([chapter(1, 'Chapter 1')], manga, 'Src');
      expect(Directory(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [169933]')).existsSync(), isFalse);
      expect(Directory(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 2 [170000]')).existsSync(), isTrue);
    });

    test('a new chapter goes into the folder the person already has, with its id', () async {
      await page(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [169933]'));
      final m = manager();
      final target = DownloadPaths.chapterDirectory(
        root,
        sourceName: 'Src',
        manga: manga,
        chapter: chapter(4, 'Chapter 4'),
        within: await DownloadPaths.resolvedMangaDirectory(root, sourceName: 'Src', manga: manga),
      );
      expect(target.path, p.join(root.path, 'Src', 'Loved [53]', 'Chapter 4'));
      expect(m, isNotNull);
    });

    test('the downloaded library matches a folder with an id to its manga and chapters', () async {
      await page(p.join(root.path, 'Src', 'Loved [53]', 'Chapter 1 [169933]'));
      final folders = await DownloadedLibrary.scan(root);
      final matched = DownloadedLibrary.match(
        folders,
        candidates: [(manga: manga, sourceName: 'Src')],
        chapters: {1: [chapter(1, 'Chapter 1')]},
      );
      expect(matched.single.manga?.title, 'Loved');
      expect(matched.single.chapters.single.record?.name, 'Chapter 1');
    });
  });
}

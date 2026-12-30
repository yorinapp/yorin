import 'dart:async';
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
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/manga_source.dart';

class FakeSource implements MangaSource {
  FakeSource(this.id, {this.pageCount = 4});
  @override
  final int id;
  final int pageCount;
  int active = 0;
  int maxActive = 0;

  @override
  String get name => 'Fake $id';
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.demo;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {'Referer': 'https://example.test'};
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async => [
    for (var i = 0; i < pageCount; i++) ReaderPage(index: i, url: '${chapter.url}/$i'),
  ];
  @override
  Future<String> imageUrl(ReaderPage page) async => 'https://example.test${page.url}.png';
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

MangaRecord manga(int id, int source, {String title = 'My Manga'}) => MangaRecord(id: id, source: source, url: '/m/$id', title: title);
ChapterRecord chapter(int id, int mangaId, {int order = 0}) =>
    ChapterRecord(id: id, mangaId: mangaId, url: '/c/$id', name: 'Chapter $id', sourceOrder: order);

final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);

void main() {
  late Directory root;
  late Map<int, FakeSource> sources;
  late List<String> fetched;
  var failFetch = false;

  ChapterDownloadManager build({bool cbz = false, int parallelSources = 3, Completer<void>? gate, String? Function()? readQueue, void Function(String)? writeQueue}) {
    final store = SettingsStore(
      MemorySettingsBackend({DownloadKeys.saveAsCbz.name: cbz, DownloadKeys.parallelSources.name: parallelSources}),
    );
    return ChapterDownloadManager(
      rootFactory: () async => root,
      sources: (id) => sources[id],
      fetch: (url, headers) async {
        fetched.add(url);
        if (gate != null) await gate.future;
        if (failFetch) throw Exception('offline');
        return png;
      },
      settings: () => DownloadSettings(store),
      readQueue: readQueue,
      writeQueue: writeQueue,
      lookup: (mangaId, chapterId) => mangaId == 1 && chapterId != 99 ? (manga(1, 1), chapter(chapterId, 1)) : null,
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('yorin_downloads_test');
    sources = {1: FakeSource(1), 2: FakeSource(2)};
    fetched = [];
    failFetch = false;
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> idle(ChapterDownloadManager manager) async {
    for (
      var i = 0;
      i < 200 && (manager.snapshot.queue.any((c) => c.phase == ChapterDownloadPhase.queued || c.phase == ChapterDownloadPhase.downloading));
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('downloads a chapter into the iOS folder layout and marks it downloaded', () async {
    final manager = build();
    final m = manga(1, 1);
    manager.enqueue([chapter(10, 1)], m, 'Fake 1');
    await idle(manager);
    final dir = Directory(p.join(root.path, 'Fake 1', 'My Manga', 'Chapter 10'));
    expect(await dir.exists(), isTrue);
    expect([for (final f in await dir.list().toList()) p.basename(f.path)]..sort(), ['001.png', '002.png', '003.png', '004.png']);
    expect(Directory('${dir.path}_tmp').existsSync(), isFalse);
    expect(manager.snapshot.downloaded, {10});
    expect(manager.snapshot.queue, isEmpty);
    expect(await manager.isDownloaded(chapter(10, 1), m, 'Fake 1'), isTrue);
  });

  test('queues oldest first and skips duplicates', () async {
    final gate = Completer<void>();
    final manager = build(gate: gate);
    final m = manga(1, 1);
    manager.enqueue([chapter(2, 1, order: 8), chapter(1, 1, order: 9), chapter(3, 1, order: 7)], m, 'Fake 1');
    manager.enqueue([chapter(1, 1, order: 9)], m, 'Fake 1');
    expect([for (final i in manager.snapshot.queue) i.id], [1, 2, 3]);
    manager.clearQueue();
    gate.complete();
  });

  test('one chapter at a time per source, other sources in parallel', () async {
    final gate = Completer<void>();
    final manager = build(gate: gate);
    manager.enqueue([chapter(1, 1), chapter(2, 1)], manga(1, 1), 'Fake 1');
    manager.enqueue([chapter(3, 2)], manga(2, 2, title: 'Other'), 'Fake 2');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final running = {
      for (final i in manager.snapshot.queue)
        if (i.phase == ChapterDownloadPhase.downloading) i.id,
    };
    expect(running, {1, 3});
    gate.complete();
    await idle(manager);
    expect(manager.snapshot.downloaded, {1, 2, 3});
  });

  test('a failing page fails the chapter and leaves no half-finished folder', () async {
    failFetch = true;
    final manager = build();
    manager.enqueue([chapter(1, 1)], manga(1, 1), 'Fake 1');
    await idle(manager);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final item = manager.snapshot.queue.single;
    expect(item.phase, ChapterDownloadPhase.failed);
    expect(item.error, contains('Page'));
    expect(Directory(p.join(root.path, 'Fake 1')).listSync().whereType<Directory>().expand((d) => d.listSync()), isEmpty);
    failFetch = false;
    manager.retry(1);
    await idle(manager);
    expect(manager.snapshot.downloaded, {1});
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('a chapter of a source that has not loaded stays queued and runs once the source is there', () async {
    final manager = build();
    manager.enqueue([chapter(1, 1)], manga(1, 99), 'Gone');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(manager.snapshot.queue.single.phase, ChapterDownloadPhase.queued);
    expect(manager.snapshot.queue.single.error, isNull);
    sources[99] = FakeSource(99);
    manager.sourcesChanged();
    await idle(manager);
    expect(manager.snapshot.downloaded, {1});
    expect(manager.snapshot.queue, isEmpty);
  });

  test('a chapter folder that cannot be created fails only that chapter', () async {
    final manager = build();
    // A file where the source folder should be: creating the chapter folder under it throws.
    await File(p.join(root.path, 'Fake 1')).writeAsString('x');
    manager.enqueue([chapter(1, 1)], manga(1, 1), 'Fake 1');
    manager.enqueue([chapter(2, 2)], manga(2, 2, title: 'Other'), 'Fake 2');
    await idle(manager);
    expect(manager.snapshot.downloaded, {2});
    expect(manager.snapshot.queue.single.phase, ChapterDownloadPhase.failed);
  });

  test('CBZ option writes one archive that reads back as pages', () async {
    final manager = build(cbz: true);
    final m = manga(1, 1);
    final c = chapter(5, 1);
    manager.enqueue([c], m, 'Fake 1');
    await idle(manager);
    final archive = File(p.join(root.path, 'Fake 1', 'My Manga', 'Chapter 5.cbz'));
    expect(await archive.exists(), isTrue);
    expect(Directory(p.join(root.path, 'Fake 1', 'My Manga', 'Chapter 5')).existsSync(), isFalse);
    final cache = await Directory.systemTemp.createTemp('yorin_cbz_cache');
    final pages = await manager.localPages(c, m, 'Fake 1', cacheDirectory: cache);
    expect(pages, hasLength(4));
    expect(File.fromUri(Uri.parse(pages!.first.imageUrl!)).readAsBytesSync(), png);
    await cache.delete(recursive: true);
  });

  test('delete removes the folder and the id', () async {
    final manager = build();
    final m = manga(1, 1);
    final c = chapter(7, 1);
    manager.enqueue([c], m, 'Fake 1');
    await idle(manager);
    await manager.delete([c], m, 'Fake 1');
    expect(manager.snapshot.downloaded, isEmpty);
    expect(await manager.isDownloaded(c, m, 'Fake 1'), isFalse);
  });

  test('scan finds chapters already on disk', () async {
    Directory(p.join(root.path, 'Fake 1', 'My Manga', 'Chapter 1')).createSync(recursive: true);
    File(p.join(root.path, 'Fake 1', 'My Manga', 'Chapter 2.cbz')).createSync();
    final manager = build();
    await manager.scan([chapter(1, 1), chapter(2, 1), chapter(3, 1)], manga(1, 1), 'Fake 1');
    expect(manager.snapshot.downloaded, {1, 2});
  });

  test('pause keeps a queued chapter out of the run until resumed', () async {
    final manager = build();
    manager.pauseAll();
    manager.enqueue([chapter(1, 1)], manga(1, 1), 'Fake 1');
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(manager.snapshot.queue.single.phase, ChapterDownloadPhase.queued);
    expect(fetched, isEmpty);
    manager.resumeAll();
    await idle(manager);
    expect(manager.snapshot.downloaded, {1});
  });

  test('the folder is found again by the library scanner and matched to its chapters', () async {
    final manager = build();
    final m = manga(1, 1);
    final chapters = [chapter(1, 1, order: 2), chapter(2, 1, order: 1)];
    manager.enqueue(chapters, m, 'Fake 1');
    await idle(manager);
    final folders = await DownloadedLibrary.scan(root);
    expect(folders, hasLength(1));
    expect(folders.single.chapters, hasLength(2));
    expect(folders.single.chapters.first.pageCount, 4);
    final matched = DownloadedLibrary.match(folders, candidates: [(manga: m, sourceName: 'Fake 1')], chapters: {1: chapters});
    expect(matched.single.manga?.id, 1);
    // Newest first: sourceOrder 1 is the newer chapter.
    expect([for (final c in matched.single.chapters) c.record?.id], [2, 1]);
    expect(await DownloadPaths.hasChapters(Directory(folders.single.path)), isTrue);
  });

  test('the queue survives a restart: order kept, a paused chapter stays paused, gone records are skipped', () async {
    String? stored;
    final gate = Completer<void>();
    final first = build(gate: gate, readQueue: () => stored, writeQueue: (t) => stored = t);
    first.enqueue([chapter(10, 1, order: 3), chapter(11, 1, order: 2), chapter(12, 1, order: 1), chapter(99, 1, order: 0)], manga(1, 1), 'Fake 1');
    first.pause(11);
    expect(stored, isNotNull);

    final second = build(gate: gate, readQueue: () => stored, writeQueue: (t) => stored = t)..restore();
    final queue = second.snapshot.queue;
    expect([for (final i in queue) i.id], [10, 11, 12]);
    expect(queue[0].phase, ChapterDownloadPhase.downloading);
    expect(queue[1].phase, ChapterDownloadPhase.paused);
    expect(queue[2].phase, ChapterDownloadPhase.queued);
    expect(queue[0].sourceName, 'Fake 1');

    second.cancel(12);
    expect(stored, isNot(contains('"chapterId":12')));
    gate.complete();
    await idle(second);
    await idle(first);
  });
}

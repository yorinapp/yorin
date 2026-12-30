import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_database.dart';
import 'package:yorin/data/account/folder/folder_sync.dart' show FolderSyncDevice;
import 'package:yorin/data/account/folder/manga/manga_folder_sync.dart';
import 'package:yorin/data/account/folder/manga/sync_database.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/account/folder/manga/sync_merge.dart';
import 'package:yorin/data/account/folder/manga/sync_model.dart';
import 'package:yorin/data/account/folder/manga/sync_storage.dart';

List<int> _fixture(String name) => File('../../contracts/fixtures/folder-sync/$name').readAsBytesSync();

void main() {
  group('folder-sync fixtures (Shiori Sync, format 3)', () {
    test('ios-devices-format3.json decodes and re-encodes byte for byte', () {
      final bytes = _fixture('ios-devices-format3.json');
      final file = SyncFile.decode(bytes);
      expect(file.format, 3);
      expect(file.device.installId, 'AAA');
      expect(file.snapshot.manga.single.chapters, hasLength(2));
      expect(file.extras!.settings.keys, containsAll(['readerMode', 'theme']));
      final text = utf8.decode(bytes).trimRight();
      expect(utf8.decode(file.encoded()), text);
    });

    test('ios-devices-format1.json (an old file) is still read', () {
      final file = SyncFile.decode(_fixture('ios-devices-format1.json'));
      expect(file.device.name, 'Old');
      expect(file.snapshot.categories.single.name.value, 'A');
      expect(file.snapshot.categories.single.name.at, 2);
    });

    test('ios-devices-newer.json is skipped and reported, with the device named', () {
      expect(
        () => SyncFile.decode(_fixture('ios-devices-newer.json')),
        throwsA(isA<SyncNewerFormat>().having((e) => e.deviceName, 'deviceName', 'Future')),
      );
    });

    test('merging the file into a fresh device gives the file, and merging again changes nothing', () {
      final file = SyncFile.decode(_fixture('ios-devices-format3.json'));
      final once = SyncMerge.merge([SyncSnapshot(), file.snapshot]);
      expect(swiftJson(once.snapshot), swiftJson(file.snapshot));
      final twice = SyncMerge.merge([once.snapshot, file.snapshot, SyncSnapshot()]);
      expect(swiftJson(twice.snapshot), swiftJson(once.snapshot));
      // The reading position's device travels with the page.
      final chapter = twice.snapshot.manga.single.chapters.first;
      expect(chapter.lastPageDevice!.id, 'AAA');
      expect(chapter.lastPageRead.value, 22);
    });
  });

  group('on the app database', () {
    late YorinDatabase db;
    setUp(() => db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir)));
    tearDown(() => db.raw.close());

    test('the format 3 fixture lands in the library with its chapters, history and the other device on the position', () {
      final file = SyncFile.decode(_fixture('ios-devices-format3.json'));
      final outcome = db.write(const {}, (raw) => applySync(raw, [file.snapshot], device: const SyncPositionDevice('ME', 'Phone')));
      expect(outcome.report.mangaAdded, 1);
      final manga = db.raw.select("SELECT _id, title, favorite, viewer, chapter_flags FROM mangas WHERE url = '/manga/abc'").single;
      expect(manga['favorite'], 1);
      expect(manga['viewer'], 1);
      expect(manga['chapter_flags'], 2);
      expect(db.raw.select('SELECT url, read, bookmark, last_page_read FROM chapters ORDER BY url').map((r) => [r['url'], r['read'], r['bookmark'], r['last_page_read']]).toList(), [
        ['/chapter/5', 0, 1, 22],
        ['/chapter/5.5', 1, 0, 0],
      ]);
      expect(db.raw.select('SELECT history_last_read, history_time_read FROM history').single['history_last_read'], 1764400002000);
      expect(db.raw.select('SELECT name FROM categories').single['name'], 'Reading');
      expect(db.raw.select('SELECT remote_id, status, score FROM manga_sync').single['status'], 1);
      expect(db.raw.select('SELECT title FROM manga_custom_info').single['title'], 'My title');
      // What it publishes back is what the file said, so the other devices see no change.
      final back = outcome.snapshot.manga.single;
      expect(back.library.at, 1764300000000);
      expect(back.chapters.first.lastPageRead.at, 1764400003000);
      expect(back.chapters.first.lastPageDevice!.id, 'AAA');
      expect(back.categories.value, hasLength(1));
      // Applying again changes nothing.
      final again = db.write(const {}, (raw) => applySync(raw, [file.snapshot], device: const SyncPositionDevice('ME', 'Phone')));
      expect(again.report.total, 0);
      expect(swiftJson(again.snapshot), swiftJson(outcome.snapshot));
    });
  });

  group('MangaFolderSyncRunner', () {
    late Directory temp;
    late YorinDatabase db;
    setUp(() {
      temp = Directory.systemTemp.createTempSync('manga_folder_sync');
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    });
    tearDown(() {
      db.raw.close();
      temp.deleteSync(recursive: true);
    });

    test('reads a native device file from Shiori Sync/devices, merges it and writes this device\'s own file', () async {
      final storage = IoSyncStorage(temp);
      await storage.write('devices', 'AAA.json', _fixture('ios-devices-format3.json'));
      await storage.write('devices', 'EEE.json', _fixture('ios-devices-newer.json'));
      await storage.write('devices', '.GGG.json.icloud', const []);
      final runner = MangaFolderSyncRunner(
        cloud: CloudDatabase(db),
        storage: storage,
        device: const FolderSyncDevice(installId: 'ME', name: 'Phone', model: 'Pixel'),
      );
      final result = await runner.run(now: DateTime.fromMillisecondsSinceEpoch(1764600000000));
      expect(result.report.added, 1);
      expect(result.peers.single.id, 'AAA');
      expect(result.peers.single.libraryCount, 1);
      expect(result.pending, ['GGG.json']);
      expect(result.problems.single, contains('Future uses a newer sync format'));
      expect(result.wroteFile, isTrue);
      final own = SyncFile.decode((await storage.read('devices', 'ME.json'))!);
      expect(own.device.installId, 'ME');
      expect(own.snapshot.manga.single.chapters, hasLength(2));
      // Nothing changed: the file is left alone until the heartbeat.
      final again = await runner.run(now: DateTime.fromMillisecondsSinceEpoch(1764600060000));
      expect(again.wroteFile, isFalse);
      expect(again.report.total, 0);
    });
  });

  group('merge rules', () {
    test('the later change wins per field, ties go to the larger value, in any order', () {
      SyncSnapshot snap(int page, int at, {bool read = false, int readAt = 0}) {
        final manga = SyncManga(const SyncMangaKey(1, '/m'))
          ..library = const Stamped(SyncLibraryState(true, 5), 10)
          ..chapters = [
            SyncChapter('/c')
              ..lastPageRead = Stamped(page, at)
              ..read = Stamped(read, readAt),
          ];
        return SyncSnapshot(manga: [manga]);
      }

      final a = snap(3, 100);
      final b = snap(9, 200, read: true, readAt: 50);
      final ab = SyncMerge.merge([a, b]).snapshot.manga.single.chapters.single;
      final ba = SyncMerge.merge([b, a]).snapshot.manga.single.chapters.single;
      expect(ab.lastPageRead.value, 9);
      expect(ab.read.value, isTrue);
      expect(swiftJson(ab), swiftJson(ba));
      final tie = SyncMerge.merge([snap(3, 100), snap(4, 100)]).snapshot.manga.single.chapters.single;
      expect(tie.lastPageRead.value, 4);
    });

    test('a removal from the library with a newer time beats the add', () {
      SyncSnapshot lib(bool fav, int at) => SyncSnapshot(
        manga: [SyncManga(const SyncMangaKey(1, '/m'))..library = Stamped(SyncLibraryState(fav, 1), at)],
      );
      expect(SyncMerge.merge([lib(true, 5), lib(false, 9)]).snapshot.manga.single.library.value.favorite, isFalse);
      expect(SyncMerge.merge([lib(true, 9), lib(false, 9)]).snapshot.manga.single.library.value.favorite, isTrue);
    });

    test('categories made on two devices under one name become one, the smallest id', () {
      SyncCategory cat(String id) => SyncCategory(id: id, name: Stamped('Reading', 1));
      final merged = SyncMerge.merge([
        SyncSnapshot(categories: [cat('b')], manga: [SyncManga(const SyncMangaKey(1, '/m'))..categories = const Stamped(['b'], 2)]),
        SyncSnapshot(categories: [cat('a')]),
      ]);
      expect(merged.categoryAliases, {'b': 'a'});
      expect(merged.snapshot.categories.map((c) => c.id), ['a']);
      expect(merged.snapshot.manga.single.categories.value, ['a']);
    });
  });

  group('swift JSON', () {
    test('sorts keys, drops whole-number fractions and does not escape slashes', () {
      expect(swiftJson({'b': 5.0, 'a': '/x', 'c': 8.5, 'd': [true, null]}), '{"a":"/x","b":5,"c":8.5,"d":[true,null]}');
    });
  });

  test('the Android folder-sync keys: a content tree is told from a path', () {
    expect(syncPlaceholderTarget('.AAA.json.icloud', 'json'), 'AAA.json');
    expect(syncPlaceholderTarget('AAA.json', 'json'), isNull);
  });
}

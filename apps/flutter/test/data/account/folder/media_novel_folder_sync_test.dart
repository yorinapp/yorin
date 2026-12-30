import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_database.dart';
import 'package:yorin/data/account/folder/folder_sync.dart' show FolderSyncDevice;
import 'package:yorin/data/account/folder/folder_sync_all.dart';
import 'package:yorin/data/account/folder/manga/sync_model.dart';
import 'package:yorin/data/account/folder/manga/sync_storage.dart';
import 'package:yorin/data/account/folder/media/media_sync_database.dart';
import 'package:yorin/data/account/folder/media/media_sync_merge.dart';
import 'package:yorin/data/account/folder/media/media_sync_model.dart';
import 'package:yorin/data/account/folder/novels/novel_sync_database.dart';
import 'package:yorin/data/account/folder/novels/novel_sync_merge.dart';
import 'package:yorin/data/account/folder/novels/novel_sync_model.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

List<int> _fixture(String name) => File('../../contracts/fixtures/folder-sync/$name').readAsBytesSync();

/// A novels file as iOS writes it (`docs/media-sync.md`, "Novels"): keys sorted, defaults left out.
const _novelsFile =
    '{"at":1764500000000,"d":{"b":"Yorin","id":"NNN","m":"iPad","n":"iPad","v":"1.60"},"fv":1,"mr":1,'
    '"s":{"c":[{"f":[0,0],"id":"ncat-reading","n":["Reading",1764400000000],"o":[0,0],"x":[false,0]}],'
    '"n":[{"a":"Author","c":[["ncat-reading"],1764400000000],"ch":[{"h":1764400100000,"ht":600000,'
    '"i":{"d":0,"n":"Chapter 48","no":48,"vo":"2"},"ld":{"i":"NNN","n":"iPad"},'
    '"lo":[{"l":"{\\"p\\":4}","p":0.4213},1764400100000],"r":[false,1764400000500],'
    '"u":"/novel/the-quiet-tower/chapter-48/"},{"b":[true,1764400000300],"h":1764400100000,"hc":1764400200000,'
    '"ht":600000,"i":{"d":0,"n":"Chapter 49","no":49},"u":"/novel/the-quiet-tower/chapter-49/"}],'
    '"ids":{"anilist":"100001"},"l":[{"a":1764400000000,"f":true},1764400000000],'
    '"s":3635821895227388696,"t":"The Quiet Tower","th":"https://img.example/tower.jpg","tr":[{"d":[[1764,0],1764],"id":7702,'
    '"l":[{"n":0,"p":false,"r":12345,"t":"The Quiet Tower","u":"https://hardcover.app/books/12345"},1764],"p":[48,1764],'
    '"s":[1,1764],"sc":[8,1764],"x":[false,1764]}],"u":"/novel/the-quiet-tower/"}]}}';

Future<List<int>> _gz(List<int> plain) async => gzip.encode(plain);

void main() {
  group('media file (folder-sync fixture ios-media.json, media format 1)', () {
    test('decodes and re-encodes byte for byte', () {
      final bytes = _fixture('ios-media.json');
      final file = MediaSyncFile.decode(bytes);
      expect(file.format, 1);
      expect(file.device.installId, 'BBB');
      final entry = file.snapshot.media.single;
      expect(entry.key, const SyncMangaKey(123, '/watch/frieren'));
      expect(entry.kind, 1);
      expect(entry.externalIds, {'imdb': 'tt22248376', 'mal': '52991'});
      expect(entry.episodes, hasLength(2));
      expect(entry.episodes.first.positionDevice!.name, 'iPad');
      expect(entry.tracks.single.trackerId, 2);
      expect(utf8.decode(file.encodedPlain()), utf8.decode(bytes).trimRight());
    });

    test('a media file with a newer minReader is skipped and reported', () {
      final json = jsonDecode(utf8.decode(_fixture('ios-media.json'))) as Map<String, Object?>;
      json['mr'] = 2;
      expect(
        () => MediaSyncFile.decode(utf8.encode(jsonEncode(json))),
        throwsA(isA<SyncNewerFormat>().having((e) => e.deviceName, 'deviceName', 'iPad')),
      );
    });

    test('merging into a fresh device gives the file, and merging again changes nothing', () {
      final file = MediaSyncFile.decode(_fixture('ios-media.json'));
      final once = MediaSyncMerge.merge([MediaSyncSnapshot(), file.snapshot]);
      expect(swiftJson(once.snapshot), swiftJson(file.snapshot));
      final twice = MediaSyncMerge.merge([once.snapshot, file.snapshot, MediaSyncSnapshot()]);
      expect(swiftJson(twice.snapshot), swiftJson(once.snapshot));
    });

    test('lands in the database with its episodes, history, category and tracker, and publishes the same back', () {
      final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      addTearDown(db.raw.close);
      final file = MediaSyncFile.decode(_fixture('ios-media.json'));
      const me = SyncPositionDevice('ME', 'Phone');
      final outcome = db.write(const {}, (raw) => applyMediaSync(raw, [file.snapshot], device: me));
      expect(outcome.report.mediaAdded, 1);
      final media = db.raw.select("SELECT _id, kind, title, favorite, year, episode_flags FROM media WHERE url = '/watch/frieren'").single;
      expect(media['kind'], 1);
      expect(media['title'], 'Frieren');
      expect(media['favorite'], 1);
      expect(media['year'], 2023);
      expect(media['episode_flags'], 4);
      expect(
        db.raw.select('SELECT url, seen, position_ms, duration_ms FROM media_episode ORDER BY url').map((r) => [r['url'], r['seen'], r['position_ms'], r['duration_ms']]).toList(),
        [
          ['/watch/frieren/ep-5', 0, 751000, 1440000],
          ['/watch/frieren/ep-6', 1, 0, 0],
        ],
      );
      // Episode 6's history was cleared after the last watch: no history row for it, one for episode 5.
      expect(db.raw.select('SELECT last_seen, watch_duration_ms FROM media_history').single['watch_duration_ms'], 600000);
      expect(db.raw.select('SELECT name FROM media_category').single['name'], 'Airing');
      expect(db.raw.select('SELECT category_id FROM media_categories').length, 1);
      expect(db.raw.select("SELECT value FROM media_external_id WHERE provider = 'mal'").single['value'], '52991');
      final track = db.raw.select('SELECT tracker_id, remote_id, status, score, last_episode_seen FROM media_track').single;
      expect([track['tracker_id'], track['remote_id'], track['status'], track['score'], track['last_episode_seen']], [2, 52991, 1, 9.0, 5.0]);
      // The other device behind the position is remembered, so the detail page can name it.
      expect(db.raw.select('SELECT device_id, device_name FROM media_sync_position_devices').single['device_name'], 'iPad');
      // The change times are the other device's, so nothing is published as a new local change.
      final back = outcome.snapshot.media.single;
      expect(back.library.at, 1764400000000);
      expect(back.episodes.first.position.at, 1764400100000);
      expect(back.episodes.first.positionDevice!.id, 'BBB');
      final again = db.write(const {}, (raw) => applyMediaSync(raw, [file.snapshot], device: me));
      expect(again.report.total, 0);
      expect(swiftJson(again.snapshot), swiftJson(outcome.snapshot));
    });

    test('a removal (favorite false, newer) removes the entry from the library and an unknown one is not created', () {
      final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      addTearDown(db.raw.close);
      final file = MediaSyncFile.decode(_fixture('ios-media.json'));
      db.write(const {}, (raw) => applyMediaSync(raw, [file.snapshot]));
      final removed = MediaSyncSnapshot(
        media: [
          MediaSyncEntry(const SyncMangaKey(123, '/watch/frieren'))
            ..title = 'Frieren'
            ..library = const Stamped(SyncLibraryState(false, 1764400000000), 1764400999999),
          MediaSyncEntry(const SyncMangaKey(9, '/watch/other'))..library = const Stamped(SyncLibraryState(false, 0), 5),
        ],
      );
      db.write(const {}, (raw) => applyMediaSync(raw, [removed]));
      expect(db.raw.select("SELECT favorite FROM media WHERE url = '/watch/frieren'").single['favorite'], 0);
      expect(db.raw.select("SELECT _id FROM media WHERE url = '/watch/other'"), isEmpty);
    });
  });

  group('media merge rules', () {
    MediaSyncSnapshot snap({int position = 0, int at = 0, bool seen = false, int seenAt = 0, int cleared = 0, int lastSeen = 0, String? device}) {
      final episode = MediaSyncEpisode('/e1')
        ..position = Stamped(position, at)
        ..positionDevice = device == null ? null : SyncPositionDevice(device, device)
        ..seen = Stamped(seen, seenAt)
        ..lastSeen = lastSeen
        ..historyCleared = cleared;
      return MediaSyncSnapshot(
        media: [
          MediaSyncEntry(const SyncMangaKey(1, '/m'))
            ..library = const Stamped(SyncLibraryState(true, 5), 10)
            ..episodes = [episode],
        ],
      );
    }

    test('the position is last-writer-wins and travels with its device, in any order', () {
      final a = snap(position: 5000, at: 100, device: 'A');
      final b = snap(position: 1000, at: 200, device: 'B');
      final ab = MediaSyncMerge.merge([a, b]).snapshot.media.single.episodes.single;
      final ba = MediaSyncMerge.merge([b, a]).snapshot.media.single.episodes.single;
      expect(ab.position.value, 1000);
      expect(ab.positionDevice!.id, 'B');
      expect(swiftJson(ab), swiftJson(ba));
    });

    test('on a tie seen beats unseen, and the smaller device id breaks a clash', () {
      final tie = MediaSyncMerge.merge([snap(seenAt: 50), snap(seen: true, seenAt: 50)]).snapshot.media.single.episodes.single;
      expect(tie.seen.value, isTrue);
      final clash = MediaSyncMerge.merge([snap(position: 5, at: 9, device: 'Z'), snap(position: 5, at: 9, device: 'A')]);
      expect(clash.snapshot.media.single.episodes.single.positionDevice!.id, 'A');
    });

    test('history: the latest last_seen wins and a clear tombstone hides older history', () {
      final merged = MediaSyncMerge.merge([snap(lastSeen: 100), snap(lastSeen: 300, cleared: 200)]).snapshot.media.single.episodes.single;
      expect(merged.lastSeen, 300);
      expect(merged.historyCleared, 200);
      expect(merged.hasHistory, isTrue);
      final cleared = MediaSyncMerge.merge([snap(lastSeen: 100), snap(cleared: 200)]).snapshot.media.single.episodes.single;
      expect(cleared.hasHistory, isFalse);
    });

    test('tracker removal is a tombstone and external ids are a union', () {
      MediaSyncSnapshot withTrack(bool deleted, int at, Map<String, String> ids) => MediaSyncSnapshot(
        media: [
          MediaSyncEntry(const SyncMangaKey(1, '/m'))
            ..externalIds = ids
            ..library = const Stamped(SyncLibraryState(true, 5), 10)
            ..tracks = [
              MediaSyncTrack(
                trackerId: 2,
                link: const Stamped(MediaSyncTrackLink(remoteId: 7, title: 'T'), 5),
                deleted: Stamped(deleted, at),
              ),
            ],
        ],
      );
      final merged = MediaSyncMerge.merge([withTrack(false, 5, {'mal': '1'}), withTrack(true, 9, {'imdb': 'tt1'})]).snapshot.media.single;
      expect(merged.tracks.single.deleted.value, isTrue);
      expect(merged.externalIds, {'mal': '1', 'imdb': 'tt1'});
    });

    test('media categories made on two devices under one name become one, the smallest id', () {
      SyncCategory cat(String id) => SyncCategory(id: id, name: Stamped('Airing', 1));
      final merged = MediaSyncMerge.merge([
        MediaSyncSnapshot(
          categories: [cat('b')],
          media: [MediaSyncEntry(const SyncMangaKey(1, '/m'))..categories = const Stamped(['b'], 2)],
        ),
        MediaSyncSnapshot(categories: [cat('a')]),
      ]);
      expect(merged.categoryAliases, {'b': 'a'});
      expect(merged.snapshot.media.single.categories.value, ['a']);
    });
  });

  group('novels file (media format 1 envelope, novels under s.n)', () {
    test('decodes and re-encodes byte for byte', () {
      final file = NovelSyncFile.decode(utf8.encode(_novelsFile));
      final novel = file.snapshot.novels.single;
      expect(novel.key, const SyncMangaKey(3635821895227388696, '/novel/the-quiet-tower/'));
      expect(novel.author, 'Author');
      expect(novel.chapters, hasLength(2));
      final chapter = novel.chapters.firstWhere((c) => c.url.endsWith('48/'));
      expect(chapter.info!.volume, '2');
      expect(chapter.locator.value.progress, 0.4213);
      expect(chapter.locatorDevice!.id, 'NNN');
      expect(novel.tracks.single.trackerId, 7702);
      expect(utf8.decode(file.encodedPlain()), _novelsFile);
    });

    test('merging into a fresh device gives the file, and merging again changes nothing', () {
      final file = NovelSyncFile.decode(utf8.encode(_novelsFile));
      final once = NovelSyncMerge.merge([NovelSyncSnapshot(), file.snapshot]);
      expect(swiftJson(once.snapshot), swiftJson(file.snapshot));
      final twice = NovelSyncMerge.merge([once.snapshot, file.snapshot]);
      expect(swiftJson(twice.snapshot), swiftJson(once.snapshot));
    });

    test('lands in the database with chapters, locator, history, category and Hardcover tracker', () {
      final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      addTearDown(db.raw.close);
      final file = NovelSyncFile.decode(utf8.encode(_novelsFile));
      const me = SyncPositionDevice('ME', 'Phone');
      final outcome = db.write(const {}, (raw) => applyNovelSync(raw, [file.snapshot], device: me));
      expect(outcome.report.novelsAdded, 1);
      final novel = db.raw.select('SELECT title, author, favorite, cover_url FROM novel').single;
      expect([novel['title'], novel['author'], novel['favorite']], ['The Quiet Tower', 'Author', 1]);
      final chapters = db.raw.select('SELECT url, read, bookmark, locator, progress, volume FROM novel_chapter ORDER BY url');
      expect(chapters.map((r) => [r['url'], r['read'], r['bookmark'], r['locator'], r['progress'], r['volume']]).toList(), [
        ['/novel/the-quiet-tower/chapter-48/', 0, 0, '{"p":4}', 0.4213, 2.0],
        ['/novel/the-quiet-tower/chapter-49/', 0, 1, null, 0.0, -1.0],
      ]);
      // Chapter 49's history was cleared after its last read: only chapter 48 has one.
      expect(db.raw.select('SELECT read_duration_ms FROM novel_history').single['read_duration_ms'], 600000);
      expect(db.raw.select('SELECT name FROM novel_category').single['name'], 'Reading');
      expect(db.raw.select("SELECT value FROM novel_external_id WHERE provider = 'anilist'").single['value'], '100001');
      expect(db.raw.select('SELECT tracker_id, remote_id, last_chapter_read FROM novel_track').single['tracker_id'], 7702);
      expect(db.raw.select('SELECT device_id FROM novel_sync_position_devices').single['device_id'], 'NNN');
      final again = db.write(const {}, (raw) => applyNovelSync(raw, [file.snapshot], device: me));
      expect(again.report.total, 0);
      expect(swiftJson(again.snapshot), swiftJson(outcome.snapshot));
    });

    test('the locator wins by time with its device, and read beats unread on a tie', () {
      NovelSyncSnapshot snap(String locator, double progress, int at, {bool read = false, String? device}) => NovelSyncSnapshot(
        novels: [
          NovelSyncEntry(const SyncMangaKey(1, '/n'))
            ..library = const Stamped(SyncLibraryState(true, 5), 10)
            ..chapters = [
              NovelSyncChapter('/c')
                ..locator = Stamped(NovelSyncLocator(locator, progress), at)
                ..locatorDevice = device == null ? null : SyncPositionDevice(device, device)
                ..read = Stamped(read, 7),
            ],
        ],
      );
      final a = snap('a', 0.9, 100, device: 'A');
      final b = snap('b', 0.1, 200, device: 'B', read: true);
      final merged = NovelSyncMerge.merge([a, b]).snapshot.novels.single.chapters.single;
      expect(merged.locator.value.locator, 'b');
      expect(merged.locatorDevice!.id, 'B');
      expect(merged.read.value, isTrue);
      expect(swiftJson(merged), swiftJson(NovelSyncMerge.merge([b, a]).snapshot.novels.single.chapters.single));
    });
  });

  group('YorinFolderSyncRunner (devices, media and novels in one run)', () {
    late Directory temp;
    late YorinDatabase db;
    setUp(() {
      temp = Directory.systemTemp.createTempSync('media_novel_folder_sync');
      db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    });
    tearDown(() {
      db.raw.close();
      temp.deleteSync(recursive: true);
    });

    test('reads native media and novels files, merges both and writes this device\'s own gzipped files', () async {
      final storage = IoSyncStorage(temp);
      await storage.write('media', 'BBB.json.gz', await _gz(_fixture('ios-media.json')));
      await storage.write('novels', 'NNN.json.gz', await _gz(utf8.encode(_novelsFile)));
      await storage.write('media', '.CCC.json.gz.icloud', const []);
      await storage.write('novels', 'bad.json.gz', await _gz(utf8.encode('{"d":{"id":"X","n":"Future"},"mr":9}')));
      final runner = YorinFolderSyncRunner(
        cloud: CloudDatabase(db),
        storage: storage,
        device: const FolderSyncDevice(installId: 'ME', name: 'Phone', model: 'Pixel'),
      );
      final result = await runner.run(now: DateTime.fromMillisecondsSinceEpoch(1764600000000));
      expect(result.report.added, 2);
      expect(result.pending, ['media/CCC.json.gz']);
      expect(result.problems.single, contains('novels/bad.json.gz'));
      expect(result.problems.single, contains('Future uses a newer sync format'));
      expect(result.wroteFile, isTrue);
      expect(db.raw.select('SELECT _id FROM media').length, 1);
      expect(db.raw.select('SELECT _id FROM novel').length, 1);
      // This device's files are gzipped and say what the others said (the device is this one).
      final ownMedia = (await storage.read('media', 'ME.json.gz'))!;
      expect(ownMedia[0], 0x1f);
      final media = MediaSyncFile.decode(gzip.decode(ownMedia));
      expect(media.device.installId, 'ME');
      expect(media.snapshot.media.single.episodes, hasLength(2));
      final novels = NovelSyncFile.decode(gzip.decode((await storage.read('novels', 'ME.json.gz'))!));
      expect(novels.snapshot.novels.single.chapters, hasLength(2));
      // Nothing changed: the files are left alone until the heartbeat.
      final again = await runner.run(now: DateTime.fromMillisecondsSinceEpoch(1764600060000));
      expect(again.report.total, 0);
      expect(again.wroteFile, isFalse);
    });

    test('a device with no media and no novels writes neither file', () async {
      final storage = IoSyncStorage(temp);
      final runner = YorinFolderSyncRunner(
        cloud: CloudDatabase(db),
        storage: storage,
        device: const FolderSyncDevice(installId: 'ME', name: 'Phone'),
      );
      final result = await runner.run();
      expect(result.wroteFile, isFalse);
      expect(await storage.exists('media', 'ME.json.gz'), isFalse);
      expect(await storage.exists('novels', 'ME.json.gz'), isFalse);
    });
  });
}

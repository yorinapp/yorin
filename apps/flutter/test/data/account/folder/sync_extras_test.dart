import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:yorin/data/account/cloud_database.dart';
import 'package:yorin/data/account/folder/folder_sync.dart' show FolderSyncDevice;
import 'package:yorin/data/account/folder/manga/manga_folder_sync.dart';
import 'package:yorin/data/account/folder/manga/sync_extras.dart';
import 'package:yorin/data/account/folder/manga/sync_model.dart';
import 'package:yorin/data/account/folder/manga/sync_storage.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/setting_value.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';

List<int> _fixture(String name) => File('../../contracts/fixtures/folder-sync/$name').readAsBytesSync();

class _Covers implements SyncCoverPort {
  final files = <int, Uint8List>{};
  final entries = <int, CoverSyncEntry>{};
  final versions = <int, int>{};

  @override
  Future<Set<int>> withCover() async => files.keys.toSet();
  @override
  Future<Map<int, CoverSyncEntry>> log() async => {...entries};
  @override
  Future<int> version(int mangaId) async => versions[mangaId] ?? 0;
  @override
  Future<Uint8List?> syncCopy(int mangaId) async => files[mangaId];
  @override
  Future<void> logChange(CoverSyncEntry entry, int mangaId) async => entries[mangaId] = entry;
  @override
  Future<void> applySynced(Uint8List? data, {required String? name, required int changedAt, required int mangaId}) async {
    if (data != null) {
      if (img.decodeImage(data) == null) throw const FormatException('not an image');
      files[mangaId] = data;
    } else {
      files.remove(mangaId);
    }
    entries[mangaId] = CoverSyncEntry(changedAt, name);
  }
}

class _Lookup implements SyncMangaLookup {
  _Lookup(this.keys);
  final Map<int, SyncMangaKey> keys;
  @override
  SyncMangaKey? keyOf(int mangaId) => keys[mangaId];
  @override
  int? idOf(SyncMangaKey key) => [for (final e in keys.entries) if (e.value.stored == key.stored) e.key].firstOrNull;
}

Uint8List _jpeg(int seed) => Uint8List.fromList(img.encodeJpg(img.Image(width: 8 + seed, height: 8), quality: 80));

void main() {
  late SettingsStore store;
  late _Covers covers;
  late int clock;
  late AppSyncExtras extras;
  late Directory temp;
  late IoSyncStorage storage;

  setUp(() {
    store = SettingsStore(MemorySettingsBackend());
    covers = _Covers();
    clock = 5000;
    extras = AppSyncExtras(
      settings: store,
      covers: covers,
      manga: _Lookup({1: const SyncMangaKey(7, '/a')}),
      clock: () => DateTime.fromMillisecondsSinceEpoch(clock),
    );
    temp = Directory.systemTemp.createTempSync('sync_extras');
    storage = IoSyncStorage(temp);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  SyncExtras remote(Map<String, Stamped<SyncSettingValue>> settings, [Map<String, Stamped<String?>>? covers]) =>
      SyncExtras(settings: settings, covers: covers);

  group('settings', () {
    test('first run: values this device already had carry the oldest stamp, so another device\'s older real change wins',
        () async {
      // The Android import just wrote these as real settings, with no time of their own.
      await store.set(SettingKeys.libraryLayout, 1);
      await store.set(SettingKeys.unreadBadge, 0);
      final local = await extras.localExtras(storage);
      expect(local.settings[SettingKeys.libraryLayout.name]!.at, 0);
      expect(local.settings[SettingKeys.unreadBadge.name]!.at, 0);

      // Another device chose 3 long ago (but really, at time 1000); it has nothing for the badge.
      final theirs = remote({SettingKeys.libraryLayout.name: const Stamped({'i': 3}, 1000)});
      final outcome = await extras.apply(SyncExtras.merge([local, theirs]), storage);
      expect(store.get(SettingKeys.libraryLayout), 3);
      expect(store.get(SettingKeys.unreadBadge), 0);
      expect(outcome.changed, 1);
      // What this device now publishes agrees with the winner and still marks its own badge as oldest.
      expect(outcome.extras.settings[SettingKeys.libraryLayout.name]!.at, 1000);
      expect(outcome.extras.settings[SettingKeys.unreadBadge.name]!.at, 0);
    });

    test('a change made after the first note wins over an older value on another device', () async {
      await store.set(SettingKeys.libraryLayout, 1);
      await extras.localExtras(storage);
      clock = 9000;
      await store.set(SettingKeys.libraryLayout, 0);
      final local = await extras.localExtras(storage);
      expect(local.settings[SettingKeys.libraryLayout.name]!.at, 9000);
      final theirs = remote({SettingKeys.libraryLayout.name: const Stamped({'i': 3}, 8000)});
      await extras.apply(SyncExtras.merge([local, theirs]), storage);
      expect(store.get(SettingKeys.libraryLayout), 0);
    });

    test('another device\'s newer value is written, and read back it changes nothing more', () async {
      await store.set(SettingKeys.amoledDark, false);
      final local = await extras.localExtras(storage);
      final theirs = remote({SettingKeys.amoledDark.name: const Stamped({'b': true}, 4000)});
      final first = await extras.apply(SyncExtras.merge([local, theirs]), storage);
      expect(store.get(SettingKeys.amoledDark), isTrue);
      expect(first.changed, 1);
      final again = await extras.apply(SyncExtras.merge([first.extras, theirs]), storage);
      expect(again.changed, 0);
    });

    test('keys this build does not sync, or with another type, are ignored', () async {
      final local = await extras.localExtras(storage);
      final theirs = remote({
        'readerMode': const Stamped({'i': 2}, 100),
        SettingKeys.libraryLayout.name: const Stamped({'s': 'wide'}, 100),
        SettingKeys.useBiometrics.name: const Stamped({'b': true}, 100),
      });
      final outcome = await extras.apply(SyncExtras.merge([local, theirs]), storage);
      expect(outcome.changed, 0);
      expect(store.get(SettingKeys.libraryLayout), SettingKeys.libraryLayout.defaultValue);
      expect(store.get(SettingKeys.useBiometrics), isFalse);
      expect(outcome.extras.settings.containsKey('readerMode'), isFalse);
    });

    test('the days the reading goal was met are joined, not replaced', () async {
      await store.set(const StringsKey('habits_met_days', SettingKind.strings, []), ['2026-12-01', '2026-12-03']);
      final local = await extras.localExtras(storage);
      final theirs = remote({'habits_met_days': const Stamped({'a': ['2026-12-02']}, 700)});
      await extras.apply(SyncExtras.merge([local, theirs]), storage);
      expect(store.get(const StringsKey('habits_met_days', SettingKind.strings, [])), ['2026-12-01', '2026-12-02', '2026-12-03']);
    });

    test('every tag round-trips between a setting and its sync JSON', () {
      for (final json in <SyncSettingValue>[
        {'b': true},
        {'i': -3},
        {'d': 1.5},
        {'s': 'dark'},
        {'a': ['x', 'y']},
      ]) {
        expect(settingToSync(settingFromSync(json)!), json);
      }
      expect(settingFromSync({'z': 1}), isNull);
    });
  });

  group('covers', () {
    test('a custom cover is written to covers/<sha-256 prefix>.jpg and published with its time', () async {
      covers.files[1] = _jpeg(1);
      covers.versions[1] = 4242;
      final local = await extras.localExtras(storage);
      final entry = local.covers['7\n/a']!;
      expect(entry.at, 4242);
      expect(entry.value, AppSyncExtras.coverName(covers.files[1]!));
      expect(entry.value, hasLength(32));
      expect(await storage.exists('covers', '${entry.value}.jpg'), isTrue);
      expect(covers.entries[1]!.name, entry.value);
    });

    test('a reset cover is published as null with the time of the reset', () async {
      covers.entries[1] = const CoverSyncEntry(6000, null);
      final local = await extras.localExtras(storage);
      expect(local.covers['7\n/a']!.value, isNull);
      expect(local.covers['7\n/a']!.at, 6000);
    });

    test('another device\'s newer cover is read from the folder and applied; a missing file waits', () async {
      final jpeg = _jpeg(3);
      final name = AppSyncExtras.coverName(jpeg);
      final theirs = remote({}, {'7\n/a': Stamped<String?>(name, 9000)});
      final waiting = await extras.apply(SyncExtras.merge([await extras.localExtras(storage), theirs]), storage);
      expect(waiting.changed, 0);
      expect(covers.files, isEmpty);

      await storage.write('covers', '$name.jpg', jpeg);
      final done = await extras.apply(SyncExtras.merge([await extras.localExtras(storage), theirs]), storage);
      expect(done.changed, 1);
      expect(covers.files[1], jpeg);
      expect(covers.entries[1]!.changedAt, 9000);
      expect(done.extras.covers['7\n/a']!.value, name);
    });

    test('a file in covers/ that is not an image leaves this device\'s cover alone', () async {
      final mine = _jpeg(1);
      covers.files[1] = mine;
      covers.versions[1] = 1;
      await storage.write('covers', 'bad.jpg', utf8.encode('nope'));
      final theirs = remote({}, {'7\n/a': const Stamped<String?>('bad', 9000)});
      final outcome = await extras.apply(SyncExtras.merge([await extras.localExtras(storage), theirs]), storage);
      expect(outcome.changed, 0);
      expect(covers.files[1], mine);
    });

    test('another device resetting a cover removes it here, once; a manga that is not here is skipped', () async {
      covers.files[1] = _jpeg(1);
      covers.versions[1] = 100;
      final theirs = remote({}, {'7\n/a': const Stamped<String?>(null, 8000), '9\n/missing': const Stamped<String?>('abc', 8000)});
      final outcome = await extras.apply(SyncExtras.merge([await extras.localExtras(storage), theirs]), storage);
      expect(outcome.changed, 1);
      expect(covers.files, isEmpty);
      expect(outcome.extras.covers['7\n/a']!.value, isNull);
    });

    test('an older cover from another device does not replace a newer one here', () async {
      final mine = _jpeg(1);
      covers.files[1] = mine;
      covers.versions[1] = 7000;
      final theirs = remote({}, {'7\n/a': const Stamped<String?>('0123456789abcdef0123456789abcdef', 6000)});
      final outcome = await extras.apply(SyncExtras.merge([await extras.localExtras(storage), theirs]), storage);
      expect(outcome.changed, 0);
      expect(covers.files[1], mine);
    });
  });

  group('the fixture ios-devices-format3.json and the runner', () {
    late YorinDatabase db;
    setUp(() => db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir)));
    tearDown(() => db.raw.close());

    test('its settings and cover are read; the cover applies once its file is in covers/, and the file this device writes carries them',
        () async {
      await storage.write('devices', 'AAA.json', _fixture('ios-devices-format3.json'));
      final jpeg = _jpeg(2);
      // The fixture names a cover by a fixed name; put a real image under it.
      await storage.write('covers', '0123456789abcdef0123456789abcdef.jpg', jpeg);
      final cloud = CloudDatabase(db);
      final lookup = DatabaseMangaLookup(db);
      await store.set(SettingKeys.libraryLayout, 1);
      final runner = MangaFolderSyncRunner(
        cloud: cloud,
        storage: storage,
        device: const FolderSyncDevice(installId: 'ME', name: 'Phone'),
        extras: AppSyncExtras(settings: store, covers: covers, manga: lookup, clock: () => DateTime.fromMillisecondsSinceEpoch(clock)),
      );
      await runner.run(now: DateTime.fromMillisecondsSinceEpoch(1764600000000));
      final mangaId = lookup.idOf(const SyncMangaKey(2499283573021220255, '/manga/abc'))!;
      expect(covers.files[mangaId], jpeg);
      expect(covers.entries[mangaId]!.changedAt, 1764400009000);

      final own = SyncFile.decode((await storage.read('devices', 'ME.json'))!);
      // The unknown fixture keys are not carried on; this device's own setting is, stamped 0 on its first sync.
      expect(own.extras!.settings.containsKey('readerMode'), isFalse);
      expect(own.extras!.settings[SettingKeys.libraryLayout.name]!.at, 0);
      expect(own.extras!.covers['2499283573021220255\n/manga/abc']!.at, 1764400009000);
    });
  });
}


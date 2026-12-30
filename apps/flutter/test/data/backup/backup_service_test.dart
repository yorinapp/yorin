// BackupService: settings through the settings store, manga repos, the Binge queue and CloudStream repositories
// around the database export and restore.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/backup_merge.dart';
import 'package:yorin/data/backup/backup_service.dart';
import 'package:yorin/data/backup/backup_settings.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';

class _Queue implements BingeQueueStore {
  _Queue(this.queue);
  List<BackupQueueEntry> queue;

  @override
  List<BackupQueueEntry> backupQueue() => queue;

  @override
  Future<void> saveQueue(List<BackupQueueEntry> queue) async =>
      this.queue = queue;
}

class _CloudStream implements CloudStreamRepoStore {
  List<CloudStreamRepoState> repos = [];

  @override
  List<CloudStreamRepoState> current() => repos;

  @override
  Future<void> save(List<CloudStreamRepoState> repos) async =>
      this.repos = repos;
}

void main() {
  late YorinDatabase db;
  late SettingsStore store;

  setUp(() {
    db = YorinDatabase.openInMemory(
      loadMigrationsFromDirectory(migrationAssetDir),
    );
    store = SettingsStore(MemorySettingsBackend());
  });
  tearDown(() => db.close());

  test('backup file names follow J2K', () {
    expect(
      backupFileName(DateTime(2026, 11, 10, 22, 30)),
      'tachiyomi_2026-11-10_22-30.tachibk',
    );
  });

  test('settings: synced keys go out, extension_repos travels as manga repos instead', () async {
    await store.set(SettingKeys.nightMode, 2);
    await store.set(SettingKeys.incognitoMode, true); // not synced
    await store.set(SettingKeys.extensionRepositories, [
      'https://example.org/index.json',
    ]);
    final settings = backupSettingsFrom(
      store,
      extra: [BackupSetting(key: 'novels.fontSize', value: IntSetting(18))],
    );
    expect(settings.map((s) => s.key), ['night_mode', 'novels.fontSize']);
    expect(settings.first.value, IntSetting(2));
  });

  test('restoring settings applies known keys of the right kind', () async {
    final applied = await restoreSettingsInto(store, [
      BackupSetting(key: 'night_mode', value: IntSetting(1)),
      BackupSetting(key: 'desktop.zoom', value: StringSetting('1')),
      BackupSetting(key: 'uniform_grid', value: StringSetting('no')),
      BackupSetting(
        key: 'extension_repos',
        value: StringListSetting(['https://x']),
      ),
      BackupSetting(
        key: 'pinned_catalogues',
        value: StringListSetting(['1', '2']),
      ),
    ]);
    expect(applied, {'night_mode', 'pinned_catalogues'});
    expect(store.get(SettingKeys.nightMode), 1);
    expect(store.get(SettingKeys.pinnedSources), ['1', '2']);
    expect(store.get(SettingKeys.extensionRepositories), isEmpty);
  });

  test('an export restores on another device with repos, queue and settings merged', () async {
    await store.set(SettingKeys.nightMode, 2);
    await store.set(SettingKeys.extensionRepositories, [
      'https://example.org/a/index.json',
    ]);
    db.raw.execute(
      'INSERT INTO mangas (source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags, '
      "date_added) VALUES (1, '/m', 'M', 0, 1, 1, 0, 0, 0, 5)",
    );
    final source = BackupService(
      db: db,
      codec: const BackupCodec(appId: ShioriExtras.iosAppId),
      settings: store,
      queue: _Queue([BackupQueueEntry(source: 1, url: '/m', dailyCount: 3)]),
      mangaRepos: SettingsMangaRepoLists(store),
    );
    final file = source.export(sourceNames: {1: 'Source'});
    final decoded = const BackupCodec(appId: ShioriExtras.iosAppId)
        .decode(file);
    expect(decoded.extras!.appId, ShioriExtras.iosAppId);
    expect(decoded.extensionRepos, isEmpty);
    expect(decoded.cloudStreamRepos, isEmpty);
    expect(decoded.queue.single.dailyCount, 3);

    final targetDb = YorinDatabase.openInMemory(
      loadMigrationsFromDirectory(migrationAssetDir),
    );
    addTearDown(targetDb.close);
    final targetStore = SettingsStore(MemorySettingsBackend());
    await targetStore.set(SettingKeys.extensionRepositories, [
      'HTTPS://EXAMPLE.org/a/index.json/',
      'https://mine',
    ]);
    final queue = _Queue([BackupQueueEntry(source: 9, url: '/mine')]);
    final cloudStream = _CloudStream();
    final target = BackupService(
      db: targetDb,
      codec: const BackupCodec(appId: ShioriExtras.androidAppId),
      settings: targetStore,
      queue: queue,
      mangaRepos: SettingsMangaRepoLists(targetStore),
      cloudStream: cloudStream,
    );
    final outcome = await target.restoreFile(file);
    expect(outcome.result.mangaRestored, 1);
    expect(outcome.settingsApplied, contains('night_mode'));
    expect(targetStore.get(SettingKeys.nightMode), 2);
    // The same address written another way is one repo.
    expect(outcome.mangaReposAdded, 0);
    expect(targetStore.get(SettingKeys.extensionRepositories), [
      'HTTPS://EXAMPLE.org/a/index.json/',
      'https://mine',
    ]);
    expect(outcome.queueAdded, 1);
    expect(queue.queue.map((e) => e.url), ['/mine', '/m']);
    expect(cloudStream.repos, isEmpty);
  });

  test('step 3 and step 4 repos travel in mangaRepos between an Android and an iPhone device', () async {
    // Android: a Shosetsu and an IReader repository of the JVM host, the same IReader index with the novel repos, a
    // Paperback repository with the media repos, and a Kotatsu file kept from an earlier backup.
    const ireader = 'https://example.org/ireader/index.min.json';
    const shosetsu = 'https://example.org/shosetsu/index.json';
    const kotatsu = 'https://example.org/kotatsu/example-parsers.jar';
    const paperback = 'https://example.org/paperback';
    await store.set(SettingKeys.hostedSourceRepositories, ['shosetsu|$shosetsu', 'ireader|$ireader']);
    await keepMangaRepos(store, [BackupMangaSourceRepo(url: kotatsu, kind: 'kotatsu')]);
    db.raw.execute("INSERT INTO novel_source_repo (url, name, kind, added_at, position) VALUES ('$ireader', 'IR', 'ireader', 1, 0)");
    db.raw.execute("INSERT INTO media_source_repo (url, name, kind) VALUES ('$paperback', 'PB', 'paperback')");
    final android = BackupService(
      db: db,
      codec: const BackupCodec(appId: ShioriExtras.androidAppId),
      settings: store,
      mangaRepos: SettingsMangaRepoLists(store, hosted: SettingsHostedLists(store)),
    );
    final file = android.export(sourceNames: const {});
    final extras = const BackupCodec(appId: ShioriExtras.androidAppId).decode(file).extras!;
    expect([for (final r in extras.mangaRepos) '${r.kind} ${r.url}'], [
      'shosetsu $shosetsu',
      'ireader $ireader',
      'kotatsu $kotatsu',
      'paperback $paperback',
    ]);
    expect(extras.novelRepos, isEmpty);
    expect(extras.mediaSourceRepos, isEmpty);
    expect([for (final s in extras.settings) s.key], isNot(contains(SettingKeys.hostedSourceRepositories.name)));

    // An iPhone: no JVM host. IReader and Paperback go to their tables, Kotatsu and Shosetsu are kept.
    final phoneDb = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(phoneDb.close);
    final phoneStore = SettingsStore(MemorySettingsBackend());
    final phone = BackupService(
      db: phoneDb,
      codec: const BackupCodec(appId: ShioriExtras.iosAppId),
      settings: phoneStore,
      mangaRepos: SettingsMangaRepoLists(phoneStore),
    );
    await phone.restoreFile(file);
    expect(phoneDb.raw.select("SELECT kind FROM novel_source_repo WHERE url = '$ireader'").single['kind'], 'ireader');
    expect(phoneDb.raw.select("SELECT kind FROM media_source_repo WHERE url = '$paperback'").single['kind'], 'paperback');
    expect([for (final r in keptMangaRepos(phoneStore)) r.kind], ['shosetsu', 'kotatsu']);
    expect(phoneStore.get(SettingKeys.hostedSourceRepositories), isEmpty);

    // Backed up on the iPhone and restored on a fresh Android device: nothing was lost.
    final again = phone.export(sourceNames: const {});
    final backDb = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(backDb.close);
    final backStore = SettingsStore(MemorySettingsBackend());
    await BackupService(
      db: backDb,
      codec: const BackupCodec(appId: ShioriExtras.androidAppId),
      settings: backStore,
      mangaRepos: SettingsMangaRepoLists(backStore, hosted: SettingsHostedLists(backStore)),
    ).restoreFile(again);
    expect(backStore.get(SettingKeys.hostedSourceRepositories), ['shosetsu|$shosetsu', 'ireader|$ireader']);
    expect([for (final r in keptMangaRepos(backStore)) r.kind], ['kotatsu']);
    expect(backDb.raw.select("SELECT kind FROM novel_source_repo WHERE url = '$ireader'").single['kind'], 'ireader');
  });

  test(
    'CloudStream repositories from an Android backup merge into the saved list',
    () async {
      final cloudStream = _CloudStream();
      final service = BackupService(
        db: db,
        codec: const BackupCodec(appId: ShioriExtras.androidAppId),
        cloudStream: cloudStream,
      );
      final outcome = await service.restore(
        Backup(
          cloudStreamRepos: [
            BackupCloudStreamRepo(
              url: 'https://example.org/repo.json',
              name: 'Repo',
              extensions: [BackupCloudStreamExtension(internalName: 'A')],
            ),
          ],
        ),
      );
      expect(outcome.cloudStreamReposAdded, 1);
      expect(cloudStream.repos.single.installed, ['A']);
    },
  );
}

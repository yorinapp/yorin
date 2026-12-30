// The in-place update over a real native iOS install (contracts/fixtures/migration/ios): the database opens as it
// is, the importer carries the UserDefaults and Keychain items over, and the downloads screen finds the chapters.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/account/folder/manga/sync_extras.dart' show SyncSettingsLedger;
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/downloads/download_paths.dart';
import 'package:yorin/data/downloads/downloaded_library.dart';
import 'package:yorin/data/importer/ios_importer.dart';

const _fixture = '../../contracts/fixtures/migration/ios';

Object? _channelValue(Object? value) => switch (value) {
  {r'$data_base64': final String b64} => {r'$data': Uint8List.fromList(base64.decode(b64))},
  final Map<String, Object?> map when !map.containsKey(r'$date') => {
    for (final e in map.entries) e.key: _channelValue(e.value),
  },
  final List<Object?> list => [for (final v in list) _channelValue(v)],
  _ => value,
};

class _FixtureSource implements IosLegacySource {
  _FixtureSource(this.standard, this.keychain);
  final Map<String, Object?> standard;
  final List<LegacyKeychainItem> keychain;

  @override
  Future<Map<String, Object?>> defaults({String? suite}) async => suite == null ? standard : const {};

  @override
  Future<List<LegacyKeychainItem>> keychainItems({String? service}) async => service == null ? keychain : const [];

  @override
  Future<String?> resolveBookmark(Uint8List bookmark) async => null;

  @override
  Future<List<Map<String, Object?>>> cookies() async => const [];
}

class _Prefs implements ImportPreferences {
  final values = <String, Object>{};
  @override
  bool has(String key) => values.containsKey(key);
  @override
  Future<void> write(String key, Object value) async => values[key] = value;
}

class _Secrets implements ImportSecrets {
  final values = <String, String>{};
  @override
  Future<bool> has(String key) async => values.containsKey(key);
  @override
  Future<void> write(String key, String value, {bool thisDeviceOnly = false}) async => values[key] = value;
}

void _copyTree(Directory from, Directory to) {
  for (final e in from.listSync(recursive: true)) {
    final target = p.join(to.path, p.relative(e.path, from: from.path));
    if (e is Directory) {
      Directory(target).createSync(recursive: true);
    } else if (e is File) {
      Directory(p.dirname(target)).createSync(recursive: true);
      e.copySync(target);
    }
  }
}

void main() {
  final expected = jsonDecode(File('$_fixture/expected.json').readAsStringSync()) as Map<String, Object?>;
  late Directory support;

  setUp(() {
    support = Directory.systemTemp.createTempSync('ios-migration');
    File('$_fixture/tachiyomi.sqlite').copySync(p.join(support.path, YorinDatabase.fileName));
    _copyTree(Directory('$_fixture/Downloads'), Directory(p.join(support.path, 'Downloads')));
  });
  tearDown(() => support.deleteSync(recursive: true));

  test('the native database opens in place with no migration and every row', () {
    final db = YorinDatabase.open(p.join(support.path, YorinDatabase.fileName), loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    // The fixture is an install from before `v113-library-pins`: opening adds only that migration (the new
    // `pinned_at` columns), and the rows it holds stay.
    expect(db.applied(), hasLength((expected['migrations']! as int) + 1));
    expect(db.applied().last, 'v113-library-pins');
    expect(db.migrate(), isEmpty);
    final tables = expected['tables']! as Map<String, Object?>;
    for (final MapEntry(:key, :value) in tables.entries) {
      expect(db.raw.select('SELECT COUNT(*) AS n FROM "$key"').first['n'], value, reason: key);
    }
    final library = expected['library']! as Map<String, Object?>;
    expect(MangaRepository(db).library(), hasLength(library['favorites']));
    expect(
      [for (final r in db.raw.select('SELECT name FROM categories ORDER BY sort')) r['name']],
      library['categories'],
    );
    expect(db.raw.select('SELECT COUNT(*) AS n FROM chapters WHERE read = 1').first['n'], library['chaptersRead']);
  });

  test('the importer carries every UserDefaults value and the Keychain PIN', () async {
    final defaults = (jsonDecode(File('$_fixture/defaults.json').readAsStringSync()) as Map<String, Object?>).map(
      (k, v) => MapEntry(k, _channelValue(v)),
    );
    expect(defaults, hasLength(expected['defaults']));
    final keychain = [
      for (final item in jsonDecode(File('$_fixture/keychain.json').readAsStringSync()) as List<Object?>)
        if (item case {'account': final String a, 'value': final String v}) LegacyKeychainItem(a, v),
    ];
    final prefs = _Prefs();
    final secrets = _Secrets();
    final outcome = await IosLegacyImporter(
      source: _FixtureSource(defaults, keychain),
      prefs: prefs,
      secrets: secrets,
      supportDir: support.path,
    ).run();
    expect(outcome, isNotNull);
    expect(outcome!.warnings, isEmpty);

    // Carried into files rather than preferences.
    const intoFiles = {'source_health_last_check'};
    final missing = [
      for (final key in defaults.keys)
        if (!prefs.has('yorin.$key') && !prefs.has(key) && !intoFiles.contains(key)) key,
    ];
    expect(missing, expected['notImported']);
    // The settings' own change times, so another device's older values do not win after the update.
    final ledger = SyncSettingsLedger.read(prefs.values['yorin.sync_settings_ledger']! as String);
    expect(ledger.entries, isNotEmpty);
    final health = jsonDecode(File('${support.path}/source-health.json').readAsStringSync()) as Map<String, Object?>;
    expect(health['lastCheck'], 1797681512500);
    final settings = expected['settings']! as Map<String, Object?>;
    for (final MapEntry(:key, :value) in settings.entries) {
      expect(prefs.values[key], value, reason: key);
    }
    // A Swift Date arrives as milliseconds since 1970.
    expect(prefs.values['yorin.app_update_last_check'], 1797681509174);
    expect(secrets.values, expected['secrets']);
  });

  test('the downloads screen finds the native chapter downloads', () async {
    final found = await DownloadedLibrary.scan(DownloadPaths.rootIn(support));
    final want = expected['downloads']! as List<Object?>;
    expect([
      for (final m in found)
        {'source': m.sourceFolder, 'manga': m.mangaFolder, 'chapters': [for (final c in m.chapters) c.folderName]},
    ], want);
    expect(found.single.chapters.first.pageCount, 3);
  });

  test('a build 96 database (pins, Anime and Movies & TV, a novel) opens in place with every row', () {
    // The native database of the 29 Dec end-to-end run: `v113-library-pins` is already applied, so nothing is added.
    final path = p.join(support.path, 'build96.sqlite');
    File('$_fixture/build96/tachiyomi.sqlite').copySync(path);
    final db = YorinDatabase.open(path, loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    expect(db.applied(), hasLength(17));
    expect(db.applied().last, 'v113-library-pins');
    int count(String sql) => db.raw.select(sql).first.values.first! as int;
    expect(count('SELECT COUNT(*) FROM mangas WHERE favorite = 1'), 47);
    expect(count('SELECT COUNT(*) FROM chapters'), 75);
    expect(count('SELECT COUNT(*) FROM manga_sync'), 1);
    expect(count('SELECT COUNT(*) FROM media'), 13);
    expect(count('SELECT COUNT(*) FROM media_episode'), 99);
    expect(count('SELECT COUNT(*) FROM media_category'), 13);
    expect(count('SELECT COUNT(*) FROM media_category WHERE section IS NOT NULL'), 2);
    expect(count('SELECT COUNT(*) FROM novel'), 3);
    expect(count('SELECT COUNT(*) FROM novel_chapter'), 120);
    expect(count('SELECT COUNT(*) FROM mangas WHERE pinned_at > 0'), 2);
    expect(count('SELECT COUNT(*) FROM media WHERE pinned_at > 0'), 1);
    expect(count('SELECT COUNT(*) FROM novel WHERE pinned_at > 0'), 1);
  });
}

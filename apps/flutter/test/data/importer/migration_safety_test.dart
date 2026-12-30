// The first launch after the in-place update: a backup of the native files first, the native files never changed or
// removed, an old-versus-new check with numbers, and a re-run that is safe (docs/flutter-rewrite.md section 8).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/import_models.dart';
import 'package:yorin/data/importer/ios_importer.dart';
import 'package:yorin/data/importer/legacy_settings_extra.dart';
import 'package:yorin/data/importer/migration_issue.dart';
import 'package:yorin/data/importer/migration_safety.dart';
import 'package:yorin/data/importer/shared_prefs_xml.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';

import 'legacy_fixtures.dart';

const _iosFixture = '../../contracts/fixtures/migration/ios';

/// Deletes the imported history from the swapped-in database, as a lossy import would have.
class _LoseHistory implements LegacyImportExtension {
  @override
  String get name => 'lose history';

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final db = sqlite3.open(paths.target);
    db.execute('PRAGMA foreign_keys = OFF');
    db.execute('DELETE FROM history');
    db.close();
    return const [];
  }
}

/// Removes one library manga, as a lossy import would have.
class _LoseTitle implements LegacyImportExtension {
  static String lost = '';

  @override
  String get name => 'lose title';

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final db = sqlite3.open(paths.target);
    db.execute('PRAGMA foreign_keys = OFF');
    final row = db.select('SELECT _id, title FROM mangas WHERE favorite = 1 LIMIT 1').first;
    lost = '${row['title']}';
    db.execute('UPDATE mangas SET favorite = 0 WHERE _id = ?', [row['_id']]);
    db.close();
    return const [];
  }
}

class _IosSource implements IosLegacySource {
  _IosSource(this.standard);
  final Map<String, Object?> standard;
  @override
  Future<Map<String, Object?>> defaults({String? suite}) async => suite == null ? standard : const {};
  @override
  Future<List<LegacyKeychainItem>> keychainItems({String? service}) async => const [];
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
  @override
  Future<bool> has(String key) async => false;
  @override
  Future<void> write(String key, String value, {bool thisDeviceOnly = false}) async {}
}

void main() {
  final migrations = loadMigrationsFromDirectory(migrationAssetDir);

  group('the report', () {
    test('compares by key: more is fine, less is a mismatch, informational never blocks', () {
      final report = MigrationReport.compare(
        {'library series': 5, 'history entries': 3, 'sources': 9},
        {'library series': 6, 'history entries': 2},
        backupPath: '/tmp/x',
        informational: {'sources'},
      );
      expect(report.ok, isFalse);
      expect([for (final c in report.mismatches) c.name], ['history entries']);
      expect(report.describe(onlyMismatches: true), '! history entries: 3 -> 2');
    });

    test('is saved next to the backup and read back', () {
      final dir = Directory.systemTemp.createTempSync('report');
      addTearDown(() => dir.deleteSync(recursive: true));
      final report = MigrationReport.compare({'a': 2}, {'a': 1}, backupPath: dir.path, notes: ['n']);
      final logged = <String>[];
      report.record(log: logged.add);
      expect(logged.single, contains('MISMATCH'));
      final read = MigrationReport.read(dir.path)!;
      expect(read.ok, isFalse);
      expect(read.counts.single.imported, 1);
    });
  });

  group('the backup', () {
    late Directory support;
    setUp(() => support = Directory.systemTemp.createTempSync('backup'));
    tearDown(() => support.deleteSync(recursive: true));

    test('copies files and folders, is complete only with its manifest, and is never overwritten', () {
      File(p.join(support.path, 'a.db')).writeAsStringSync('db');
      File(p.join(support.path, 'a.db-wal')).writeAsStringSync('wal');
      Directory(p.join(support.path, 'prefs')).createSync();
      File(p.join(support.path, 'prefs', 'x.xml')).writeAsStringSync('<map/>');
      final first = PreFlutterBackup.create(
        supportDir: support.path,
        files: {'databases/a.db': p.join(support.path, 'a.db'), 'shared_prefs': p.join(support.path, 'prefs')},
        extra: {'note.txt': 'hi'},
      );
      expect(File(p.join(first.path, 'databases', 'a.db')).readAsStringSync(), 'db');
      expect(File(p.join(first.path, 'databases', 'a.db-wal')).existsSync(), isTrue);
      expect(File(p.join(first.path, 'shared_prefs', 'x.xml')).readAsStringSync(), '<map/>');
      expect(File(p.join(first.path, PreFlutterBackup.manifestName)).existsSync(), isTrue);

      // A second call returns the same one, even if the sources changed since.
      File(p.join(support.path, 'a.db')).writeAsStringSync('changed');
      final second = PreFlutterBackup.create(supportDir: support.path, files: {'databases/a.db': p.join(support.path, 'a.db')});
      expect(second.path, first.path);
      expect(File(p.join(first.path, 'databases', 'a.db')).readAsStringSync(), 'db');

      // An interrupted one (no manifest, a .partial folder) is not a backup.
      Directory(p.join(support.path, 'pre-flutter-migration', 'x.partial')).createSync();
      expect(PreFlutterBackup.find(support.path)!.path, first.path);
    });
  });

  group('Android', () {
    late LegacyInstall install;
    late SettingsStore settings;

    setUp(() {
      install = LegacyInstall.create();
      settings = SettingsStore(MemorySettingsBackend());
      buildFullInstall(install);
    });
    tearDown(() => install.dispose());

    AndroidDataImporter importer({List<LegacyImportExtension> extensions = const [], int? now}) => AndroidDataImporter(
      paths: AndroidImportPaths.fromSupportDirectory(install.filesDir),
      migrations: migrations,
      settings: settings,
      extensions: extensions,
      useIsolate: false,
      log: (_) {},
      clock: now == null ? null : () => now,
    );

    Map<String, String> fingerprints() => {
      for (final n in AndroidImportPaths.legacyDatabases) n: install.fingerprint(install.db(n)),
      for (final f in Directory(install.sharedPrefsDir).listSync().whereType<File>()) p.basename(f.path): install.fingerprint(f.path),
    };

    test('(a)(b)(c) backs up first, leaves the native files alone and verifies the counts', () async {
      final before = fingerprints();
      final outcome = await importer().run();
      expect(outcome.status, ImportStatus.imported, reason: '${outcome.error} ${outcome.report?.describe(onlyMismatches: true)}');
      expect(outcome.report!.ok, isTrue, reason: outcome.report!.describe());
      expect(outcome.report!.counts.firstWhere((c) => c.name == 'library series').source, greaterThan(0));
      expect(outcome.report!.counts.firstWhere((c) => c.name == 'history entries').source, greaterThan(0));

      // The backup: every old database and preference file, identical.
      final backup = settings.get(AndroidImportKeys.backupPath);
      expect(backup, contains('pre-flutter-migration'));
      for (final n in AndroidImportPaths.legacyDatabases) {
        final copy = File(p.join(backup, 'databases', n));
        if (File(install.db(n)).existsSync()) expect(install.fingerprint(copy.path), before[n], reason: n);
      }
      expect(File(p.join(backup, 'shared_prefs', 'app.yorin_preferences.xml')).existsSync(), isTrue);
      expect(File(p.join(backup, PreFlutterBackup.reportName)).existsSync(), isTrue);

      expect(fingerprints(), before, reason: 'the native files are untouched');
    }, skip: !hasAndroidSchema);

    test('(c) a loss never blocks: the app goes on and the user gets the exact list', () async {
      final outcome = await importer(extensions: [_LoseHistory()]).run();
      expect(outcome.status, ImportStatus.importedWithErrors);
      expect([for (final c in outcome.report!.mismatches) c.name], contains('history entries'));
      expect(outcome.issues.join('\n'), matches(RegExp(r'History: 2 of 4')));
      expect(settings.get(AndroidImportKeys.completedAs), 'unverified');
      expect(loadMigrationIssues(settings).join('\n'), outcome.issues.join('\n'), reason: 'kept after the page is closed');
      expect((await importer().run()).status, ImportStatus.alreadyDone);
    }, skip: !hasAndroidSchema);

    test('(c) library titles that are missing are named', () async {
      final outcome = await importer(extensions: [_LoseTitle()]).run();
      expect(outcome.status, ImportStatus.importedWithErrors);
      expect(outcome.failedTitles, [_LoseTitle.lost]);
      expect(outcome.issues.first.area, MigrationArea.titles);
      expect(outcome.issues.first.items, [_LoseTitle.lost]);
    }, skip: !hasAndroidSchema);

    test('(d) a second run, with the marker cleared, adds nothing twice and keeps the first backup', () async {
      final first = await importer().run();
      expect(first.status, ImportStatus.imported);
      final backup = settings.get(AndroidImportKeys.backupPath);
      Map<String, int> counts() {
        final db = sqlite3.open(AndroidImportPaths.fromSupportDirectory(install.filesDir).target, mode: OpenMode.readOnly);
        try {
          return countFlutterSchema(db);
        } finally {
          db.close();
        }
      }

      final once = counts();
      await settings.set(AndroidImportKeys.completedAt, 0);
      final second = await importer().run();
      expect(second.status, ImportStatus.imported, reason: second.report?.describe(onlyMismatches: true));
      expect(counts(), once);
      expect(settings.get(AndroidImportKeys.backupPath), backup);
    }, skip: !hasAndroidSchema);

    test('nothing is removed after many launches', () async {
      await importer().run();
      final importerAgain = importer();
      for (var i = 0; i < 5; i++) {
        await importerAgain.noteLaunch();
      }
      expect(File(install.db('tachiyomi.db')).existsSync(), isTrue);
    }, skip: !hasAndroidSchema);
  });

  group('the other Android preferences', () {
    test('player, media and novel keys map to the Flutter settings; everything non-secret is kept raw', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final prefs = SharedPrefsFile(
        parseSharedPrefsXml('''<map>
<int name="pref_player_double_tap_seconds" value="15" />
<boolean name="pref_player_autoplay" value="false" />
<set name="pref_player_subtitle_languages"><string>en</string><string>ja</string></set>
<string name="pref_media_mode">MOVIES_TV</string>
<set name="pref_media_hidden_modes"><string>ANIME</string></set>
<int name="pref_media_download_quality" value="1080" />
<string name="pref_novels_library_sort">LAST_READ</string>
<string name="pref_novels_reader_profiles">[{"name":"x"}]</string>
<boolean name="pref_novels_reader_continuous" value="true" />
<boolean name="migration_deep_search" value="true" />
<boolean name="browse_hide_in_library_items" value="true" />
<string name="sync_api_token">secret</string>
<set name="__APP_STATE_trusted_extensions"><string>pkg.a:12:abcdef</string><string>broken</string></set>
</map>'''),
      );
      final applied = await applyAndroidExtraSettings(store, prefs);
      expect(applied, containsAll(['player_double_tap_step', 'media_mode', 'novel_library_sort']));
      final raw = jsonDecode(store.get(LegacyExtraKeys.rawPrefs)) as Map<String, Object?>;
      expect(raw['migration_deep_search'], true);
      expect(raw['browse_hide_in_library_items'], true);
      expect(raw.containsKey('sync_api_token'), isFalse, reason: 'secret-like keys are not copied');
      expect(raw['pref_player_subtitle_languages'], ['en', 'ja']);
      expect(store.get(LegacyExtraKeys.pendingTrusted), ['pkg.a:12:abcdef']);
      // Idempotent: a second run changes nothing.
      expect(await applyAndroidExtraSettings(store, prefs), isNot(contains('media_mode')));
    });
  });

  group('iOS', () {
    late Directory support;
    late Map<String, Object?> defaults;

    setUp(() {
      support = Directory.systemTemp.createTempSync('ios-safety');
      File('$_iosFixture/tachiyomi.sqlite').copySync(p.join(support.path, YorinDatabase.fileName));
      Directory(p.join(support.path, 'Extensions', 'src')).createSync(recursive: true);
      File(p.join(support.path, 'Extensions', 'src', 'a.js')).writeAsStringSync('x');
      Directory(p.join(support.path, 'covers', 'custom')).createSync(recursive: true);
      File(p.join(support.path, 'covers', 'custom', '7')).writeAsBytesSync([1, 2, 3]);
      defaults = {'some_setting': true, 'other': 3};
    });
    tearDown(() => support.deleteSync(recursive: true));

    IosLegacyImporter importer(_Prefs prefs) => IosLegacyImporter(
      source: _IosSource(defaults),
      prefs: prefs,
      secrets: _Secrets(),
      supportDir: support.path,
      log: (_) {},
    );

    String sum(String path) => base64.encode(File(path).readAsBytesSync());

    test('(a)(b) backs up the database and defaults first and copies folders instead of moving them', () async {
      final dbPath = p.join(support.path, YorinDatabase.fileName);
      final before = sum(dbPath);
      await importer(_Prefs()).run();
      final backup = PreFlutterBackup.find(support.path)!;
      expect(sum(p.join(backup.path, YorinDatabase.fileName)), before);
      expect(jsonDecode(File(p.join(backup.path, 'defaults.json')).readAsStringSync()), containsPair('other', 3));
      expect(File(p.join(backup.path, 'before.json')).existsSync(), isTrue);
      expect(sum(dbPath), before, reason: 'the importer does not touch the native database');
      // Both the native folder and the Flutter one exist.
      expect(File(p.join(support.path, 'Extensions', 'src', 'a.js')).existsSync(), isTrue);
      expect(File(p.join(support.path, 'js-extensions', 'src', 'a.js')).existsSync(), isTrue);
      expect(File(p.join(support.path, 'covers', 'custom', '7')).existsSync(), isTrue);
      expect(File(p.join(support.path, 'custom_covers', '7.jpg')).existsSync(), isTrue);
    });

    test('(c) verifies the opened library against the numbers from before, and flags a loss', () async {
      final prefs = _Prefs();
      final imp = importer(prefs);
      await imp.run();
      final db = YorinDatabase.open(p.join(support.path, YorinDatabase.fileName), migrations);
      addTearDown(db.close);
      final ok = await imp.verify(db.raw);
      expect(ok!.ok, isTrue, reason: ok.describe(onlyMismatches: true));
      expect(ok.counts.firstWhere((c) => c.name == 'library series').source, greaterThan(0));
      expect(ok.counts.firstWhere((c) => c.name == 'installed extensions').imported, 1);

      db.raw.execute('PRAGMA foreign_keys = OFF');
      db.raw.execute('DELETE FROM history');
      final lost = await imp.verify(db.raw);
      expect(lost!.ok, isFalse);
      expect([for (final c in lost.mismatches) c.name], contains('history entries'));

      await imp.acceptReview();
      expect(imp.reviewAccepted, isTrue);
    });

    test('(d) a second run keeps the first backup and does not copy twice', () async {
      await importer(_Prefs()).run();
      final first = PreFlutterBackup.find(support.path)!.path;
      File(p.join(support.path, 'Extensions', 'src', 'b.js')).writeAsStringSync('y');
      await importer(_Prefs()).run(); // a fresh prefs: the marker is gone, as after an interrupted run
      expect(PreFlutterBackup.find(support.path)!.path, first);
      expect(Directory(p.join(support.path, PreFlutterBackup.folderName)).listSync(), hasLength(1));
      expect(File(p.join(support.path, 'js-extensions', 'src', 'a.js')).existsSync(), isTrue);
      expect(File(p.join(support.path, 'js-extensions', 'src', 'b.js')).existsSync(), isFalse,
          reason: 'an existing folder is topped up entry by entry, so only new top-level entries are copied');
    });
  });
}

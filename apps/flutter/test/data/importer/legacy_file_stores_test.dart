import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/legacy_file_stores.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/media_show/detail/anime_season_row.dart';

void main() {
  late Directory root;
  late AndroidImportPaths paths;
  late String external;
  late SettingsStore settings;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_file_stores');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin', 'files'), packageName: 'app.yorin');
    external = p.join(root.path, 'sdcard', 'app.yorin', 'files');
    for (final d in [paths.supportDir, paths.databasesDir, paths.sharedPrefsDir, external]) {
      Directory(d).createSync(recursive: true);
    }
    settings = SettingsStore(MemorySettingsBackend());
  });
  tearDown(() => root.deleteSync(recursive: true));

  LegacyFileStoresImport import() => LegacyFileStoresImport(settings: settings, externalFilesDir: external);

  void legacyManga(List<(int, int, String, String)> rows) {
    final db = sqlite3.open(paths.legacyDb(AndroidImportPaths.mangaDb));
    db.execute('CREATE TABLE manga(id INTEGER PRIMARY KEY, source_id INTEGER, remote_url TEXT, remote_title TEXT)');
    for (final (id, source, url, title) in rows) {
      db.execute('INSERT INTO manga VALUES (?, ?, ?, ?)', [id, source, url, title]);
    }
    db.close();
  }

  void currentManga(List<(int, int, String)> rows) {
    final db = sqlite3.open(paths.target);
    db.execute('CREATE TABLE mangas(_id INTEGER PRIMARY KEY, source INTEGER, url TEXT)');
    for (final (id, source, url) in rows) {
      db.execute('INSERT INTO mangas VALUES (?, ?, ?)', [id, source, url]);
    }
    db.close();
  }

  group('custom covers', () {
    test('the file name is the MD5 of the id, as DiskUtil.hashKeyForDisk makes it', () {
      expect(LegacyFileStoresImport.coverFileName(1), 'c4ca4238a0b923820dcc509a6f75849b');
      expect(LegacyFileStoresImport.coverFileName(42), 'a1d0c6e83f027327d8461063f4ac58a6');
    });

    test('each cover lands under the title\'s new id; the old file stays; a cover set here is kept', () async {
      legacyManga([(1, 100, '/a', 'First'), (2, 100, '/b', 'Second'), (3, 100, '/c', 'Third'), (4, 100, '/gone', 'Removed')]);
      currentManga([(11, 100, '/a'), (12, 100, '/b'), (13, 100, '/c')]);
      final folder = Directory(p.join(external, 'covers', 'custom'))..createSync(recursive: true);
      for (final id in [1, 2, 3, 4, 99]) {
        File(p.join(folder.path, LegacyFileStoresImport.coverFileName(id))).writeAsStringSync('image $id');
      }
      Directory(p.join(paths.supportDir, 'custom_covers')).createSync();
      File(p.join(paths.supportDir, 'custom_covers', '12.jpg')).writeAsStringSync('chosen here');

      final issues = await import().apply(paths);

      String cover(int id) => File(p.join(paths.supportDir, 'custom_covers', '$id.jpg')).readAsStringSync();
      expect(cover(11), 'image 1');
      expect(cover(12), 'chosen here');
      expect(cover(13), 'image 3');
      expect(Directory(p.join(paths.supportDir, 'custom_covers')).listSync().whereType<File>(), hasLength(3), reason: 'removed title and unknown id add none');
      expect(folder.listSync(), hasLength(5), reason: 'the old files stay');
      expect(issues, isEmpty);
    });

    test('a second run changes nothing', () async {
      legacyManga([(1, 100, '/a', 'First')]);
      currentManga([(11, 100, '/a')]);
      final folder = Directory(p.join(external, 'covers', 'custom'))..createSync(recursive: true);
      File(p.join(folder.path, LegacyFileStoresImport.coverFileName(1))).writeAsStringSync('v1');
      await import().apply(paths);
      File(p.join(folder.path, LegacyFileStoresImport.coverFileName(1))).writeAsStringSync('v2');
      await import().apply(paths);
      expect(File(p.join(paths.supportDir, 'custom_covers', '11.jpg')).readAsStringSync(), 'v1');
    });

    test('covers in the internal folder count when the card was missing', () async {
      legacyManga([(1, 100, '/a', 'First')]);
      currentManga([(11, 100, '/a')]);
      final folder = Directory(p.join(paths.supportDir, 'covers', 'custom'))..createSync(recursive: true);
      File(p.join(folder.path, LegacyFileStoresImport.coverFileName(1))).writeAsStringSync('inner');
      await import().apply(paths);
      expect(File(p.join(paths.supportDir, 'custom_covers', '11.jpg')).readAsStringSync(), 'inner');
    });

    test('no covers, or no databases, is no issue', () async {
      expect(await import().apply(paths), isEmpty);
      Directory(p.join(external, 'covers', 'custom')).createSync(recursive: true);
      File(p.join(external, 'covers', 'custom', 'x')).writeAsStringSync('x');
      expect(await import().apply(paths), isEmpty);
    });
  });

  group('reader font', () {
    List<int> ttf() => [0, 1, 0, 0, 1, 2, 3];

    test('the font file becomes the json the reader loads, under the family the settings name', () async {
      final folder = Directory(p.join(paths.supportDir, 'novel-custom-font'))..createSync();
      File(p.join(folder.path, 'font.ttf')).writeAsBytesSync(ttf());
      File(p.join(paths.sharedPrefsDir, 'app.yorin_preferences.xml')).writeAsStringSync(
        '<map><string name="pref_novels_reader_settings_v2">${jsonEncode({'customFontName': 'Lora Mono'}).replaceAll('"', '&quot;')}</string></map>',
      );
      await import().apply(paths);
      final json = jsonDecode(File(p.join(paths.supportDir, 'novel-reader-font.json')).readAsStringSync()) as Map;
      expect(json['family'], 'Lora Mono');
      expect(json['dataUrl'], 'data:font/ttf;base64,${base64Encode(ttf())}');
    });

    test('without a name in the settings the family is "Custom font"; a font chosen here stays', () async {
      final folder = Directory(p.join(paths.supportDir, 'novel-custom-font'))..createSync();
      File(p.join(folder.path, 'font.woff2')).writeAsBytesSync(ttf());
      await import().apply(paths);
      final target = File(p.join(paths.supportDir, 'novel-reader-font.json'));
      expect(jsonDecode(target.readAsStringSync())['family'], 'Custom font');
      target.writeAsStringSync('{"family":"Mine","dataUrl":"data:font/otf;base64,AA=="}');
      await import().apply(paths);
      expect(jsonDecode(target.readAsStringSync())['family'], 'Mine');
    });
  });

  group('plugins', () {
    const repo = 'https://plugins.example.test/manifest.json';
    const script = 'module.exports = { getStreams() {} };';
    String hashOf(String text) => sha256.convert(utf8.encode(text)).toString();

    void native({bool tamper = false, bool missing = false}) {
      final folder = Directory(p.join(paths.supportDir, 'nuvio-plugins', 'scripts'))..createSync(recursive: true);
      if (!missing) {
        File(p.join(folder.path, '${LegacyFileStoresImport.nativePluginScriptName(repo, 'one')}.js')).writeAsStringSync(tamper ? 'changed' : script);
      }
      File(p.join(paths.supportDir, 'nuvio-plugins', 'state.json')).writeAsStringSync(jsonEncode({
        'repos': [
          {'url': repo, 'manifestJson': '{"name":"Repo"}', 'position': 0, 'addedAt': 1700000000000, 'updatedAt': 1700000100000},
        ],
        'providers': [
          {'repoUrl': repo, 'id': 'one', 'enabled': false, 'sha256': hashOf(script), 'version': '1.2', 'fetchedAt': 5},
          {'repoUrl': repo, 'id': 'two', 'enabled': true, 'sha256': null, 'error': 'HTTP 404'},
        ],
      }));
    }

    Map<String, Object?> state() =>
        ((jsonDecode(File(p.join(paths.supportDir, 'Plugins', 'plugins.json')).readAsStringSync()) as List).single as Map).cast();

    test('the repository, switches and script move, the script under Flutter\'s name', () async {
      native();
      expect(await import().apply(paths), isEmpty);
      final repoState = state();
      expect(repoState['url'], repo);
      expect(repoState['manifestJSON'], '{"name":"Repo"}');
      expect(repoState['addedAt'], '2023-11-14T22:13:20.000Z');
      final providers = (repoState['providers'] as List).cast<Map>();
      expect(providers[0], {'id': 'one', 'enabled': false, 'sha256': hashOf(script), 'version': '1.2'});
      expect(providers[1], {'id': 'two', 'enabled': true, 'error': 'HTTP 404'});
      final copied = File(p.join(paths.supportDir, 'Plugins', 'scripts', '${LegacyFileStoresImport.flutterPluginScriptName(repo, 'one')}.js'));
      expect(copied.readAsStringSync(), script);
      expect(p.basenameWithoutExtension(copied.path), hashOf('plugin:$repo#one'));
    });

    test('a script that no longer matches its hash is not trusted: the plugin asks for an update', () async {
      native(tamper: true);
      await import().apply(paths);
      expect((state()['providers'] as List).first, {'id': 'one', 'enabled': false, 'version': '1.2'});
      expect(Directory(p.join(paths.supportDir, 'Plugins', 'scripts')).existsSync() && Directory(p.join(paths.supportDir, 'Plugins', 'scripts')).listSync().isNotEmpty, isFalse);
    });

    test('a missing script leaves the plugin to be updated, and a repository already here is kept', () async {
      native(missing: true);
      Directory(p.join(paths.supportDir, 'Plugins')).createSync(recursive: true);
      File(p.join(paths.supportDir, 'Plugins', 'plugins.json')).writeAsStringSync(jsonEncode([
        {'url': repo, 'manifestJSON': 'mine', 'addedAt': '2024-01-01T00:00:00.000Z', 'updatedAt': '2024-01-01T00:00:00.000Z', 'providers': []},
      ]));
      await import().apply(paths);
      expect(state()['manifestJSON'], 'mine');
    });

    test('an unreadable state file is an issue naming the part, never a throw', () async {
      Directory(p.join(paths.supportDir, 'nuvio-plugins')).createSync();
      File(p.join(paths.supportDir, 'nuvio-plugins', 'state.json')).writeAsStringSync('{not json');
      final issues = await import().apply(paths);
      expect(issues, hasLength(1));
      expect(issues.single.area.name, 'sources');
    });
  });

  group('season map', () {
    test('remembered entries move without the day-long misses, and what is here wins', () async {
      File(p.join(paths.supportDir, 'anime-season-sources.json')).writeAsStringSync(jsonEncode({
        'hits': {
          '5|10': {'url': '/old', 'title': 'Old', 'cover': 'https://img.example.test/a.jpg'},
          '5|11': {'url': '/older', 'title': 'Older'},
        },
        'misses': {'5|12': 1700000000000},
      }));
      await settings.set(
        AnimeSeasonSourceMap.storageKey,
        AnimeSeasonSourceMap.encodeHits({'5|11': const AnimeSeasonHit(url: '/new', title: 'New')}),
      );
      await import().apply(paths);
      final hits = AnimeSeasonSourceMap.decodeHits(settings.get(AnimeSeasonSourceMap.storageKey));
      expect(hits.keys.toSet(), {'5|10', '5|11'});
      expect(hits['5|10']!.cover, 'https://img.example.test/a.jpg');
      expect(hits['5|11']!.url, '/new');
    });

    test('a damaged file leaves the setting alone', () async {
      File(p.join(paths.supportDir, 'anime-season-sources.json')).writeAsStringSync('nope');
      expect(await import().apply(paths), isEmpty);
      expect(settings.get(AnimeSeasonSourceMap.storageKey), '');
    });
  });
}

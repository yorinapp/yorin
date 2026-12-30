import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/legacy_sources.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/domain/novels/novel_ids.dart';
import 'package:yorin/features/servers/server_store.dart';
import 'package:yorin/sources/novel/novel_repo.dart';
import 'package:yorin/sources/novel/novel_storage.dart';
import 'package:yorin/sources/runtime/json_file_store.dart';

const _script = 'module.exports = { id: "example" };';

/// `plugin.json` as Kotlin's `NovelPluginStore.install` writes it (`novelJson`, defaults and nulls not encoded):
/// camelCase `pluginId` and `iconUrl`, which the iOS file spells `pluginID` and `iconURL`.
String _nativePluginJson(String pluginId, {String script = _script, bool icon = true}) =>
    '{"pluginId":"$pluginId","name":"Example","site":"https://example.test","lang":"English","version":"1.2.3",'
    '"repository":"https://raw.githubusercontent.com/LNReader/lnreader-plugins/plugins/v3.0.0/.dist/plugins.min.json",'
    '${icon ? '"iconUrl":"https://example.test/icon.png",' : ''}'
    '"sha256":"${sha256.convert(utf8.encode(script))}","installedAt":1700000000000}';

void _installNative(String supportDir, String pluginId, {String script = _script, String? storage}) {
  final id = NovelIds.lnreaderSourceId(pluginId);
  Directory(p.join(supportDir, 'novel-plugins', '$id')).createSync(recursive: true);
  File(p.join(supportDir, 'novel-plugins', '$id', 'plugin.js')).writeAsStringSync(script);
  File(p.join(supportDir, 'novel-plugins', '$id', 'plugin.json')).writeAsStringSync(_nativePluginJson(pluginId, script: script));
  if (storage != null) {
    File(p.join(supportDir, 'novel-plugin-storage', '$id.json'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(storage);
  }
}

void main() {
  late Directory root;
  late AndroidImportPaths paths;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_sources');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin.nightly', 'files'));
    Directory(paths.supportDir).createSync(recursive: true);
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('plugins the native app installed are listed, hashed and runnable in place', () {
    _installNative(paths.supportDir, 'example');
    final store = NovelPluginStore(Directory(p.join(paths.supportDir, 'novel-plugins')));
    final scan = store.scan();
    expect(scan.corrupt, isEmpty);
    final plugin = scan.valid.single;
    expect(plugin.pluginId, 'example');
    expect(plugin.iconUrl, 'https://example.test/icon.png');
    expect(plugin.installedAt, 1700000000000);
    expect(plugin.id, NovelIds.lnreaderSourceId('example'));
    expect(store.script(plugin), _script);
  });

  test('a native plugin without an icon, and a changed script, are told apart', () {
    final id = NovelIds.lnreaderSourceId('plain');
    Directory(p.join(paths.supportDir, 'novel-plugins', '$id')).createSync(recursive: true);
    File(p.join(paths.supportDir, 'novel-plugins', '$id', 'plugin.js')).writeAsStringSync('// edited');
    File(p.join(paths.supportDir, 'novel-plugins', '$id', 'plugin.json')).writeAsStringSync(_nativePluginJson('plain', icon: false));
    final scan = NovelPluginStore(Directory(p.join(paths.supportDir, 'novel-plugins'))).scan();
    expect(scan.valid, isEmpty);
    expect(scan.corrupt.single.pluginId, 'plain');
    expect(scan.corrupt.single.iconUrl, isNull);
  });

  test('the iOS spelling of plugin.json still reads', () {
    final plugin = InstalledNovelPlugin.fromJson({'pluginID': 'ios', 'sha256': 'ab', 'iconURL': 'https://x/i.png'});
    expect(plugin.pluginId, 'ios');
    expect(plugin.iconUrl, 'https://x/i.png');
  });

  test('plugin storage moves into the single file under plugin.<pluginId>, readable by the runtime', () async {
    _installNative(
      paths.supportDir,
      'example',
      // `FileNovelPluginStorage.save`: a flat {key: json text} map.
      storage: '{"lang":"{\\"created\\":\\"2026-01-01T00:00:00Z\\",\\"value\\":\\"en\\"}","empty":""}',
    );
    // A storage file whose plugin is no longer installed has nowhere to go.
    File(p.join(paths.supportDir, 'novel-plugin-storage', '99.json')).writeAsStringSync('{"k":"v"}');
    final prefs = MemoryServerPrefs();
    final importer = LegacySourcesImport(prefs: prefs);

    final warnings = await importer.apply(paths);

    expect(warnings, isEmpty);
    expect(importer.storageMoved, 1);
    final storage = FileNovelPluginStorage(JsonFileStore(File(p.join(paths.supportDir, 'novel-plugin-storage.json'))));
    expect(storage.keys(plugin: 'example'), ['lang']);
    expect(jsonDecode(storage.get('lang', plugin: 'example')!)['value'], 'en');
  });

  test('storage the Flutter app already holds is kept, and a second run adds nothing', () async {
    _installNative(paths.supportDir, 'example', storage: '{"lang":"\\"old\\""}');
    final file = File(p.join(paths.supportDir, 'novel-plugin-storage.json'))
      ..writeAsStringSync('{"plugin.example":{"lang":"\\"new\\""}}');
    final importer = LegacySourcesImport(prefs: MemoryServerPrefs());
    await importer.apply(paths);
    await importer.apply(paths);
    expect(importer.storageMoved, 0);
    expect(jsonDecode(file.readAsStringSync()), {'plugin.example': {'lang': '"new"'}});
  });

  test('a plugin that changed since it was installed is warned about', () async {
    _installNative(paths.supportDir, 'example');
    File(p.join(paths.supportDir, 'novel-plugins', '${NovelIds.lnreaderSourceId('example')}', 'plugin.js')).writeAsStringSync('// changed');
    final importer = LegacySourcesImport(prefs: MemoryServerPrefs());
    final warnings = await importer.apply(paths);
    expect(importer.pluginsBroken, 1);
    expect(warnings, hasLength(1));
  });

  test('CloudStream repositories (repos.json) join the saved ones without duplicates', () async {
    // Kotlin `Stored(repos)`: each `CloudStreamRepo` carries its extension list, which the add-on refreshes.
    File(p.join(paths.supportDir, 'cloudstream', 'repos.json'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        '{"repos":[{"url":"https://repo.example/cs.json","name":"Example repo","extensions":'
        '[{"internalName":"X","name":"X","installed":true}]},{"url":"https://other.example/repo.json"}]}',
      );
    final prefs = MemoryServerPrefs({
      ServerKeys.cloudStreamCompanionRepos: jsonEncode([
        {'url': 'https://other.example/repo.json', 'name': 'Mine', 'extensions': <Object?>[]},
      ]),
    });
    final importer = LegacySourcesImport(prefs: prefs);
    await importer.apply(paths);
    expect(importer.cloudStreamMoved, 1);
    final saved = jsonDecode(prefs.read(ServerKeys.cloudStreamCompanionRepos)!) as List;
    expect(saved.map((r) => (r as Map)['url']), ['https://other.example/repo.json', 'https://repo.example/cs.json']);
    expect((saved.first as Map)['name'], 'Mine');
    expect((saved.last as Map)['name'], 'Example repo');
  });

  group('source language default', () {
    test('an unset native filter becomes all, en and the device language', () {
      expect(legacyEnabledLanguages(hasPreferences: true, saved: null, device: 'DE'), ['all', 'en', 'de']);
      expect(legacyEnabledLanguages(hasPreferences: true, saved: null, device: 'en'), ['all', 'en']);
    });

    test('a saved filter, or no old preferences, is left alone', () {
      expect(legacyEnabledLanguages(hasPreferences: true, saved: ['all'], device: 'de'), isNull);
      expect(legacyEnabledLanguages(hasPreferences: false, saved: null, device: 'de'), isNull);
    });

    test('is written to the settings once, never over a choice', () async {
      Directory(paths.sharedPrefsDir).createSync(recursive: true);
      File(p.join(paths.sharedPrefsDir, 'app.yorin.nightly_preferences.xml')).writeAsStringSync(
        "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n<boolean name=\"display_unread_badge\" value=\"true\" />\n</map>\n",
      );
      final settings = SettingsStore(MemorySettingsBackend());
      await LegacySourcesImport(prefs: MemoryServerPrefs(), settings: settings, deviceLanguage: 'fr').apply(paths);
      expect(settings.get(SettingKeys.enabledLanguages), ['all', 'en', 'fr']);
      await settings.set(SettingKeys.enabledLanguages, ['all']);
      await LegacySourcesImport(prefs: MemoryServerPrefs(), settings: settings, deviceLanguage: 'fr').apply(paths);
      expect(settings.get(SettingKeys.enabledLanguages), ['all']);
    });
  });
}

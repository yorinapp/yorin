import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/legacy_android_stores.dart';
import 'package:yorin/data/importer/legacy_secrets.dart';
import 'package:yorin/data/importer/shared_prefs_xml.dart';

/// "Decrypts" `enc:<plain>`; anything else is a value whose Keystore key is gone.
class _PrefixDecryptor implements LegacySecretDecryptor {
  final aliases = <String>{};

  @override
  Future<String?> decrypt({required String alias, required String base64}) async {
    aliases.add(alias);
    return base64.startsWith('enc:') ? base64.substring(4) : null;
  }
}

void _prefs(String dir, String name, String body) {
  File(p.join(dir, '$name.xml'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync("<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n$body\n</map>\n");
}

void main() {
  late Directory root;
  late AndroidImportPaths paths;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_stores');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin', 'files'));
    Directory(paths.supportDir).createSync(recursive: true);
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('lists every Keystore secret with its Flutter key', () {
    _prefs(paths.sharedPrefsDir, 'yorin_habits_lock', '<string name="pin">enc:1234</string>');
    _prefs(paths.sharedPrefsDir, 'stremio_account_secure', '<string name="auth_key">enc:auth</string>');
    _prefs(paths.sharedPrefsDir, 'torbox_secure', '<string name="api_key">enc:tb</string>');
    _prefs(paths.sharedPrefsDir, 'nuvio_plugins', '<string name="tmdb_api_key">enc:tmdb</string>');
    _prefs(paths.sharedPrefsDir, 'stremio_addon_urls', '<string name="stremio-secret://host/ab12">enc:https://x</string>');
    _prefs(paths.sharedPrefsDir, 'media_source_42',
        '<string name="secret.token">enc:&quot;t&quot;</string>\n<string name="value.quality">&quot;1080p&quot;</string>');
    final targets = {for (final m in legacySecretMoves(paths.sharedPrefsDir)) m.target};
    expect(targets, {
      'habits_lock_pin',
      'stremio.account.authKey',
      'media.settings.torbox.apiKey',
      'media.settings.plugins.tmdb-key',
      'stremio.secret.stremio-secret://host/ab12',
      'media.settings.42.token',
    });
  });

  test('media source plain values become one JSON object; bad JSON is dropped', () {
    final prefs = SharedPrefsFile(parseSharedPrefsXml('<map>'
        '<string name="value.quality">"1080p"</string>'
        '<string name="value.subs">true</string>'
        '<string name="value.broken">{nope</string>'
        '<string name="secret.token">xyz</string>'
        '</map>'));
    expect(jsonDecode(mediaSourcePlainSettings(prefs)!), {'quality': '1080p', 'subs': true});
    expect(mediaSourcePlainSettings(SharedPrefsFile.empty), isNull);
  });

  test('JS preferences keep booleans, strings and sets (sorted lists)', () {
    final prefs = SharedPrefsFile(parseSharedPrefsXml('<map>'
        '<boolean name="nsfw" value="true" />'
        '<string name="lang">en</string>'
        '<set name="tags"><string>b</string><string>a</string></set>'
        '<int name="ignored" value="3" />'
        '</map>'));
    expect(jsonDecode(jsPreferencesJson(prefs)!), {
      'nsfw': true,
      'lang': 'en',
      'tags': ['a', 'b'],
    });
  });

  test('apply moves secrets, settings, JS prefs and media sources without overwriting', () async {
    _prefs(paths.sharedPrefsDir, 'yorin_habits_lock', '<string name="pin">enc:1234</string>');
    _prefs(paths.sharedPrefsDir, 'stremio_account_secure', '<string name="auth_key">enc:new</string>');
    _prefs(paths.sharedPrefsDir, 'torbox_secure', '<string name="api_key">lost-key</string>');
    _prefs(paths.sharedPrefsDir, 'media_source_7', '<string name="value.q">"720p"</string>');
    _prefs(paths.sharedPrefsDir, 'source_99', '<string name="lang">fr</string>');
    final legacy = Directory(p.join(paths.supportDir, 'media-sources', 'sources', '7'))..createSync(recursive: true);
    File(p.join(legacy.path, 'source.js')).writeAsStringSync('// js');
    File(p.join(legacy.path, 'manifest.json')).writeAsStringSync('{"entry":{},"sha256":"x"}');
    File(p.join(legacy.path, 'icon.png')).writeAsBytesSync([1, 2]);
    Directory(p.join(paths.supportDir, 'media-sources', 'sources', '8')).createSync(recursive: true); // no script

    final secrets = MemoryKeyValueStore()..values['stremio.account.authKey'] = 'kept';
    final decryptor = _PrefixDecryptor();
    final warnings = await LegacyAndroidStoresImport(decryptor: decryptor, secrets: secrets).apply(paths);

    expect(decryptor.aliases, {LegacySecretsImporter.keystoreAlias});
    expect(secrets.values, {'stremio.account.authKey': 'kept', 'habits_lock_pin': '1234'});
    expect(warnings, hasLength(2)); // the TorBox key, and media source 8
    final settings = jsonDecode(File(p.join(paths.supportDir, 'media-settings.json')).readAsStringSync()) as Map;
    expect(jsonDecode(settings['media.settings.7'] as String), {'q': '720p'});
    expect(jsonDecode(File(p.join(paths.supportDir, 'js-preferences', '99.json')).readAsStringSync()), {'lang': 'fr'});
    final moved = p.join(paths.supportDir, 'MediaSources', '7');
    expect(File(p.join(moved, 'source.js')).readAsStringSync(), '// js');
    expect(File(p.join(moved, 'source.json')).existsSync(), isTrue);
    expect(File(p.join(moved, 'icon.png')).existsSync(), isTrue);
    expect(Directory(p.join(paths.supportDir, 'MediaSources', '8')).existsSync(), isFalse);

    // A second run keeps what's there.
    File(p.join(paths.supportDir, 'js-preferences', '99.json')).writeAsStringSync('{"lang":"de"}');
    await LegacyAndroidStoresImport(decryptor: decryptor, secrets: secrets).apply(paths);
    expect(jsonDecode(File(p.join(paths.supportDir, 'js-preferences', '99.json')).readAsStringSync()), {'lang': 'de'});
  });

  test('a PIN the Keystore no longer opens is a warning', () async {
    _prefs(paths.sharedPrefsDir, 'yorin_habits_lock', '<string name="pin">gone</string>');
    final warnings = await LegacyAndroidStoresImport(decryptor: _PrefixDecryptor(), secrets: MemoryKeyValueStore())
        .apply(paths);
    expect('${warnings.single}', contains('reading lock PIN'));
  });
}

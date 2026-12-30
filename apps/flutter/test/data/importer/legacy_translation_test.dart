import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/ios_importer.dart' show flutterKeyForKeychainAccount;
import 'package:yorin/data/importer/legacy_secrets.dart';
import 'package:yorin/data/importer/legacy_translation.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/translation/translation_secrets.dart';
import 'package:yorin/data/translation/translation_settings.dart';
import 'package:yorin/features/reader/reader_settings.dart';

class _Decryptor implements LegacySecretDecryptor {
  @override
  Future<String?> decrypt({required String alias, required String base64}) async =>
      base64.startsWith('enc:') ? base64.substring(4) : null;
}

void main() {
  late Directory root;
  late AndroidImportPaths paths;
  late SettingsStore settings;
  late MemoryTranslationKeyStore keys;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_translation');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin', 'files'));
    Directory(paths.supportDir).createSync(recursive: true);
    Directory(paths.sharedPrefsDir).createSync(recursive: true);
    settings = SettingsStore(MemorySettingsBackend());
    keys = MemoryTranslationKeyStore();
  });
  tearDown(() => root.deleteSync(recursive: true));

  void prefs(String name, String body) =>
      File(p.join(paths.sharedPrefsDir, '$name.xml')).writeAsStringSync('<map>$body</map>');
  LegacyTranslationImport import() => LegacyTranslationImport(decryptor: _Decryptor(), settings: settings, keys: keys);

  test('settings, AI keys, models and the reader bar move; what is set here already stays', () async {
    prefs('app.yorin_preferences', '''
<string name="__APP_STATE_translation_mode">device</string>
<string name="__APP_STATE_translation_target">sr-Latn</string>
<string name="__APP_STATE_translation_base_url">https://example.test/v1</string>
<boolean name="__APP_STATE_translation_manga_blur" value="true" />
<int name="__APP_STATE_translation_books_ahead" value="5" />
<float name="__APP_STATE_translation_manga_min_confidence" value="0.35" />
<string name="__APP_STATE_reader_bar_buttons">translate,readingMode</string>
<boolean name="__APP_STATE_reader_bar_tip_seen" value="true" />''');
    prefs('translation_keys', '<string name="openai">enc:test-key</string><string name="gemini">broken</string>');
    final models = Directory(p.join(paths.supportDir, 'ai-models'))..createSync();
    File(p.join(models.path, 'gemma-3-1b.gguf')).writeAsStringSync('model');
    File(p.join(models.path, 'qwen-3-4b.gguf.part')).writeAsStringSync('half');
    await settings.set(TranslationKeys.booksAhead, 2);

    final issues = await import().apply(paths);

    expect(settings.get(TranslationKeys.mode), 'device');
    expect(settings.get(TranslationKeys.target), 'sr-Latn');
    expect(settings.get(TranslationKeys.baseUrl), 'https://example.test/v1');
    expect(settings.get(TranslationKeys.mangaBlur), isTrue);
    expect(settings.get(TranslationKeys.mangaMinConfidence), 0.35);
    expect(settings.get(TranslationKeys.booksAhead), 2, reason: 'never overwritten');
    expect(settings.get(ReaderKeys.barButtons), ['translate', 'readingMode']);
    expect(settings.get(ReaderKeys.barTipSeen), isTrue);
    expect(await keys.read('openai'), 'test-key');
    expect(issues, hasLength(1));
    expect(issues.single.items, hasLength(1), reason: 'the one unreadable key, by its service name');
    expect('${issues.single}', isNot(contains('broken')), reason: 'never the key itself');
    final moved = p.join(paths.supportDir, 'translation-models');
    expect(File(p.join(moved, 'gemma-3-1b.gguf')).readAsStringSync(), 'model');
    expect(File(p.join(moved, 'qwen-3-4b.gguf.part')).existsSync(), isTrue);

    // Again: nothing changes.
    expect(await import().apply(paths), hasLength(1));
    expect(File(p.join(moved, 'gemma-3-1b.gguf')).existsSync(), isTrue);
  });

  test('the bar Android writes for everyone is not a choice', () async {
    prefs('app.yorin_preferences', '<string name="__APP_STATE_reader_bar_buttons">readingMode,translate,autoScroll,screenshot</string>');
    await import().apply(paths);
    expect(settings.isSet(ReaderKeys.barButtons), isFalse);
  });

  test('the iPhone keychain accounts of AI keys map to the names the app reads', () {
    expect(flutterKeyForKeychainAccount('translation.key.openai'), 'yorin.translation.key.openai');
  });
}

/// Translation and the reader's bottom bar from the native Android app (0.23.0), where their formats differ from here:
///
/// | Native (Android)                                                        | Flutter                                   |
/// | ----------------------------------------------------------------------- | ----------------------------------------- |
/// | `__APP_STATE_translation_*` (`TranslationPreferences.kt`)               | `translation.*` ([TranslationKeys])       |
/// | `shared_prefs/translation_keys.xml`, Keystore (`TranslationKeys.kt`)    | secure storage ([TranslationKeyStore])    |
/// | `files/ai-models/<id>.gguf` (`DeviceModelManager.kt`)                   | `translation-models/<id>.gguf`            |
/// | `__APP_STATE_reader_bar_buttons`, comma list (`ReaderPreferences.kt`)   | `reader_bar_buttons`, a list              |
///
/// Never overwrites what the Flutter app already holds.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/translation/providers.dart';
import '../../features/reader/reader_settings.dart' show ReaderKeys;
import '../../l10n/l10n.dart';
import '../settings/setting_keys.dart';
import '../settings/settings_store.dart';
import '../translation/translation_secrets.dart';
import '../translation/translation_settings.dart';
import 'android_importer.dart';
import 'legacy_secrets.dart';
import 'legacy_settings.dart';
import 'migration_issue.dart';
import 'shared_prefs_xml.dart';

/// What Android writes for a reader who never chose buttons (`ReaderBarButtons.STANDARD`): not a choice.
const _androidStandardBar = 'readingMode,translate,autoScroll,screenshot';

class LegacyTranslationImport implements LegacyImportExtension {
  LegacyTranslationImport({required this.decryptor, required this.settings, required this.keys});

  final LegacySecretDecryptor decryptor;
  final SettingsStore settings;
  final TranslationKeyStore keys;

  @override
  String get name => currentL10n().coreImportTranslationName;

  @override
  Future<List<MigrationIssue>> apply(AndroidImportPaths paths) async {
    final main = LegacyPreferences.read(paths.sharedPrefsDir, packageName: paths.packageName).main;
    await _settings(main);
    final lost = await _keys(paths);
    final models = moveTranslationModels(p.join(paths.supportDir, 'ai-models'), p.join(paths.supportDir, 'translation-models'));
    return [
      if (lost.isNotEmpty) MigrationIssue(currentL10n().coreImportAiKeysFailed, area: MigrationArea.translation, items: lost),
      if (models.isNotEmpty) MigrationIssue(currentL10n().coreImportModelsFailed, area: MigrationArea.translation, items: models),
    ];
  }

  Future<void> _settings(SharedPrefsFile main) async {
    String key(String k) => '$androidAppStatePrefix$k';

    Future<void> put<T extends Object>(SettingKey<T> target, T? value) async {
      if (value != null && !settings.isSet(target)) await settings.set(target, value);
    }

    for (final (native, target) in const [
      ('mode', TranslationKeys.mode),
      ('source', TranslationKeys.source),
      ('target', TranslationKeys.target),
      ('provider', TranslationKeys.provider),
      ('model', TranslationKeys.model),
      ('base_url', TranslationKeys.baseUrl),
      ('device_model', TranslationKeys.deviceModel),
      ('books_show', TranslationKeys.booksShow),
      ('manga_ocr', TranslationKeys.mangaOcr),
      ('manga_font', TranslationKeys.mangaFont),
      ('manga_text_case', TranslationKeys.mangaTextCase),
      ('manga_colors', TranslationKeys.mangaColors),
    ]) {
      await put(target, main.string(key('translation_$native')));
    }
    for (final (native, target) in const [
      ('subtitles_select_when_ready', TranslationKeys.subtitlesSelectWhenReady),
      ('subtitles_save_with_downloads', TranslationKeys.subtitlesSaveWithDownloads),
      ('manga_blur', TranslationKeys.mangaBlur),
      ('manga_show_original', TranslationKeys.mangaShowOriginal),
    ]) {
      await put(target, main.boolean(key('translation_$native')));
    }
    for (final (native, target) in const [
      ('books_ahead', TranslationKeys.booksAhead),
      ('manga_ahead', TranslationKeys.mangaAhead),
      ('manga_size', TranslationKeys.mangaSize),
    ]) {
      await put(target, main.integer(key('translation_$native')));
    }
    // A Kotlin Float (0.35 reads back as 0.3499999940395355): two decimals, the setting's own step.
    final confidence = main.decimal(key('translation_manga_min_confidence'));
    await put(TranslationKeys.mangaMinConfidence, confidence == null ? null : (confidence * 100).roundToDouble() / 100);

    final bar = main.string(key('reader_bar_buttons'));
    if (bar != null && bar != _androidStandardBar) {
      await put(ReaderKeys.barButtons, [for (final id in bar.split(',')) if (id.trim().isNotEmpty) id.trim()]);
    }
    await put(ReaderKeys.barTipSeen, main.boolean(key('reader_bar_tip_seen')));
  }

  /// Returns the providers whose key could not be read.
  Future<List<String>> _keys(AndroidImportPaths paths) async {
    final lost = <String>[];
    for (final MapEntry(key: id, :value) in SharedPrefsFile.read(paths.sharedPrefsDir, 'translation_keys').values.entries) {
      if (value is! String || value.isEmpty || await keys.read(id) != null) continue;
      final plain = await decryptor.decrypt(alias: LegacySecretsImporter.keystoreAlias, base64: value);
      if (plain == null || plain.isEmpty) {
        lost.add(translationProviders.where((p) => p.id == id).firstOrNull?.name ?? id);
      } else {
        await keys.write(id, plain);
      }
    }
    return lost;
  }
}

/// Renames the downloaded AI models (and unfinished downloads) from the native folder to this app's. Renamed, not
/// copied: they are gigabytes, and can be downloaded again. Returns the ids that could not be moved.
List<String> moveTranslationModels(String from, String to) {
  final source = Directory(from);
  if (!source.existsSync()) return const [];
  final failed = <String>[];
  for (final file in source.listSync().whereType<File>()) {
    final name = p.basename(file.path);
    if (!name.endsWith('.gguf') && !name.endsWith('.gguf.part')) continue;
    final target = File(p.join(to, name));
    if (target.existsSync()) continue;
    try {
      Directory(to).createSync(recursive: true);
      file.renameSync(target.path);
    } on FileSystemException {
      if (name.endsWith('.gguf')) failed.add(name.substring(0, name.length - '.gguf'.length));
    }
  }
  return failed;
}

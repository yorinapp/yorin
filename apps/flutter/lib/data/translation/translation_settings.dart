/// The `translation.*` settings (docs/translation-engine.md, contracts/fixtures/translation "Backup"): the key names
/// and rules are the contract's, so a backup from any Yorin app restores here. Registered in `SettingKeys.all`.
library;

import '../../domain/translation/languages.dart';
import '../../domain/translation/providers.dart';
import '../settings/setting_keys.dart';
import '../settings/setting_value.dart';
import '../settings/settings_store.dart';

abstract final class TranslationKeys {
  static const mode = StringKey('translation.mode', SettingKind.string, 'online');
  static const source = StringKey('translation.source', SettingKind.string, 'auto');
  static const target = StringKey('translation.target', SettingKind.string, '');
  static const provider = StringKey('translation.provider', SettingKind.string, 'openai');
  static const model = StringKey('translation.model', SettingKind.string, '');
  static const baseUrl = StringKey('translation.baseUrl', SettingKind.string, '');
  static const deviceModel = StringKey('translation.deviceModel', SettingKind.string, '');
  static const subtitlesSelectWhenReady = BoolKey('translation.subtitles.selectWhenReady', SettingKind.bool, true);
  static const subtitlesSaveWithDownloads = BoolKey('translation.subtitles.saveWithDownloads', SettingKind.bool, true);
  static const booksShow = StringKey('translation.books.show', SettingKind.string, 'translated');
  static const booksAhead = IntKey('translation.books.ahead', SettingKind.int, 3);
  static const mangaOcr = StringKey('translation.manga.ocr', SettingKind.string, 'accurate');
  static const mangaMinConfidence = DoubleKey('translation.manga.minConfidence', SettingKind.double, 0.5);
  static const mangaFont = StringKey('translation.manga.font', SettingKind.string, '');
  static const mangaTextCase = StringKey('translation.manga.textCase', SettingKind.string, 'auto');
  static const mangaAhead = IntKey('translation.manga.ahead', SettingKind.int, 2);
  /// "Blur until translated": kept on this device only, not part of the contract's backup keys.
  static const mangaBlur = BoolKey('translation.manga.blur', SettingKind.bool, false);
  static const mangaShowOriginal = BoolKey('translation.manga.showOriginal', SettingKind.bool, false);

  /// Lettering size, device only: 0 = like the original, else 14 / 18 / 24 (points on a phone-wide page).
  static const mangaSize = IntKey('translation.manga.size', SettingKind.int, 0);

  /// Lettering colours, device only: `page` (the original's colours and outline) or `plain` (black or white).
  static const mangaColors = StringKey('translation.manga.colors', SettingKind.string, 'page');

  /// Every key, which travels in backups (never the API keys, the cache or models).
  static const List<SettingKey<Object>> synced = [
    mode, source, target, provider, model, baseUrl, deviceModel, //
    subtitlesSelectWhenReady, subtitlesSaveWithDownloads, //
    booksShow, booksAhead, //
    mangaOcr, mangaMinConfidence, mangaFont, mangaTextCase, mangaAhead, mangaShowOriginal,
  ];

  static final Set<String> names = {for (final k in synced) k.name};
}

/// A restored backup value for a `translation.*` key, or null to skip it: the contract's `normalizeSetting`
/// (wrong type keeps [current], enums and languages are checked, numbers clamp and snap).
SettingValue? normalizedTranslationRestore(String key, SettingValue value, SettingsStore store) {
  final k = SettingKeys.byName[key];
  if (k == null) return null;
  final current = store.get(k);
  final raw = switch (value) {
    BoolSetting(:final value) => value,
    IntSetting(:final value) => value,
    DoubleSetting(:final value) => value,
    StringSetting(:final value) => value,
    StringsSetting() => null,
  };
  // The contract stores `minConfidence` as a double; an integer encoding of a whole number widens.
  final result = normalizeTranslationSetting(key, raw, current);
  if (result.skip) return null;
  return SettingValue.fromRaw(result.value);
}

/// What the app uses of the settings: the target defaults to the app language.
class TranslationPrefs {
  const TranslationPrefs(this.store, this.appLocale);

  final SettingsStore store;
  final String appLocale;

  String get mode => store.get(TranslationKeys.mode);
  String get source => store.get(TranslationKeys.source);
  String get target {
    final t = store.get(TranslationKeys.target);
    return t.isEmpty ? translationAppTarget(appLocale) : t;
  }

  String get provider => store.get(TranslationKeys.provider);
  String get model => store.get(TranslationKeys.model);
  String get baseUrl => store.get(TranslationKeys.baseUrl);
}

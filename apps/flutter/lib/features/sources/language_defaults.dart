/// The languages sources are listed in before the user chooses, and the one-time addition of sub-languages, as native
/// does them (apps/android: `LocaleHelper.getDefaultEnabledLanguages`, `ExtensionManager.enableAdditionalSubLanguages`).
library;

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_store.dart';

/// The device's language, "en" and "all" (iOS `AppPreferences.defaultLanguages`, in that order).
Set<String> defaultEnabledLanguages(String deviceLanguage) => {if (deviceLanguage.isNotEmpty) deviceLanguage, 'en', 'all'};

/// The languages in force: what the user stored, or the defaults while nothing is stored (native's preference default).
Set<String> effectiveEnabledLanguages(SettingsStore store, String deviceLanguage) => store.isSet(SettingKeys.enabledLanguages)
    ? store.get(SettingKeys.enabledLanguages).toSet()
    : defaultEnabledLanguages(deviceLanguage);

/// Native `enableAdditionalSubLanguages`: a device language such as `zh` also enables `zh-Hans` and `zh-Hant`, `es`
/// also `es-419`, and `pt` also `pt-BR`: the languages [available] sources have that start with the device language.
List<String> subLanguagesToEnable(Iterable<String> available, String deviceLanguage) {
  if (deviceLanguage.isEmpty) return const [];
  final seen = <String>{};
  return [
    for (final lang in available)
      if (lang != deviceLanguage && lang.startsWith(deviceLanguage) && seen.add(lang)) lang,
  ];
}

/// The first-run step: when the user has not chosen languages yet, stores the defaults with the sub-languages the
/// repositories' sources offer. Answers whether it stored them. Once stored, the choice is the user's and never
/// changes again, as native's `subLanguagesEnabledOnFirstRun` guard.
Future<bool> enableSubLanguagesOnFirstRun(SettingsStore store, {required Iterable<String> available, required String deviceLanguage}) async {
  if (store.isSet(SettingKeys.enabledLanguages)) return false;
  final list = available.toList();
  if (list.isEmpty) return false;
  final languages = {...defaultEnabledLanguages(deviceLanguage), ...subLanguagesToEnable(list, deviceLanguage)};
  await store.set(SettingKeys.enabledLanguages, languages.toList());
  return true;
}

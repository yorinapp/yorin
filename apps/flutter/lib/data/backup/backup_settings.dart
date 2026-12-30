/// App settings in a backup (`ShioriExtras.settings`, field 7700.5): the [SettingsStore] view of them
/// (`backupSettings` / `restoreSettings`) converted to and from the backup's `Setting` messages.
///
/// `extension_repos` and `manga.hostedSources.repositories` never travel as settings: the JavaScript, Shosetsu and
/// IReader repos go in `ShioriExtras.mangaRepos` (field 7), whose restore is a union and which native Android reads,
/// while restoring the setting would replace the device's list and drop its repos.
library;

import '../settings/setting_keys.dart';
import '../settings/setting_value.dart' as st;
import '../settings/settings_store.dart';
import '../translation/translation_settings.dart';
import 'backup.dart';

/// Setting keys left out of backups and skipped on restore, with the reason above.
final Set<String> settingsNotInBackup = {
  SettingKeys.extensionRepositories.name,
  SettingKeys.hostedSourceRepositories.name,
};

/// A store value as a backup `Setting`.
BackupSetting toBackupSetting(String key, st.SettingValue value) =>
    BackupSetting(
      key: key,
      value: switch (value) {
        st.BoolSetting(:final value) => BoolSetting(value),
        st.IntSetting(:final value) => IntSetting(value),
        st.DoubleSetting(:final value) => DoubleSetting(value),
        st.StringSetting(:final value) => StringSetting(value),
        st.StringsSetting(:final value) => StringListSetting(value),
      },
    );

/// A backup `Setting`'s value as the store holds it. A whole number written as an int (`sint64`) for a key this
/// app stores as a double is widened, so another app's integer encoding still applies.
st.SettingValue fromBackupSetting(BackupSetting setting) {
  final value = setting.value;
  final key = SettingKeys.byName[setting.key];
  return switch (value) {
    BoolSetting(:final value) => st.BoolSetting(value),
    IntSetting(:final value) when key?.kind == st.SettingKind.double =>
      st.DoubleSetting(value.toDouble()),
    IntSetting(:final value) => st.IntSetting(value),
    DoubleSetting(:final value) => st.DoubleSetting(value),
    StringSetting(:final value) => st.StringSetting(value),
    StringListSetting(:final value) => st.StringsSetting(value),
  };
}

/// The settings a backup made now carries: the store's synced, set keys, in [SettingKeys.all] order, then [extra]
/// (settings kept outside the store, such as the novel reader's `novels.*` keys).
List<BackupSetting> backupSettingsFrom(
  SettingsStore store, {
  List<BackupSetting> extra = const [],
}) => [
  for (final MapEntry(:key, :value) in store.backupSettings().entries)
    if (!settingsNotInBackup.contains(key)) toBackupSetting(key, value),
  ...extra,
];

/// Applies the restored [settings] the store knows (unknown keys such as `desktop.*`, `novels.*` and `watching.*`
/// are left for their owners). Returns the keys applied.
Future<Set<String>> restoreSettingsInto(
  SettingsStore store,
  List<BackupSetting> settings,
) {
  final values = <String, st.SettingValue>{};
  for (final s in settings) {
    if (settingsNotInBackup.contains(s.key)) continue;
    final value = fromBackupSetting(s);
    if (TranslationKeys.names.contains(s.key)) {
      // `translation.*` values are checked and clamped as the contract's `normalizeSetting` says.
      final normalized = normalizedTranslationRestore(s.key, value, store);
      if (normalized != null) values[s.key] = normalized;
    } else {
      values[s.key] = value;
    }
  }
  return store.restoreSettings(values);
}

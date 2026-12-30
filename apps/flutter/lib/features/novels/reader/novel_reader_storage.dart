/// Where the reader's settings live (iOS `NovelReaderSettingsStore`): `novel_reader_settings_v2` (the stored keys as
/// JSON) for everyone, `novel_reader_settings_v2_<novel id>` for a title that has its own, `novel_reader_profiles`
/// for the profiles, and the measured reading speed. All are device settings, never synced; the backup carries the
/// `novels.*` view of the global ones (data/backup).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../../../data/backup/models/extras.dart' show BackupSetting;
import 'novel_reader_settings.dart';
import 'novel_settings_backup.dart';

class NovelReaderStorage {
  NovelReaderStorage(this._store);
  final SettingsStore? _store;

  static const _globalName = 'novel_reader_settings_v2';
  static const profilesKey = StringKey('novel_reader_profiles', SettingKind.string, '[]', synced: false);
  static const wpmKey = IntKey('novel_reader_wpm', SettingKind.int, 0, synced: false);

  /// Continuous scroll (Reading mode "Continuous"): this device's choice, on top of `mode == scroll` (iOS
  /// `NovelReaderModel.continuousKey`).
  static const continuousKey = BoolKey('novel_reader_continuous', SettingKind.bool, false, synced: false);

  static StringKey _key(String name) => StringKey(name, SettingKind.string, '', synced: false);
  static StringKey _titleKey(int novelId) => _key('${_globalName}_$novelId');

  NovelReaderSettings global() => NovelReaderSettings.decode(_store?.get(_key(_globalName))) ?? NovelReaderSettings();

  NovelReaderSettings? override(int novelId) => NovelReaderSettings.decode(_store?.get(_titleKey(novelId)));

  /// The settings a title reads with.
  NovelReaderSettings effective(int novelId) => override(novelId) ?? global();

  void save(NovelReaderSettings settings, {required int novelId, required bool perTitle}) {
    final store = _store;
    if (store == null) return;
    store.set(perTitle ? _titleKey(novelId) : _key(_globalName), settings.encode());
    if (!perTitle) store.reset(_titleKey(novelId));
  }

  void clearOverride(int novelId) => _store?.reset(_titleKey(novelId));

  List<NovelReaderProfile> profiles() => NovelReaderProfile.parse(_store?.get(profilesKey) ?? '[]');

  void saveProfiles(List<NovelReaderProfile> profiles) => _store?.set(profilesKey, NovelReaderProfile.encodeAll(profiles));

  /// The `novels.*` keys a backup carries (iOS `NovelReaderSettingsStore.backupSettings`).
  List<BackupSetting> backupSettings() => NovelSettingsBackup.settings(global(), profiles: profiles());

  /// A restore applies the `novels.*` keys it finds on top of the current global settings, and the profiles (iOS
  /// `NovelReaderSettingsStore.applyBackup`).
  void applyBackup(List<BackupSetting> settings) {
    final restored = NovelSettingsBackup.apply(settings, global());
    final store = _store;
    if (restored == null || store == null) return;
    store.set(_key(_globalName), restored.settings.encode());
    if (restored.profiles case final profiles?) saveProfiles(profiles);
  }

  bool get continuousOn => _store?.get(continuousKey) ?? false;
  set continuousOn(bool value) => _store?.set(continuousKey, value);

  /// The reading speed the reader measured (50 to 1500 words a minute; 0 = none yet).
  int get wpm => _store?.get(wpmKey) ?? 0;
  set wpm(int value) => _store?.set(wpmKey, value);
}

final novelReaderStorageProvider = Provider<NovelReaderStorage>(
  (ref) => NovelReaderStorage(ref.watch(settingsStoreProvider).value),
);

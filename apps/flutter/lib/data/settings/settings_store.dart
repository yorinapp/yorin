import 'dart:async';

import 'setting_keys.dart';
import 'setting_value.dart';
import 'settings_backend.dart';

/// Typed app settings, as iOS `AppPreferences`: one value per [SettingKey], its default when never set or
/// stored with another type. [backupSettings] and [restoreSettings] are the `ShioriExtras.settings` (backup field
/// 7700.5) view of the same values, following iOS `SyncedSettings`.
class SettingsStore {
  SettingsStore(this._backend);

  /// The store over `shared_preferences`, with keys under `yorin.`.
  static Future<SettingsStore> open() async => SettingsStore(await SharedPreferencesSettingsBackend.open());

  final SettingsBackend _backend;
  final _changes = StreamController<String>.broadcast(sync: true);

  /// Names of settings as they change.
  Stream<String> get changes => _changes.stream;

  T get<T extends Object>(SettingKey<T> key) => key.cast(_backend.read(key.name)) ?? key.defaultValue;

  /// Whether [key] holds a value of its own type, rather than its default.
  bool isSet(SettingKey<Object> key) => key.cast(_backend.read(key.name)) != null;

  Future<void> set<T extends Object>(SettingKey<T> key, T value) async {
    await _backend.write(key.name, value);
    _changes.add(key.name);
  }

  Future<void> reset(SettingKey<Object> key) async {
    await _backend.remove(key.name);
    _changes.add(key.name);
  }

  /// The settings that travel in a backup: every synced key this device has set; never-set keys are left out, as
  /// on iOS.
  Map<String, SettingValue> backupSettings() => {
    for (final key in SettingKeys.all)
      if (key.synced && isSet(key)) key.name: SettingValue.fromRaw(get(key))!,
  };

  /// Applies the settings of a restored backup that this app knows, with the type it stores them with. Unknown
  /// keys (`desktop.*`, newer apps') and values of another type are skipped. Returns the names applied.
  Future<Set<String>> restoreSettings(Map<String, SettingValue> values) async {
    final applied = <String>{};
    for (final MapEntry(key: name, :value) in values.entries) {
      final key = SettingKeys.byName[name];
      if (key == null || !key.synced || key.kind != value.kind) continue;
      await _backend.write(name, value.raw);
      _changes.add(name);
      applied.add(name);
    }
    return applied;
  }

  Future<void> dispose() => _changes.close();
}

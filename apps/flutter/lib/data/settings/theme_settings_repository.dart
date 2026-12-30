import '../../design/theme.dart';
import '../../design/tokens.dart';
import 'setting_keys.dart';
import 'settings_store.dart';

/// Loads and saves [ThemeSettings] in the settings store with the iOS keys and encodings: `light_theme` and
/// `dark_theme` as `AppTheme.rawValue`, `night_mode` as AppCompatDelegate's MODE_NIGHT_* (-1, 1, 2) and
/// `pref_theme_dark_amoled_key`.
class ThemeSettingsRepository {
  const ThemeSettingsRepository(this._store);

  final SettingsStore _store;

  static final _names = {
    SettingKeys.lightTheme.name,
    SettingKeys.darkTheme.name,
    SettingKeys.nightMode.name,
    SettingKeys.amoledDark.name,
  };

  /// Fires when a theme setting changes in the store, including by a restore or sync, so the theme can [load]
  /// again. Saves through [save] fire it too.
  Stream<void> get changes => _store.changes.where(_names.contains).map((_) {});

  ThemeSettings load() => ThemeSettings(
    theme: AppTheme.fromRaw(_store.get(SettingKeys.lightTheme)),
    darkTheme: AppTheme.fromRaw(_store.get(SettingKeys.darkTheme)),
    nightMode: nightModeFromRaw(_store.get(SettingKeys.nightMode)),
    amoled: _store.get(SettingKeys.amoledDark),
  );

  /// Writes only the values that changed, so an unchanged default stays unset (and out of backups), as on iOS.
  Future<void> save(ThemeSettings settings) async {
    final current = load();
    if (settings.theme != current.theme) {
      await _store.set(SettingKeys.lightTheme, settings.theme.rawValue);
    }
    if (settings.darkTheme != current.darkTheme) {
      await _store.set(SettingKeys.darkTheme, settings.darkTheme.rawValue);
    }
    if (settings.nightMode != current.nightMode) {
      await _store.set(SettingKeys.nightMode, nightModeToRaw(settings.nightMode));
    }
    if (settings.amoled != current.amoled) {
      await _store.set(SettingKeys.amoledDark, settings.amoled);
    }
  }

  static NightMode nightModeFromRaw(int raw) => switch (raw) {
    1 => NightMode.light,
    2 => NightMode.dark,
    _ => NightMode.system,
  };

  static int nightModeToRaw(NightMode mode) => switch (mode) {
    NightMode.system => -1,
    NightMode.light => 1,
    NightMode.dark => 2,
  };
}

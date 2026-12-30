import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/setting_value.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';

void main() {
  group('SettingsStore', () {
    test('unset keys read their iOS defaults', () {
      final store = SettingsStore(MemorySettingsBackend());
      expect(store.get(SettingKeys.nightMode), -1);
      expect(store.get(SettingKeys.lightTheme), 'DEFAULT');
      expect(store.get(SettingKeys.amoledDark), isFalse);
      expect(store.get(SettingKeys.libraryLayout), 2);
      expect(store.get(SettingKeys.gridSize), 1.0);
      expect(store.get(SettingKeys.libraryUpdateDeviceRestrictions), ['wifi']);
      expect(store.get(SettingKeys.secureScreen), 'INCOGNITO');
      expect(store.isSet(SettingKeys.nightMode), isFalse);
    });

    test('every kind round-trips', () async {
      final store = SettingsStore(MemorySettingsBackend());
      await store.set(SettingKeys.amoledDark, true);
      await store.set(SettingKeys.nightMode, 2);
      await store.set(SettingKeys.gridSize, 1.5);
      await store.set(SettingKeys.darkTheme, 'TOKYO_NIGHT');
      await store.set(SettingKeys.pinnedSources, ['1', '2']);
      expect(store.get(SettingKeys.amoledDark), isTrue);
      expect(store.get(SettingKeys.nightMode), 2);
      expect(store.get(SettingKeys.gridSize), 1.5);
      expect(store.get(SettingKeys.darkTheme), 'TOKYO_NIGHT');
      expect(store.get(SettingKeys.pinnedSources), ['1', '2']);
      await store.reset(SettingKeys.nightMode);
      expect(store.get(SettingKeys.nightMode), -1);
    });

    test('a value of another type reads as the default; a whole double reads from an int', () {
      final store = SettingsStore(MemorySettingsBackend({'night_mode': 'dark', 'grid_size_float': 2}));
      expect(store.get(SettingKeys.nightMode), -1);
      expect(store.isSet(SettingKeys.nightMode), isFalse);
      expect(store.get(SettingKeys.gridSize), 2.0);
    });

    test('changes name the setting that changed', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final names = <String>[];
      store.changes.listen(names.add);
      await store.set(SettingKeys.incognitoMode, true);
      await store.reset(SettingKeys.incognitoMode);
      expect(names, ['incognito_mode', 'incognito_mode']);
    });

    test('backupSettings holds the synced keys this device set, typed as the backup Setting', () async {
      final store = SettingsStore(MemorySettingsBackend());
      await store.set(SettingKeys.nightMode, 2);
      await store.set(SettingKeys.lightTheme, 'LAVENDER');
      await store.set(SettingKeys.hiddenSources, ['42']);
      await store.set(SettingKeys.useBiometrics, true); // Security belongs to the device.
      expect(store.backupSettings(), {
        'night_mode': const IntSetting(2),
        'light_theme': const StringSetting('LAVENDER'),
        'hidden_catalogues': StringsSetting(['42']),
      });
    });

    test('restoreSettings applies known keys of the right type and skips the rest', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final applied = await store.restoreSettings({
        'pref_theme_dark_amoled_key': const BoolSetting(true),
        'dark_theme': const StringSetting('LIME'),
        'night_mode': const StringSetting('2'), // Wrong type.
        'desktop.theme': const StringSetting('"dark"'), // Desktop's own.
        'use_biometrics': const BoolSetting(true), // Not synced.
        'pref_library_update_interval_key': const IntSetting(12),
      });
      expect(applied, {'pref_theme_dark_amoled_key', 'dark_theme', 'pref_library_update_interval_key'});
      expect(store.get(SettingKeys.amoledDark), isTrue);
      expect(store.get(SettingKeys.darkTheme), 'LIME');
      expect(store.get(SettingKeys.libraryUpdateInterval), 12);
      expect(store.isSet(SettingKeys.nightMode), isFalse);
      expect(store.get(SettingKeys.useBiometrics), isFalse);
    });

    test('a backup written by one store restores into another unchanged', () async {
      final from = SettingsStore(MemorySettingsBackend());
      await from.set(SettingKeys.lightTheme, 'TAKO');
      await from.set(SettingKeys.gridSize, 1.25); // Device-only: does not travel.
      await from.set(SettingKeys.removeAfterReadSlots, 1);
      final to = SettingsStore(MemorySettingsBackend());
      await to.restoreSettings(from.backupSettings());
      expect(to.backupSettings(), from.backupSettings());
      expect(to.isSet(SettingKeys.gridSize), isFalse);
    });

    test('every key name is unique', () {
      expect(SettingKeys.byName.length, SettingKeys.all.length);
    });

    test('defaultLanguages is the device language, then en and all', () {
      expect(SettingKeys.defaultLanguages('ja-JP'), ['ja', 'en', 'all']);
      expect(SettingKeys.defaultLanguages('en_US'), ['en', 'all']);
      expect(SettingKeys.defaultLanguages(null), ['en', 'all']);
    });
  });

  group('SharedPreferencesSettingsBackend', () {
    test('stores every kind under yorin. and ignores other keys', () async {
      SharedPreferences.setMockInitialValues({'yorin.night_mode': 1, 'other': true});
      final store = await SettingsStore.open();
      expect(store.get(SettingKeys.nightMode), 1);
      await store.set(SettingKeys.amoledDark, true);
      await store.set(SettingKeys.gridSize, 0.75);
      await store.set(SettingKeys.lightTheme, 'YOTSUBA');
      await store.set(SettingKeys.pinnedSources, ['7']);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('yorin.pref_theme_dark_amoled_key'), isTrue);
      expect(prefs.getDouble('yorin.grid_size_float'), 0.75);
      expect(prefs.getString('yorin.light_theme'), 'YOTSUBA');
      expect(prefs.getStringList('yorin.pinned_catalogues'), ['7']);

      final backend = SharedPreferencesSettingsBackend(prefs);
      expect(backend.names, {
        'night_mode',
        'pref_theme_dark_amoled_key',
        'grid_size_float',
        'light_theme',
        'pinned_catalogues',
      });

      final reopened = await SettingsStore.open();
      expect(reopened.get(SettingKeys.pinnedSources), ['7']);
      await reopened.reset(SettingKeys.nightMode);
      expect(prefs.containsKey('yorin.night_mode'), isFalse);
    });
  });
}

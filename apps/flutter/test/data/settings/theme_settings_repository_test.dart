import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/setting_value.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/settings/theme_settings_repository.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';

void main() {
  group('ThemeSettingsRepository', () {
    test('a fresh store loads the default theme settings', () {
      final settings = ThemeSettingsRepository(SettingsStore(MemorySettingsBackend())).load();
      expect(settings.theme, AppTheme.tachiyomi);
      expect(settings.darkTheme, AppTheme.tachiyomi);
      expect(settings.nightMode, NightMode.system);
      expect(settings.amoled, isFalse);
    });

    test('reads the iOS keys and encodings', () {
      final store = SettingsStore(
        MemorySettingsBackend({
          'light_theme': 'LAVENDER',
          'dark_theme': 'TOKYO_NIGHT',
          'night_mode': 2,
          'pref_theme_dark_amoled_key': true,
        }),
      );
      final settings = ThemeSettingsRepository(store).load();
      expect(settings.theme, AppTheme.lavender);
      expect(settings.darkTheme, AppTheme.tokyoNight);
      expect(settings.nightMode, NightMode.dark);
      expect(settings.amoled, isTrue);
    });

    test('save round-trips and writes MODE_NIGHT_* values', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final repository = ThemeSettingsRepository(store);
      const settings = ThemeSettings(
        theme: AppTheme.lime,
        darkTheme: AppTheme.strawberries,
        nightMode: NightMode.light,
        amoled: true,
      );
      await repository.save(settings);
      final loaded = repository.load();
      expect(
        [loaded.theme, loaded.darkTheme, loaded.nightMode, loaded.amoled],
        [settings.theme, settings.darkTheme, settings.nightMode, settings.amoled],
      );
      expect(store.get(SettingKeys.nightMode), 1);
      expect(store.get(SettingKeys.lightTheme), 'LIME');
      expect(store.get(SettingKeys.darkTheme), 'STRAWBERRIES');
    });

    test('saving unchanged defaults leaves the keys unset, so they stay out of backups', () async {
      final store = SettingsStore(MemorySettingsBackend());
      await ThemeSettingsRepository(store).save(const ThemeSettings());
      expect(store.backupSettings(), isEmpty);
    });

    test('changes fires for theme keys written by a restore, and not for other keys', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final repository = ThemeSettingsRepository(store);
      var fired = 0;
      final subscription = repository.changes.listen((_) => fired++);
      addTearDown(subscription.cancel);
      await store.restoreSettings({'dark_theme': const StringSetting('LIME')});
      await store.set(SettingKeys.libraryLayout, 0);
      await store.set(SettingKeys.nightMode, 2);
      expect(fired, 2);
      expect(repository.load().darkTheme, AppTheme.lime);
    });

    test('night mode raw values match AppCompatDelegate', () {
      expect(NightMode.values.map(ThemeSettingsRepository.nightModeToRaw), [-1, 1, 2]);
      expect(ThemeSettingsRepository.nightModeFromRaw(99), NightMode.system);
    });
  });

  group('providers', () {
    test('themeSettingsRepositoryProvider is null until the store is open, then reads it', () async {
      final store = SettingsStore(MemorySettingsBackend({'light_theme': 'TAKO'}));
      final container = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))]);
      addTearDown(container.dispose);
      expect(container.read(themeSettingsRepositoryProvider)!.load().theme, AppTheme.tako);

      final loading = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(const AsyncLoading())]);
      addTearDown(loading.dispose);
      expect(loading.read(themeSettingsRepositoryProvider), isNull);
    });

    test('boolSettingProvider follows the store and writes to it', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final container = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))]);
      addTearDown(container.dispose);
      final provider = boolSettingProvider(SettingKeys.incognitoMode);
      final seen = <bool>[];
      container.listen(provider, (_, next) => seen.add(next), fireImmediately: true);

      await container.read(provider.notifier).set(true);
      expect(store.get(SettingKeys.incognitoMode), isTrue);
      await store.restoreSettings({}); // Nothing for this key: no change.
      await store.reset(SettingKeys.incognitoMode);
      expect(seen, [false, true, false]);
    });
  });
}

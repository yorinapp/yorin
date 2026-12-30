import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/library/library_settings.dart';
import 'package:yorin/features/settings/settings_keys.dart';

void main() {
  test('Downloaded only forces the library to downloaded titles and saves nothing over the user filter', () async {
    final store = SettingsStore(MemorySettingsBackend());
    final c = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))]);
    addTearDown(c.dispose);
    expect(AppSettingKeys.downloadedOnly.name, 'pref_downloaded_only');
    expect(c.read(librarySettingsProvider).filters.downloaded, 0);

    await store.set(AppSettingKeys.downloadedOnly, true);
    await Future<void>.delayed(Duration.zero);
    final settings = c.read(librarySettingsProvider);
    expect(settings.filters.downloaded, 1);

    // Another filter changing while it is on does not write the forced downloaded value.
    c.read(librarySettingsProvider.notifier).setFilters(settings.filters.copyWith(unread: 1));
    await Future<void>.delayed(Duration.zero);
    expect(store.get(SettingKeys.filterDownloaded), 0);
    expect(store.get(SettingKeys.filterUnread), 1);

    await store.set(AppSettingKeys.downloadedOnly, false);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(librarySettingsProvider).filters.downloaded, 0);
  });
}

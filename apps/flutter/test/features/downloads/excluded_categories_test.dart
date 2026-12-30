import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/download_settings.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/downloads/download_settings_screen.dart';

void main() {
  test('the picker ticks and unticks a category, keeping the names sorted', () {
    expect(RemoveExcludedCategoriesScreen.toggled(const [], 'Keep'), ['Keep']);
    expect(RemoveExcludedCategoriesScreen.toggled(const ['Keep'], 'Archive'), ['Archive', 'Keep']);
    expect(RemoveExcludedCategoriesScreen.toggled(const ['Archive', 'Keep'], 'Keep'), ['Archive']);
    // The default category is the empty name.
    expect(RemoveExcludedCategoriesScreen.toggled(const ['Keep'], ''), ['', 'Keep']);
  });

  test('the setting is kept on this device, by name, and empty by default', () async {
    final store = SettingsStore(MemorySettingsBackend());
    expect(DownloadSettings(store).removeExcludeCategoryNames, isEmpty);
    expect(DownloadKeys.removeExcludeCategoryNames.synced, isFalse);
    await store.set(DownloadKeys.removeExcludeCategoryNames, ['Keep']);
    expect(DownloadSettings(store).removeExcludeCategoryNames, {'Keep'});
  });
}

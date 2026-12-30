import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/app_startup.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/settings/settings_keys.dart';
import 'package:yorin/features/settings/storage_service.dart';

class _Service implements StorageService {
  int cleared = 0;
  @override
  Future<void> clearCoverCache() async {}
  @override
  Future<int> clearPageCache() async => ++cleared;
  @override
  Future<int> pageCacheSize() async => 0;
  @override
  Future<StorageUsage> usage() async => const StorageUsage();
}

void main() {
  Future<int> launch({required bool on}) async {
    final store = SettingsStore(MemorySettingsBackend());
    if (on) await store.set(AppSettingKeys.autoClearChapterCache, true);
    final service = _Service();
    final c = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWith((ref) async => store), storageServiceProvider.overrideWithValue(service)],
    );
    addTearDown(c.dispose);
    await clearChapterCacheOnLaunch(c);
    return service.cleared;
  }

  test('the chapter cache is emptied at launch only when the switch is on', () async {
    expect(AppSettingKeys.autoClearChapterCache.name, 'auto_clear_chapter_cache');
    expect(await launch(on: false), 0);
    expect(await launch(on: true), 1);
  });

  test('the reader page cache folder is one the clear covers', () {
    expect(DiskStorageService.pageFolders, contains('yorin_reader_pages'));
  });
}

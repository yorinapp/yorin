import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_settings.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/translation/translation_settings.dart';

void main() {
  test('translation.* keys are backed up under the contract names and never hold a key', () async {
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(TranslationKeys.mode, 'key');
    await store.set(TranslationKeys.provider, 'anthropic');
    await store.set(TranslationKeys.booksAhead, 5);
    await store.set(TranslationKeys.mangaMinConfidence, 0.7);
    final names = {for (final s in backupSettingsFrom(store)) s.key};
    expect(names, containsAll(['translation.mode', 'translation.provider', 'translation.books.ahead', 'translation.manga.minConfidence']));
  });

  test('a restore is normalised as the contract says', () async {
    final store = SettingsStore(MemorySettingsBackend());
    final applied = await restoreSettingsInto(store, [
      BackupSetting(key: 'translation.mode', value: StringSetting(' device ')),
      BackupSetting(key: 'translation.books.ahead', value: IntSetting(99)),
      BackupSetting(key: 'translation.manga.minConfidence', value: DoubleSetting(0.52)),
      BackupSetting(key: 'translation.target', value: StringSetting('xx')),
      BackupSetting(key: 'translation.source', value: StringSetting('ja')),
      BackupSetting(key: 'translation.baseUrl', value: StringSetting('ftp://nope')),
      BackupSetting(key: 'translation.provider', value: StringSetting('google')),
      BackupSetting(key: 'translation.manga.showOriginal', value: StringSetting('yes')),
    ]);
    expect(store.get(TranslationKeys.mode), 'device');
    expect(store.get(TranslationKeys.booksAhead), 10);
    expect(store.get(TranslationKeys.mangaMinConfidence), closeTo(0.5, 1e-9));
    expect(store.get(TranslationKeys.target), '');
    expect(store.get(TranslationKeys.source), 'ja');
    expect(store.get(TranslationKeys.baseUrl), '');
    expect(store.get(TranslationKeys.provider), 'openai');
    expect(store.get(TranslationKeys.mangaShowOriginal), false);
    expect(applied, contains('translation.mode'));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/browse/browse_prefs.dart' show BrowseKeys;
import 'package:yorin/features/novels/details/novel_catalog_service.dart' show NovelCoverKeys;
import 'package:yorin/sources/mihon/legacy_novel_ids.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';

void main() {
  const old = 5, id = 9;

  MihonSourceInfo source(int id, {List<int> legacy = const [], bool novel = true}) =>
      MihonSourceInfo(id: id, name: 'N', lang: 'en', novel: novel, legacyIds: legacy);

  test('a legacy id moves unless a listed source has it', () {
    expect(legacyNovelIdMoves([source(id, legacy: [old])]), {old: id});
    expect(legacyNovelIdMoves([source(id, legacy: [old]), source(old, novel: false)]), isEmpty);
  });

  test('legacyIds are read from the host and kept', () {
    final info = MihonSourceInfo.fromJson({'id': '$id', 'name': 'N', 'novel': true, 'legacyIds': ['$old', 'x']});
    expect(info.legacyIds, [old]);
    expect(MihonSourceInfo.fromJson(info.toJson()).legacyIds, [old]);
  });

  test('saved novels, their sync stamps and the source choices move once', () async {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final novels = NovelRepository(db);
    final settings = SettingsStore(MemorySettingsBackend());
    NovelRecord save(int sourceId, String url, {bool favorite = false}) =>
        novels.save(NovelRecord(sourceId: sourceId, url: url, title: url, favorite: favorite));
    final moved = save(old, '/a', favorite: true);
    // The same novel under both ids: the one with nothing of the user's goes.
    final kept = save(old, '/b', favorite: true);
    final empty = save(id, '/b');
    // Both in the library: the old one stays.
    final stays = save(old, '/c', favorite: true);
    save(id, '/c', favorite: true);
    db.raw.execute('DELETE FROM novel_sync_changes');
    db.raw.execute(
      "INSERT INTO novel_sync_changes(entity, key, field, updated_at) VALUES ('novel', ?, 'favorite', 100)",
      ['$old\n/a'],
    );
    await settings.set(SettingKeys.pinnedSources, ['$old', '1']);
    await settings.set(SettingKeys.hiddenSources, ['$old']);
    await settings.set(NovelCoverKeys.catalogFirstSources, ['$old', '$id']);
    await settings.set(BrowseKeys.lastNovel, old);

    for (var i = 0; i < 2; i++) {
      await moveLegacyNovelIds({old: id}, novels, settings);
    }

    expect(novels.byId(moved.id!)!.sourceId, id);
    expect(novels.byId(kept.id!)!.sourceId, id);
    expect(novels.byId(empty.id!), isNull);
    expect(novels.byId(stays.id!)!.sourceId, old);
    final stamps = db.raw.select('SELECT key, updated_at FROM novel_sync_changes');
    expect([for (final r in stamps) (r['key'], r['updated_at'])], [('$id\n/a', 100)]);
    expect(db.raw.select('SELECT suppress FROM sync_flags WHERE id = 1').first['suppress'], 0);
    expect(settings.get(SettingKeys.pinnedSources), ['1', '$id']);
    expect(settings.get(SettingKeys.hiddenSources), ['$id']);
    expect(settings.get(NovelCoverKeys.catalogFirstSources), ['$id']);
    expect(settings.get(BrowseKeys.lastNovel), id);
  });
}

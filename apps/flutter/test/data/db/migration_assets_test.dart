import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migration_assets.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

/// The app path: migrations read from the real asset bundle (the pubspec `assets/migrations/` entry).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled migrations load from assets and equal the files on disk', () async {
    final fromAssets = await loadMigrationsFromAssets();
    final fromDisk = loadMigrationsFromDirectory(migrationAssetDir);
    expect(fromAssets.map((m) => m.id), fromDisk.map((m) => m.id));
    for (var i = 0; i < fromDisk.length; i++) {
      expect(fromAssets[i].sql, fromDisk[i].sql, reason: fromDisk[i].id);
    }
  });

  test('a database migrated from the asset bundle reaches the full schema', () async {
    final db = YorinDatabase.openInMemory(await loadMigrationsFromAssets());
    addTearDown(db.close);
    expect(db.applied(), hasLength(loadMigrationsFromDirectory(migrationAssetDir).length));
  });
}

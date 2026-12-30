import 'package:flutter/services.dart';

import 'migrations.dart';

/// The migrations bundled in `assets/migrations/`, in the order `index.txt` lists them.
Future<List<Migration>> loadMigrationsFromAssets([AssetBundle? bundle]) {
  final assets = bundle ?? rootBundle;
  // cache: false, the files are read once at start-up.
  return loadMigrations((name) => assets.loadString('$migrationAssetDir/$name', cache: false));
}

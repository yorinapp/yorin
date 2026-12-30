import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'migration_assets.dart';
import 'providers.dart';
import 'yorin_database.dart';

/// Opens `Application Support/tachiyomi.sqlite` (the file iOS `AppDatabase.onDisk` uses, so it opens in place),
/// applying the bundled migrations. Throws [NewerSchemaException] when a newer app already migrated it.
Future<YorinDatabase> openAppDatabase() async {
  final dir = await getApplicationSupportDirectory();
  await Directory(dir.path).create(recursive: true);
  final migrations = await loadMigrationsFromAssets();
  return YorinDatabase.open(p.join(dir.path, YorinDatabase.fileName), migrations);
}

/// The bootstrap step: the opened database as a [databaseProvider] override.
Future<Override> openAppDatabaseOverride() async => databaseProvider.overrideWithValue(await openAppDatabase());

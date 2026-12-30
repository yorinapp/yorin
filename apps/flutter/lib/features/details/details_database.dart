/// The database the details page and the reader work on: the app's [databaseProvider] when bootstrap opened it;
/// otherwise (widget tests, previews) a private in-memory one with the bundled schema, so screens keep working and
/// nothing leaks between runs.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/migration_assets.dart';
import '../../data/db/migrations.dart';
import '../../data/db/providers.dart';
import '../../data/db/yorin_database.dart';

final appDatabaseProvider = FutureProvider<YorinDatabase>((ref) async {
  final YorinDatabase db;
  try {
    db = ref.watch(databaseProvider);
  } catch (_) {
    final fallback = await _inMemory();
    ref.onDispose(fallback.close);
    return fallback;
  }
  return db;
});

Future<YorinDatabase> _inMemory() async {
  // The files straight from the folder when it is there (a test run from the package root): no asset bundle round
  // trip, so it also completes under a widget test's fake clock.
  try {
    return YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
  } catch (_) {
    return YorinDatabase.openInMemory(await loadMigrationsFromAssets());
  }
}

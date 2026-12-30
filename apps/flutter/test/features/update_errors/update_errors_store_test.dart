import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/update_errors/update_errors_store.dart';
import 'package:yorin/features/update_errors/update_failures.dart';

UpdateFailure failure(UpdateFailureKind kind, int id) => UpdateFailure(
  kind: kind,
  titleId: id,
  title: 'T$id',
  sourceId: 7,
  sourceName: 'Src',
  reason: UpdateFailureReason.network,
);

void main() {
  late YorinDatabase db;
  late SettingsStore store;
  late ProviderContainer container;

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    store = SettingsStore(MemorySettingsBackend());
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(AsyncData(store)),
    ]);
  });

  tearDown(() {
    container.dispose();
    db.close();
  });

  UpdateErrorsNotifier notifier() => container.read(updateErrorsProvider.notifier);

  test('a run replaces its libraries, is kept across a restart and shows the banner until seen', () async {
    notifier()
      ..starting({UpdateFailureKind.manga})
      ..finished({UpdateFailureKind.manga}, [failure(UpdateFailureKind.manga, 1), failure(UpdateFailureKind.manga, 2)]);
    var state = container.read(updateErrorsProvider);
    expect(state.count, 2);
    expect(state.showsBanner, isTrue);

    // A new app: the log is read back from the settings.
    final again = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(AsyncData(store)),
    ]);
    addTearDown(again.dispose);
    expect(again.read(updateErrorsProvider).count, 2);
    expect(again.read(updateErrorsProvider).showsBanner, isTrue);

    notifier().markSeen();
    state = container.read(updateErrorsProvider);
    expect(state.showsBanner, isFalse);

    // The next run of the same library clears the old failures and a media run leaves them alone.
    notifier().finished({UpdateFailureKind.media}, [failure(UpdateFailureKind.media, 3)]);
    expect(container.read(updateErrorsProvider).count, 3);
    expect(container.read(updateErrorsProvider).showsBanner, isTrue);
    notifier().starting({UpdateFailureKind.manga});
    expect(container.read(updateErrorsProvider).failures.map((f) => f.id), ['media-3']);
  });

  test('a category run adds without clearing', () {
    notifier().finished({UpdateFailureKind.novel}, [failure(UpdateFailureKind.novel, 1)]);
    notifier().add([failure(UpdateFailureKind.novel, 2)]);
    expect(container.read(updateErrorsProvider).count, 2);
    notifier().add(const []);
    expect(container.read(updateErrorsProvider).count, 2);
  });

  test('prune drops titles that left the library', () {
    final repo = container.read(mangaRepositoryProvider);
    final kept = repo.save(MangaRecord(source: 1, url: '/a', title: 'A')).id!;
    repo.setFavorite(kept, true);
    final gone = repo.save(MangaRecord(source: 1, url: '/b', title: 'B')).id!;
    notifier().finished({UpdateFailureKind.manga}, [failure(UpdateFailureKind.manga, kept), failure(UpdateFailureKind.manga, gone)]);
    notifier().prune();
    expect(container.read(updateErrorsProvider).failures.map((f) => f.titleId), [kept]);
  });
}

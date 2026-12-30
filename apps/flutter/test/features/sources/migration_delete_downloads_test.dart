// Batch migration's "Delete downloads of the old entries" (iOS BatchMigrationViews): the old entry's downloaded chapters
// are removed through the downloads gateway once it was migrated.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/sources/migration_logic.dart';
import 'package:yorin/sources/manga_source.dart';

class _Gateway implements DownloadsGateway {
  final deleted = <(List<int>, int, String)>[];
  @override
  bool get available => true;
  @override
  Stream<Map<int, ChapterDownloadStatus>> watch(int mangaId) => const Stream.empty();
  @override
  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) {}
  @override
  void delete(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) =>
      deleted.add(([for (final c in chapters) c.id!], manga.id!, sourceName));
  @override
  void cancel(ChapterRecord chapter) {}
  @override
  Future<int?> downloadedPageCount(ChapterRecord chapter, MangaRecord manga) async => null;
}

void main() {
  test('the old entry\'s chapters are deleted through the gateway, named after its source', () {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final old = MangaRepository(db).save(MangaRecord(source: 7, url: '/old', title: 'Old', favorite: true));
    final chapters = ChapterRepository(db).insertAll([
      for (var i = 0; i < 3; i++) ChapterRecord(mangaId: old.id!, url: '/old/$i', name: 'C$i', sourceOrder: i),
    ]);
    final gateway = _Gateway();
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      downloadsGatewayProvider.overrideWithValue(gateway),
      sourceByIdProvider.overrideWith((ref, id) => null),
    ]);
    addTearDown(container.dispose);
    container.read(migrationRunnerProvider).deleteDownloadsOf(old);
    expect(gateway.deleted, hasLength(1));
    expect(gateway.deleted.single.$1, [for (final c in chapters) c.id]);
    expect(gateway.deleted.single.$2, old.id);
  });

  test('an entry that was never stored, or has no chapters, deletes nothing', () {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final empty = MangaRepository(db).save(MangaRecord(source: 7, url: '/empty', title: 'Empty', favorite: true));
    final gateway = _Gateway();
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      downloadsGatewayProvider.overrideWithValue(gateway),
      sourceByIdProvider.overrideWith((ref, id) => null),
    ]);
    addTearDown(container.dispose);
    final runner = container.read(migrationRunnerProvider);
    runner.deleteDownloadsOf(empty);
    runner.deleteDownloadsOf(MangaRecord(source: 7, url: '/x', title: 'X'));
    expect(gateway.deleted, isEmpty);
  });
}

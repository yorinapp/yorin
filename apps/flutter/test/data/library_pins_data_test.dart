// Pinned library titles and media category sections in the data layer (contracts/fixtures/library): the
// repositories, the removal trigger, backup export and restore, and cloud sync rows both ways.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/cloud_database.dart';
import 'package:yorin/data/account/cloud_row.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_export.dart';
import 'package:yorin/data/backup/backup_restore.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/library_pins.dart';

YorinDatabase _open() => YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));

int _manga(YorinDatabase db, String url, {bool favorite = true, int pinnedAt = 0}) {
  db.raw.execute(
    'INSERT INTO mangas (source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags, '
    'date_added, pinned_at) VALUES (1, ?, ?, 1, ?, 1, 0, 0, 0, 1000, ?)',
    [url, url, favorite ? 1 : 0, pinnedAt],
  );
  return db.raw.lastInsertRowId;
}

int _media(YorinDatabase db, String url, {int kind = 0, bool favorite = true, int pinnedAt = 0}) {
  db.raw.execute(
    'INSERT INTO media (kind, source_id, url, title, favorite, date_added, pinned_at) VALUES (?, 5, ?, ?, ?, 1000, ?)',
    [kind, url, url, favorite ? 1 : 0, pinnedAt],
  );
  return db.raw.lastInsertRowId;
}

int _novel(YorinDatabase db, String url, {bool favorite = true, int pinnedAt = 0}) {
  db.raw.execute(
    'INSERT INTO novel (kind, source_id, url, title, favorite, date_added, pinned_at) VALUES (0, 9, ?, ?, ?, 1000, ?)',
    [url, url, favorite ? 1 : 0, pinnedAt],
  );
  return db.raw.lastInsertRowId;
}

int _pin(YorinDatabase db, String table, int id) =>
    db.raw.select('SELECT pinned_at FROM $table WHERE _id = ?', [id]).first['pinned_at'] as int;

void main() {
  late YorinDatabase db;
  setUp(() => db = _open());
  tearDown(() => db.close());

  group('repositories', () {
    test('pin and unpin library titles of every kind; a title outside the library is never pinned', () {
      final manga = MangaRepository(db);
      final media = MediaRepository(db);
      final novels = NovelRepository(db);
      final m1 = _manga(db, '/m/1');
      final m2 = _manga(db, '/m/2', favorite: false);
      final a = _media(db, '/a/1');
      final n = _novel(db, '/n/1');

      manga.setPinned([m1, m2], true, at: 500);
      media.setPinned([a], true, at: 600);
      novels.setPinned([n], true, at: 700);
      expect(_pin(db, 'mangas', m1), 500);
      expect(_pin(db, 'mangas', m2), 0);
      expect(_pin(db, 'media', a), 600);
      expect(_pin(db, 'novel', n), 700);
      expect(manga.library().single.pinnedAt, 500);
      expect(media.library().single.pinnedAt, 600);
      expect(novels.library().single.pinnedAt, 700);

      // Pinning again moves it to the top (a new time); unpinning is 0.
      manga.setPinned([m1], true, at: 900);
      expect(_pin(db, 'mangas', m1), 900);
      manga.setPinned([m1], false);
      expect(_pin(db, 'mangas', m1), 0);
    });

    test('leaving the library clears the pin, and adding it back does not restore it', () {
      final manga = MangaRepository(db);
      final id = _manga(db, '/m/1', pinnedAt: 123);
      manga.setFavorite(id, false);
      expect(_pin(db, 'mangas', id), 0);
      manga.setFavorite(id, true);
      expect(_pin(db, 'mangas', id), 0);
      final a = _media(db, '/a/1', pinnedAt: 5);
      db.raw.execute('UPDATE media SET favorite = 0 WHERE _id = ?', [a]);
      expect(_pin(db, 'media', a), 0);
      final n = _novel(db, '/n/1', pinnedAt: 5);
      db.raw.execute('UPDATE novel SET favorite = 0 WHERE _id = ?', [n]);
      expect(_pin(db, 'novel', n), 0);
    });

    test('media category sections: create in a library, list each library, move, share', () {
      final repo = MediaRepository(db);
      final seasonal = repo.createCategory('Seasonal', section: MediaCategorySection.anime);
      final films = repo.createCategory('Films', section: MediaCategorySection.movies);
      final shared = repo.createCategory('Favourites');
      expect(repo.categoriesIn(MediaCategorySection.anime).map((c) => c.name), ['Seasonal', 'Favourites']);
      expect(repo.categoriesIn(MediaCategorySection.movies).map((c) => c.name), ['Films', 'Favourites']);
      repo.setCategorySection(seasonal.id!, MediaCategorySection.movies);
      repo.setCategorySection(films.id!, null);
      expect(repo.categoriesIn(MediaCategorySection.anime).map((c) => c.name), ['Films', 'Favourites']);
      expect(repo.categoriesIn(MediaCategorySection.movies).map((c) => c.name), ['Seasonal', 'Films', 'Favourites']);
      expect(shared.section, isNull);
    });
  });

  group('backup', () {
    test('export writes pins of favorites and category sections; restore keeps the later pin and fills sections', () {
      final m1 = _manga(db, '/m/1', pinnedAt: 300);
      _manga(db, '/m/2');
      _media(db, '/a/1', pinnedAt: 400);
      _novel(db, '/n/1', pinnedAt: 500);
      MediaRepository(db).createCategory('Seasonal', section: MediaCategorySection.anime);
      MediaRepository(db).createCategory('Shared');

      final backup = BackupExporter(db, appId: ShioriExtras.iosAppId).build();
      expect([for (final m in backup.manga) m.pinnedAt], [300, 0]);
      expect(backup.anime.single.pinnedAt, 400);
      expect(backup.novels.single.pinnedAt, 500);
      expect([for (final c in backup.animeCategories) c.section], ['anime', null]);
      expect(Backup.decode(backup.encode()), backup);

      // Into a database with a later pin on /m/1, an earlier one on the anime, none on the novel, a section on
      // one category and none on the other.
      final other = _open();
      addTearDown(other.close);
      final local = _manga(other, '/m/1', pinnedAt: 900);
      final localAnime = _media(other, '/a/1', pinnedAt: 100);
      final localNovel = _novel(other, '/n/1');
      MediaRepository(other).createCategory('seasonal', section: MediaCategorySection.movies);
      MediaRepository(other).createCategory('Shared');
      BackupRestorer(other).restore(backup);
      expect(_pin(other, 'mangas', local), 900);
      expect(_pin(other, 'media', localAnime), 400);
      expect(_pin(other, 'novel', localNovel), 500);
      final sections = {
        for (final c in MediaRepository(other).categories()) c.name: c.section,
      };
      expect(sections['seasonal'], MediaCategorySection.movies, reason: 'a local section stays');
      expect(sections['Shared'], isNull);
      expect(m1, isNonZero);

      // Into an empty database: new titles take the pins, new categories the sections.
      final fresh = _open();
      addTearDown(fresh.close);
      BackupRestorer(fresh).restore(backup);
      expect(fresh.raw.select('SELECT url, pinned_at FROM mangas ORDER BY url').map((r) => r['pinned_at']), [300, 0]);
      expect(MediaRepository(fresh).categories().map((c) => c.section), [MediaCategorySection.anime, null]);
    });
  });

  group('cloud sync', () {
    Future<YorinDatabase> file() async {
      final dir = await Directory.systemTemp.createTemp('library_pins');
      addTearDown(() => dir.delete(recursive: true));
      final d = YorinDatabase.open('${dir.path}/t.sqlite', loadMigrationsFromDirectory(migrationAssetDir));
      addTearDown(d.close);
      return d;
    }

    CloudRow library(String url, JsonMapLike data, {int at = 1765000000000}) => CloudRow(
      table: CloudTable.library,
      itemKey: 'media:5:$url',
      kind: 'anime',
      data: {'title': url, 'favorite': true, ...data},
      updatedAt: at,
    );

    test('a pulled row carries its pin and a category row its section', () async {
      final d = await file();
      final cloud = CloudDatabase(d);
      await cloud.apply([
        library('/a/1', {'pinned_at': 1700000000000}),
        library('/a/2', {}),
        CloudRow(
          table: CloudTable.categories,
          categoryKey: CloudKeys.category('anime', 'Films'),
          data: {'name': 'Films', 'order': 0.0, 'kind': 'anime', 'section': 'movies'},
          updatedAt: 1765000000000,
        ),
      ], offset: 0);
      expect(d.raw.select('SELECT url, pinned_at FROM media ORDER BY url').map((r) => r['pinned_at']), [1700000000000, 0]);
      expect(d.raw.select('SELECT section FROM media_category').single['section'], 'movies');

      // A later row without the field keeps the local pin; one with 0 unpins.
      await cloud.apply([library('/a/1', {}, at: 1765000001000)], offset: 0);
      expect(d.raw.select("SELECT pinned_at FROM media WHERE url = '/a/1'").single['pinned_at'], 1700000000000);
      await cloud.apply([library('/a/1', {'pinned_at': 0}, at: 1765000002000)], offset: 0);
      expect(d.raw.select("SELECT pinned_at FROM media WHERE url = '/a/1'").single['pinned_at'], 0);
    });

    test('local rows write pinned_at (0 when unpinned) and a media category its section', () async {
      final d = await file();
      final id = _media(d, '/a/1');
      MediaRepository(d).setPinned([id], true, at: 1700000000000);
      MediaRepository(d).createCategory('Films', section: MediaCategorySection.movies);
      MediaRepository(d).createCategory('Shared');
      _manga(d, '/m/1');
      final rows = await CloudDatabase(d).allRows();
      final media = rows.firstWhere((r) => r.table == CloudTable.library && r.itemKey.startsWith('media:'));
      expect(media.data['pinned_at'], 1700000000000);
      final manga = rows.firstWhere((r) => r.table == CloudTable.library && r.itemKey.startsWith('manga:'));
      expect(manga.data['pinned_at'], 0);
      final sections = {
        for (final r in rows.where((r) => r.table == CloudTable.categories && r.data['kind'] == 'anime'))
          r.data['name']: r.data['section'],
      };
      expect(sections, {'Films': 'movies', 'Shared': ''});
    });
  });
}

typedef JsonMapLike = Map<String, Object?>;

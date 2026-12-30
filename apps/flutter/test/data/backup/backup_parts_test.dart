// Android's Create backup / Restore backup options: what a backup holds and what a restore applies.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_export.dart';
import 'package:yorin/data/backup/backup_parts.dart';
import 'package:yorin/data/backup/backup_restore.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';

void main() {
  late YorinDatabase db;
  late int inLibrary;
  late int readOutside;
  late int unreadOutside;

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    final mangas = MangaRepository(db);
    inLibrary = mangas.save(const MangaRecord(source: 1, url: '/a', title: 'A', favorite: true)).id!;
    readOutside = mangas.save(const MangaRecord(source: 1, url: '/b', title: 'B')).id!;
    unreadOutside = mangas.save(const MangaRecord(source: 1, url: '/c', title: 'C')).id!;
    ChapterRepository(db).insertAll([
      ChapterRecord(mangaId: inLibrary, url: '/a/1', name: 'One', read: true),
      ChapterRecord(mangaId: readOutside, url: '/b/1', name: 'One', read: true),
      ChapterRecord(mangaId: unreadOutside, url: '/c/1', name: 'One'),
    ]);
    db.raw.execute("INSERT INTO categories (name, sort, flags, manga_order) VALUES ('Reading', 0, 0, '')");
    final category = db.raw.select('SELECT _id FROM categories').first['_id'] as int;
    db.raw.execute('INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)', [inLibrary, category]);
    db.raw.execute(
      'INSERT INTO manga_sync (manga_id, sync_id, library_id, remote_id, remote_url, title, last_chapter_read, '
      'total_chapters, score, status, start_date, finish_date) VALUES (?, 1, 1, 1, ?, ?, 1, 2, 0, 1, 0, 0)',
      [inLibrary, '/t', 'T'],
    );
    final chapter = db.raw.select('SELECT _id FROM chapters WHERE manga_id = ?', [inLibrary]).first['_id'] as int;
    db.raw.execute(
      'INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, 5, 6)',
      [chapter],
    );
  });
  tearDown(() => db.close());

  Backup build(BackupParts? parts, {List<BackupSetting> settings = const [], List<BackupMangaSourceRepo> repos = const []}) =>
      BackupExporter(db, appId: ShioriExtras.androidAppId).build(
        BackupExportOptions(parts: parts, settings: settings, mangaRepos: repos, queue: [BackupQueueEntry(source: 1, url: '/a', dailyCount: 1)]),
      );

  final setting = BackupSetting(key: 'night_mode', value: IntSetting(2));
  final repo = BackupMangaSourceRepo(url: 'https://example.org/index.json', kind: BackupMangaSourceRepo.kindYorinJs);

  test('no parts is the library as before; the defaults add the read entries outside it', () {
    final plain = build(null);
    expect(plain.manga.map((m) => m.url), ['/a']);
    final all = build(const BackupParts());
    expect(all.manga.map((m) => m.url), ['/a', '/b']);
    expect(all.manga.first.chapters, hasLength(1));
    expect(all.manga.first.tracking, hasLength(1));
    expect(all.manga.first.history, hasLength(1));
    expect(all.categories.map((c) => c.name), ['Reading']);
    expect(all.manga.first.categories, [0]);
    expect(readOutside, isNot(unreadOutside));
  });

  test('chapters, tracking, history and categories each leave their part out', () {
    final lean = build(const BackupParts(chapters: false, tracking: false, history: false, categories: false, readEntries: false));
    final m = lean.manga.single;
    expect(m.chapters, isEmpty);
    expect(m.tracking, isEmpty);
    expect(m.history, isEmpty);
    expect(m.categories, isEmpty);
    expect(lean.categories, isEmpty);
    // What was not switched off stays: the entry itself and its queue place.
    expect(m.title, 'A');
    expect(lean.queue, hasLength(1));
  });

  test('library entries off leaves out the series and their queue; settings and stores follow their switches', () {
    final noEntries = build(const BackupParts(libraryEntries: false), settings: [setting], repos: [repo]);
    expect(noEntries.manga, isEmpty);
    expect(noEntries.queue, isEmpty);
    expect(noEntries.extras!.settings, hasLength(1));
    expect(noEntries.extras!.mangaRepos, hasLength(1));

    final noSettings = build(const BackupParts(appSettings: false, extensionStores: false), settings: [setting], repos: [repo]);
    expect(noSettings.extras?.settings ?? const [], isEmpty);
    expect(noSettings.extras?.mangaRepos ?? const [], isEmpty);
    expect(noSettings.manga, isNotEmpty);
  });

  test('canCreate and canRestore need something to make or bring back', () {
    expect(const BackupParts().canCreate, isTrue);
    expect(
      const BackupParts(libraryEntries: false, novels: false, categories: false, appSettings: false, extensionStores: false, sourceSettings: false).canCreate,
      isFalse,
    );
    expect(const RestoreParts().canRestore, isTrue);
    expect(
      const RestoreParts(libraryEntries: false, novels: false, categories: false, appSettings: false, extensionStores: false, sourceSettings: false).canRestore,
      isFalse,
    );
  });

  test('a restore applies only the chosen parts of a backup', () {
    final backup = build(const BackupParts(), settings: [setting], repos: [repo]);
    final onlySettings = restrictedTo(
      backup,
      const RestoreParts(libraryEntries: false, categories: false, extensionStores: false, sourceSettings: false, media: false, novels: false),
    );
    expect(onlySettings.manga, isEmpty);
    expect(onlySettings.categories, isEmpty);
    expect(onlySettings.queue, isEmpty);
    expect(onlySettings.extras!.settings, hasLength(1));
    expect(onlySettings.extras!.mangaRepos, isEmpty);

    final everything = restrictedTo(backup, const RestoreParts());
    expect(everything.manga, hasLength(backup.manga.length));
    expect(everything.extras!.mangaRepos, hasLength(1));
  });

  test('restoring without categories brings the series and their chapters but no category', () {
    final backup = build(const BackupParts());
    final other = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(other.close);
    final result = BackupRestorer(other).restore(restrictedTo(backup, const RestoreParts(categories: false)));
    expect(result.errors, isEmpty);
    expect(MangaRepository(other).favorites().map((m) => m.url), ['/a']);
    expect(other.raw.select('SELECT 1 FROM categories'), isEmpty);
    expect(other.raw.select('SELECT 1 FROM mangas_categories'), isEmpty);
    expect(other.raw.select('SELECT 1 FROM chapters'), isNotEmpty);
  });
}

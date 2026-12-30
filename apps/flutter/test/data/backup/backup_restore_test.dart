// Export from and restore into the iOS schema (in memory): what a backup carries, the merge rules of iOS
// `AppDatabase.restore` / `restoreMedia` / `restoreNovels`, and a round trip through the golden fixtures.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup.dart';
import 'package:yorin/data/backup/backup_codec.dart';
import 'package:yorin/data/backup/backup_export.dart';
import 'package:yorin/data/backup/backup_restore.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/yorin_database.dart';

import 'fixture_support.dart';

YorinDatabase _open() =>
    YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));

int _insertManga(
  YorinDatabase db, {
  required String url,
  String title = 'T',
  bool favorite = true,
  bool initialized = true,
  int dateAdded = 1000,
  String? filtered,
  int source = 1,
}) {
  db.raw.execute(
    'INSERT INTO mangas (source, url, title, status, favorite, initialized, viewer, hideTitle, chapter_flags, '
    "date_added, filtered_scanlators, description, genre) VALUES (?, ?, ?, 1, ?, ?, 0, 0, 0, ?, ?, 'desc', "
    "'Action, Drama')",
    [
      source,
      url,
      title,
      favorite ? 1 : 0,
      initialized ? 1 : 0,
      dateAdded,
      filtered,
    ],
  );
  return db.raw.lastInsertRowId;
}

int _insertChapter(
  YorinDatabase db,
  int mangaId,
  String url, {
  bool read = false,
  bool bookmark = false,
  int lastPage = 0,
  int dateFetch = 500,
}) {
  db.raw.execute(
    'INSERT INTO chapters (manga_id, url, name, read, bookmark, last_page_read, pages_left, chapter_number, '
    'source_order, date_fetch, date_upload) VALUES (?, ?, ?, ?, ?, ?, 0, 1.5, 0, ?, 0)',
    [
      mangaId,
      url,
      'Ch $url',
      read ? 1 : 0,
      bookmark ? 1 : 0,
      lastPage,
      dateFetch,
    ],
  );
  return db.raw.lastInsertRowId;
}

const _appId = ShioriExtras.iosAppId;

void main() {
  late YorinDatabase db;
  setUp(() => db = _open());
  tearDown(() => db.close());

  group('export', () {
    test('the library manga with chapters, categories, tracks and history', () {
      db.raw.execute(
        "INSERT INTO categories (name, sort, flags, manga_order) VALUES ('Reading', 0, 0, '')",
      );
      final categoryId = db.raw.lastInsertRowId;
      db.raw.execute(
        "INSERT INTO sources (_id, name, lang) VALUES (1, 'Stored name', 'en')",
      );
      final mangaId = _insertManga(db, url: '/m/1', filtered: '[b][a]');
      _insertManga(db, url: '/m/2', favorite: false);
      final chapterId = _insertChapter(db, mangaId, '/c/1', read: true);
      db.raw.execute(
        'INSERT INTO mangas_categories (manga_id, category_id) VALUES (?, ?)',
        [mangaId, categoryId],
      );
      db.raw.execute(
        'INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, 77, 88)',
        [chapterId],
      );
      db.raw.execute(
        'INSERT INTO manga_sync (manga_id, sync_id, remote_id, library_id, title, last_chapter_read, '
        "total_chapters, status, score, remote_url, start_date, finish_date) VALUES (?, 2, 9, NULL, 'x', 3, 10, "
        "1, 7.5, 'https://t', 0, 0)",
        [mangaId],
      );

      final backup = BackupExporter(
        db,
        appId: _appId,
      ).build(const BackupExportOptions(sourceNames: {1: 'Installed name'}));
      expect(backup.manga, hasLength(1));
      final m = backup.manga.single;
      expect(m.url, '/m/1');
      expect(m.genre, ['Action', 'Drama']);
      expect(m.excludedScanlators, ['a', 'b']);
      expect(m.categories, [0]);
      expect(m.chapters.single.read, isTrue);
      expect(m.chapters.single.chapterNumber, 1.5);
      expect(m.history.single.lastRead, 77);
      expect(m.history.single.readDuration, 88);
      expect(m.tracking.single.syncId, 2);
      expect(m.tracking.single.score, 7.5);
      expect(m.tracking.single.libraryId, 0);
      expect(backup.categories.single.name, 'Reading');
      expect(backup.sources.single.name, 'Installed name');
      // Nothing for the extras: no add-ons, repos or settings.
      expect(backup.extras, isNull);
      expect(backup.extensionRepos, isEmpty);
      expect(backup.cloudStreamRepos, isEmpty);
    });

    test('extras carry the app id, queue and manga repos', () {
      db.raw.execute(
        "INSERT INTO stremio_addon (transport_url, manifest_json, position, enabled, added_at) VALUES ('https://a/manifest.json', '{}', 0, 1, 5)",
      );
      final backup = BackupExporter(db, appId: _appId).build(
        BackupExportOptions(
          queue: [BackupQueueEntry(source: 1, url: '/m/1', dailyCount: 2)],
          mangaRepos: [
            BackupMangaSourceRepo(
              url: 'https://example.org/index.json',
              kind: BackupMangaSourceRepo.kindYorinJs,
            ),
          ],
          settings: [BackupSetting(key: 'night_mode', value: IntSetting(2))],
        ),
      );
      expect(backup.extras!.appId, _appId);
      expect(
        backup.extras!.stremioAddons.single.transportUrl,
        'https://a/manifest.json',
      );
      expect(backup.extras!.mangaRepos, hasLength(1));
      expect(backup.extras!.settings, hasLength(1));
      expect(backup.queue.single.dailyCount, 2);
    });

    test('media episodes without state are left out unless asked for', () {
      db.raw.execute(
        "INSERT INTO media (kind, source_id, url, title, favorite) VALUES (1, 5, '/a', 'Anime', 1)",
      );
      final mediaId = db.raw.lastInsertRowId;
      db.raw.execute(
        "INSERT INTO media_episode (media_id, url, name, source_order, seen) VALUES (?, '/e/1', 'E1', 0, 1), "
        "(?, '/e/2', 'E2', 1, 0)",
        [mediaId, mediaId],
      );
      final lean = BackupExporter(db, appId: _appId).build();
      expect(lean.anime.single.episodes.map((e) => e.url), ['/e/1']);
      expect(lean.anime.single.id, mediaId);
      expect(lean.animeSources.single.sourceId, 5);
      final full = BackupExporter(
        db,
        appId: _appId,
      ).build(const BackupExportOptions(fullEpisodeLists: true));
      expect(full.anime.single.episodes, hasLength(2));
    });

    test(
      'novels: local covers never travel and only chapters with state go in',
      () {
        db.raw.execute(
          "INSERT INTO novel (source_id, url, title, cover_url, favorite, author) VALUES (3, '/n', 'Novel', "
          "'/var/cover.jpg', 1, '')",
        );
        final novelId = db.raw.lastInsertRowId;
        db.raw.execute(
          "INSERT INTO novel_chapter (novel_id, url, name, volume, read) VALUES (?, '/c1', 'C1', 2, 1), "
          "(?, '/c2', 'C2', -1, 0)",
          [novelId, novelId],
        );
        final backup = BackupExporter(db, appId: _appId).build();
        final n = backup.novels.single;
        expect(n.coverUrl, isNull);
        expect(n.author, isNull);
        expect(n.chapters.single.url, '/c1');
        expect(n.chapters.single.volume, '2');
        final without = BackupExporter(
          db,
          appId: _appId,
        ).build(const BackupExportOptions(includeNovels: false));
        expect(without.novels, isEmpty);
      },
    );
  });

  group('restore', () {
    BackupManga entry({
      String url = '/m/1',
      List<BackupChapter> chapters = const [],
      List<int> categories = const [],
      List<BackupHistory> history = const [],
      bool favorite = true,
      int dateAdded = 0,
      List<String> excluded = const [],
    }) => BackupManga(
      source: 1,
      url: url,
      title: 'Backup title',
      description: 'From backup',
      genre: const ['A', 'B'],
      chapters: chapters,
      categories: categories,
      history: history,
      favorite: favorite,
      dateAdded: dateAdded,
      excludedScanlators: excluded,
    );

    test('a new manga with its chapters, categories and history', () {
      final result = BackupRestorer(db).restore(
        Backup(
          manga: [
            entry(
              chapters: [
                BackupChapter(url: '/c/1', name: 'One', read: true),
                BackupChapter(url: '/c/2', name: 'Two', dateFetch: 42),
              ],
              categories: [7],
              history: [
                BackupHistory(url: '/c/1', lastRead: 100, readDuration: 5),
              ],
            ),
          ],
          categories: [BackupCategory(name: 'Reading', order: 7)],
          sources: [BackupSource(name: 'Source', sourceId: 1)],
        ),
        now: 999,
      );
      expect(result.mangaRestored, 1);
      expect(result.chaptersAdded, 2);
      expect(result.categoriesCreated, 1);
      expect(result.sources, {1: 'Source'});
      expect(result.errors, isEmpty);
      final fetch = db.raw.select(
        'SELECT url, date_fetch FROM chapters ORDER BY url',
      );
      expect(fetch.map((r) => r['date_fetch']), [999, 42]);
      expect(
        db.raw.select('SELECT name FROM sources').single['name'],
        'Source',
      );
      expect(db.raw.select('SELECT * FROM mangas_categories'), hasLength(1));
      expect(
        db.raw
            .select('SELECT history_last_read FROM history')
            .single['history_last_read'],
        100,
      );
      expect(db.raw.select('SELECT genre FROM mangas').single['genre'], 'A, B');
    });

    test('merges with what is there and adds nothing on a second run', () {
      db.raw.execute(
        "INSERT INTO categories (name, sort, flags, manga_order) VALUES ('READING', 3, 0, '')",
      );
      final mangaId = _insertManga(
        db,
        url: '/m/1',
        title: 'Local title',
        favorite: false,
        filtered: '[x]',
      );
      final chapterId = _insertChapter(
        db,
        mangaId,
        '/c/1',
        lastPage: 4,
        dateFetch: 2000,
      );
      db.raw.execute(
        'INSERT INTO history (history_chapter_id, history_last_read, history_time_read) VALUES (?, 500, 1)',
        [chapterId],
      );
      final backup = Backup(
        manga: [
          entry(
            chapters: [
              BackupChapter(
                url: '/c/1',
                name: 'One',
                bookmark: true,
                lastPageRead: 9,
                pagesLeft: 1,
                dateFetch: 1,
              ),
            ],
            categories: [0],
            history: [
              BackupHistory(url: '/c/1', lastRead: 100, readDuration: 50),
            ],
            excluded: ['y'],
          ),
        ],
        categories: [BackupCategory(name: 'reading', order: 0)],
      );
      final first = BackupRestorer(db).restore(backup, now: 1);
      expect(first.categoriesCreated, 0);
      expect(first.chaptersAdded, 0);
      final manga = db.raw.select('SELECT * FROM mangas').single;
      // Initialized: the local details stay.
      expect(manga['title'], 'Local title');
      expect(manga['favorite'], 1);
      expect(manga['filtered_scanlators'], '[x][y]');
      final chapter = db.raw.select('SELECT * FROM chapters').single;
      expect(chapter['bookmark'], 1);
      expect(chapter['last_page_read'], 9);
      // Fetched after the manga was added: keeps its own fetch time.
      expect(chapter['date_fetch'], 2000);
      final history = db.raw.select('SELECT * FROM history').single;
      expect(history['history_last_read'], 500);
      expect(history['history_time_read'], 50);
      expect(db.raw.select('SELECT * FROM mangas_categories'), hasLength(1));

      final second = BackupRestorer(db).restore(backup, now: 1);
      expect(second.chaptersAdded, 0);
      expect(second.categoriesCreated, 0);
      expect(db.raw.select('SELECT * FROM mangas_categories'), hasLength(1));
      expect(db.raw.select('SELECT * FROM chapters'), hasLength(1));
    });

    test(
      'a read chapter keeps its page; an uninitialized manga takes the details',
      () {
        final mangaId = _insertManga(db, url: '/m/1', initialized: false);
        _insertChapter(db, mangaId, '/c/1', read: true, lastPage: 2);
        BackupRestorer(db).restore(
          Backup(
            manga: [
              entry(
                chapters: [
                  BackupChapter(url: '/c/1', name: 'One', lastPageRead: 9),
                ],
              ),
            ],
          ),
        );
        expect(
          db.raw
              .select('SELECT last_page_read FROM chapters')
              .single['last_page_read'],
          2,
        );
        final manga = db.raw
            .select('SELECT title, initialized FROM mangas')
            .single;
        expect(manga['title'], 'Backup title');
        expect(manga['initialized'], 1);
      },
    );

    test('tracks replace per tracker', () {
      final track = BackupTracking(syncId: 1, mediaId: 5, title: 'a', score: 3);
      final b = Backup(
        manga: [
          BackupManga(source: 1, url: '/m', tracking: [track]),
        ],
      );
      final restorer = BackupRestorer(db)..restore(b);
      restorer.restore(
        Backup(
          manga: [
            BackupManga(
              source: 1,
              url: '/m',
              tracking: [BackupTracking(syncId: 1, mediaId: 6, title: 'b')],
            ),
          ],
        ),
      );
      final rows = db.raw.select(
        'SELECT remote_id, library_id FROM manga_sync',
      );
      expect(rows.single['remote_id'], 6);
      expect(rows.single['library_id'], isNull);
    });

    test('media: seasons link to local ids, add-ons and repos are a union, settings come back', () {
      db.raw.execute(
        "INSERT INTO stremio_addon (transport_url, manifest_json, position, enabled, added_at) VALUES ('https://a', 'mine', 0, 0, 1)",
      );
      final result = BackupRestorer(db).restore(
        Backup(
          anime: [
            BackupAnime(
              source: 5,
              url: '/show',
              title: 'Show',
              id: 100,
              kind: 1,
            ),
            BackupAnime(
              source: 5,
              url: '/show/s2',
              title: 'Season 2',
              id: 101,
              parentId: 100,
              kind: 9,
              episodes: [BackupEpisode(url: '/e', name: 'E', seen: true)],
              history: [
                BackupHistory(url: '/e', lastRead: 10, readDuration: 20),
              ],
              externalIds: [
                BackupExternalId(provider: 'tmdb', value: '1'),
                BackupExternalId(provider: 'tmdb', value: '2'),
              ],
            ),
          ],
          animeCategories: [BackupCategory(name: 'Watching', order: 0)],
          extras: ShioriExtras(
            appId: ShioriExtras.androidAppId,
            stremioAddons: [
              BackupStremioAddon(
                transportUrl: 'https://a',
                manifestJson: 'theirs',
              ),
              BackupStremioAddon(transportUrl: 'https://b'),
            ],
            mediaSourceRepos: [
              BackupMediaSourceRepo(url: 'https://r', kind: ''),
            ],
            settings: [
              BackupSetting(key: 'watching.x', value: BoolSetting(true)),
            ],
          ),
        ),
        now: 7,
      );
      expect(result.mediaRestored, 2);
      expect(result.episodesAdded, 1);
      expect(result.mediaCategoriesCreated, 1);
      expect(result.stremioAddonsAdded, 1);
      expect(result.mediaReposAdded, 1);
      expect(result.settings.single.key, 'watching.x');
      final rows = db.raw.select(
        'SELECT _id, url, parent_id, kind FROM media ORDER BY _id',
      );
      expect(rows[1]['parent_id'], rows[0]['_id']);
      expect(rows[1]['kind'], 3);
      expect(
        db.raw
            .select(
              "SELECT manifest_json FROM stremio_addon WHERE transport_url = 'https://a'",
            )
            .single['manifest_json'],
        'mine',
      );
      expect(
        db.raw.select('SELECT kind FROM media_source_repo').single['kind'],
        'shiori',
      );
      expect(
        db.raw.select('SELECT value FROM media_external_id').single['value'],
        '2',
      );
      expect(
        db.raw
            .select('SELECT watch_duration_ms FROM media_history')
            .single['watch_duration_ms'],
        20,
      );
    });

    test('novels: locator from the later read, annotations merge, repos are a union', () {
      final novel = BackupNovel(
        source: 3,
        url: 'sha256:abc',
        title: 'Book',
        kind: 2,
        chapters: [
          BackupNovelChapter(
            url: '/c1',
            name: 'C1',
            locator: 'L1',
            progress: 0.5,
            lastRead: 10,
            volume: 'Vol. 2',
          ),
        ],
        annotations: [
          BackupNovelAnnotation(
            chapterUrl: '/c1',
            locator: 'x',
            kind: 1,
            color: 2,
            text: 'hi',
            updatedAt: 5,
            createdAt: 5,
          ),
          BackupNovelAnnotation(chapterUrl: '/c1', locator: 'y', kind: 7),
        ],
      );
      final backup = Backup(
        novels: [novel],
        extras: ShioriExtras(
          appId: _appId,
          novelRepos: [
            BackupNovelSourceRepo(url: 'https://plugins', name: 'P'),
          ],
        ),
      );
      final first = BackupRestorer(db).restore(backup);
      expect(first.novelsRestored, 1);
      expect(first.novelChaptersAdded, 1);
      expect(first.novelReposAdded, 1);
      final row = db.raw.select('SELECT file_sha256, kind FROM novel').single;
      expect(row['file_sha256'], 'abc');
      expect(
        db.raw.select('SELECT volume FROM novel_chapter').single['volume'],
        2.0,
      );
      expect(db.raw.select('SELECT * FROM novel_annotation'), hasLength(1));

      // A local read that is newer keeps its own locator.
      db.raw.execute(
        "UPDATE novel_chapter SET locator = 'mine', last_read = 50",
      );
      final second = BackupRestorer(db).restore(backup);
      expect(second.novelChaptersAdded, 0);
      expect(second.novelReposAdded, 0);
      expect(
        db.raw.select('SELECT locator FROM novel_chapter').single['locator'],
        'mine',
      );

      final skipped = BackupRestorer(db).restore(
        Backup(novels: [BackupNovel(source: 9, url: '/other')]),
        includeNovels: false,
      );
      expect(skipped.novelsRestored, 0);
      expect(db.raw.select('SELECT * FROM novel'), hasLength(1));
    });

    test(
      'hands the queue, manga repos and CloudStream repos back to the app',
      () {
        final result = BackupRestorer(db).restore(
          Backup(
            queue: [BackupQueueEntry(source: 1, url: '/m')],
            cloudStreamRepos: [BackupCloudStreamRepo(url: 'https://cs')],
            extras: ShioriExtras(
              appId: _appId,
              mangaRepos: [
                BackupMangaSourceRepo(url: 'https://r', kind: 'yorin-js'),
              ],
            ),
          ),
        );
        expect(result.queue, hasLength(1));
        expect(result.mangaRepos, hasLength(1));
        expect(result.cloudStreamRepos, hasLength(1));
      },
    );
  });

  group('fixtures round trip', () {
    for (final name in [
      'media_compat_small',
      'manga_repos_small',
      'novels_small',
    ]) {
      test(
        '$name restores into an empty database and exports the same library',
        () {
          final codec = const BackupCodec(appId: _appId);
          final original = codec.decode(fixtureFile('$name.tachibk'));
          final result = BackupRestorer(db).restore(original, now: 1);
          expect(result.errors, isEmpty);

          final exported = BackupExporter(db, appId: _appId).build(
            BackupExportOptions(
              fullEpisodeLists: true,
              fullChapterLists: true,
              mangaRepos: original.extras?.mangaRepos ?? const [],
            ),
          );
          final libraryUrls = {
            for (final m in original.manga)
              if (m.favorite) '${m.source}|${m.url}',
          };
          expect({
            for (final m in exported.manga) '${m.source}|${m.url}',
          }, libraryUrls);
          for (final m in exported.manga) {
            final before = original.manga.firstWhere(
              (o) => o.source == m.source && o.url == m.url,
            );
            expect(
              {for (final c in m.chapters) c.url: (c.read, c.bookmark)},
              {for (final c in before.chapters) c.url: (c.read, c.bookmark)},
            );
            expect(m.history.length, before.history.length);
            expect(m.tracking.length, before.tracking.length);
          }
          expect(
            {for (final a in exported.anime) '${a.source}|${a.url}'},
            {
              for (final a in original.anime)
                if (a.favorite) '${a.source}|${a.url}',
            },
          );
          expect(
            {for (final n in exported.novels) '${n.source}|${n.url}'},
            {
              for (final n in original.novels)
                if (n.favorite) '${n.source}|${n.url}',
            },
          );

          // A second restore of the same file adds nothing.
          final again = BackupRestorer(db).restore(original, now: 1);
          expect(again.chaptersAdded, 0);
          expect(again.episodesAdded, 0);
          expect(again.novelChaptersAdded, 0);
          expect(again.categoriesCreated, 0);
          expect(again.mediaCategoriesCreated, 0);
          expect(again.novelCategoriesCreated, 0);
        },
      );
    }
  });
}

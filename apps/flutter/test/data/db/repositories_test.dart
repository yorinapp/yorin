import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/category_repository.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';

/// A sample database built as iOS would: the shipped migrations, then rows inserted with GRDB's column values.
void main() {
  late YorinDatabase db;
  late MangaRepository mangas;
  late ChapterRepository chapters;
  late CategoryRepository categories;
  late HistoryRepository history;

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    mangas = MangaRepository(db);
    chapters = ChapterRepository(db);
    categories = CategoryRepository(db);
    history = HistoryRepository(db);
  });
  tearDown(() => db.close());

  MangaRecord addManga(String title, {bool favorite = true, int dateAdded = 1000, String? filtered}) {
    final m = mangas.save(MangaRecord(
      source: 1,
      url: '/m/$title',
      title: title,
      favorite: favorite,
      dateAdded: dateAdded,
      filteredScanlators: filtered,
    ));
    return m;
  }

  List<ChapterRecord> addChapters(MangaRecord m, int count, {int fetch = 2000, String? scanlator}) =>
      chapters.insertAll([
        for (var i = 0; i < count; i++)
          ChapterRecord(
            mangaId: m.id!,
            url: '${m.url}/c$i',
            name: 'Chapter ${count - i}',
            chapterNumber: (count - i).toDouble(),
            sourceOrder: i,
            dateFetch: fetch + i,
            scanlator: scanlator,
          ),
      ]);

  group('mangas', () {
    test('save inserts then updates; byId and byUrl find it', () {
      final m = addManga('Frieren', favorite: false);
      expect(m.id, isNotNull);
      mangas.save(m.copyWith(title: 'Frieren: Beyond'));
      expect(mangas.byId(m.id!)!.title, 'Frieren: Beyond');
      expect(mangas.byUrl('/m/Frieren', 1)!.id, m.id);
      expect(mangas.byUrl('/m/Frieren', 2), isNull);
    });

    test('networkToLocal inserts once and fills a missing thumbnail only outside the library', () {
      const listing = SourceManga(url: '/x', title: 'X', genres: ['Action', 'Drama']);
      final first = mangas.networkToLocal(listing, 5);
      expect(first.genre, 'Action, Drama');
      expect(first.sourceManga.genres, ['Action', 'Drama']);
      final again = mangas.networkToLocal(
        const SourceManga(url: '/x', title: 'Renamed', thumbnailUrl: 'https://t'),
        5,
      );
      expect(again.id, first.id);
      expect(again.title, 'X');
      expect(again.thumbnailUrl, 'https://t');
    });

    test('setFavorite stamps date_added, replaces categories and clears them on removal', () {
      final m = addManga('A', favorite: false, dateAdded: 0);
      final reading = categories.create('Reading');
      mangas.setFavorite(m.id!, true, categories: [CategoryRecord.defaultId, reading.id!], now: 4242);
      expect(mangas.byId(m.id!)!.dateAdded, 4242);
      expect(categories.categoryIdsOf(m.id!), [reading.id]);
      mangas.setFavorite(m.id!, false);
      expect(mangas.byId(m.id!)!.favorite, isFalse);
      expect(categories.categoryIdsOf(m.id!), isEmpty);
    });

    test('library: favourites by title with counts, hidden scanlators out of unread, categories', () {
      final b = addManga('beta', filtered: '[Bad]');
      final a = addManga('Alpha');
      addManga('Not in library', favorite: false);
      final aChapters = addChapters(a, 3);
      addChapters(b, 2);
      chapters.insertAll([
        ChapterRecord(mangaId: b.id!, url: '/m/beta/bad', name: 'Bad', scanlator: 'Bad', dateFetch: 9000),
      ]);
      chapters.setRead([aChapters[2].id!], true);
      chapters.setBookmark([aChapters[0].id!], true);
      history.recordRead(aChapters[2].id!, at: 7000);
      final cat = categories.create('Fav');
      categories.setCategories([a.id!], [cat.id!]);

      final lib = mangas.library();
      expect(lib.map((l) => l.manga.title), ['Alpha', 'beta']);
      final alpha = lib.first;
      expect((alpha.unread, alpha.read, alpha.bookmarks, alpha.totalChapters), (2, 1, 1, 3));
      expect(alpha.lastRead, 7000);
      expect(alpha.latestFetch, 2002);
      expect(alpha.categoryIds, [cat.id]);
      final beta = lib.last;
      expect((beta.unread, beta.totalChapters, beta.latestFetch), (2, 3, 9000));
      expect(beta.categoryIds, isEmpty);
    });

    test('watchLibrary emits now and after a write', () async {
      final events = <int>[];
      final sub = mangas.watchLibrary().listen((l) => events.add(l.length));
      await pumpEventQueue();
      addManga('One');
      await pumpEventQueue();
      await sub.cancel();
      expect(events, [0, 1]);
    });
  });

  group('categories', () {
    test('create, rename, reorder, sort codes, delete cascades links', () {
      final a = categories.create('A');
      final b = categories.create('B');
      expect((a.order, b.order), (0, 1));
      expect(a.syncUuid, hasLength(32));
      categories.rename(a.id!, 'AA');
      categories.reorder([b.id!, a.id!]);
      expect(categories.all().map((c) => c.name), ['B', 'AA']);

      categories.setSort(a.id!, 'c');
      categories.setSort(b.id!, '5/3/1');
      categories.clearSorts();
      expect(categories.all().map((c) => c.mangaOrder), ['5/3/1', '']);

      final m = addManga('M');
      categories.setCategories([m.id!], [a.id!, b.id!]);
      categories.delete(a.id!);
      expect(categories.categoryIdsOf(m.id!), [b.id]);
    });
  });

  group('chapters', () {
    test('source order, many manga, read/unread resets progress, finishes logged once', () {
      final m = addManga('M');
      final n = addManga('N');
      final cs = addChapters(m, 3);
      addChapters(n, 1);
      expect(chapters.chaptersOf(m.id!).map((c) => c.sourceOrder), [0, 1, 2]);
      expect(chapters.chaptersOfMany([m.id!, n.id!]).map((k, v) => MapEntry(k, v.length)), {m.id: 3, n.id: 1});
      expect(chapters.chaptersOfMany([]), isEmpty);

      expect(chapters.setProgress(cs[0].id!, lastPageRead: 5, pagesLeft: 3, read: false, finishedAt: 1), isFalse);
      expect(chapters.byId(cs[0].id!)!.lastPageRead, 5);
      expect(chapters.setProgress(cs[0].id!, lastPageRead: 8, pagesLeft: 0, read: true, finishedAt: 10), isTrue);
      expect(chapters.setProgress(cs[0].id!, lastPageRead: 8, pagesLeft: 0, read: true, finishedAt: 20), isFalse);
      chapters.setRead([cs[0].id!], false);
      final c0 = chapters.byId(cs[0].id!)!;
      expect((c0.read, c0.lastPageRead, c0.pagesLeft), (false, 0, 0));

      chapters.setRead([cs[1].id!, cs[2].id!], true, finishedAt: 30);
      final finishes = db.raw.select('SELECT chapter_id, finished_at FROM chapter_finishes ORDER BY chapter_id');
      expect(finishes.map((r) => r['finished_at']), [10, 30, 30]);
    });
  });

  group('history and recents', () {
    test('recordRead upserts and adds reading time', () {
      final m = addManga('M');
      final c = addChapters(m, 1).single;
      history.recordRead(c.id!, at: 100, timeRead: 50);
      history.recordRead(c.id!, at: 200, timeRead: 25);
      final h = history.historyUngrouped().single.history;
      expect((h.lastRead, h.timeRead), (200, 75));
    });

    test('recentHistory keeps the latest chapter per manga, newest first; ungrouped keeps all', () {
      final a = addManga('Alpha');
      final b = addManga('Beta');
      final ac = addChapters(a, 2);
      final bc = addChapters(b, 1);
      history.recordRead(ac[1].id!, at: 100);
      history.recordRead(ac[0].id!, at: 300);
      history.recordRead(bc[0].id!, at: 200);

      final grouped = history.recentHistory();
      expect(grouped.map((e) => (e.manga.title, e.chapter.id, e.history.lastRead)), [
        ('Alpha', ac[0].id, 300),
        ('Beta', bc[0].id, 200),
      ]);
      expect(grouped.first.chapter.mangaId, a.id);
      expect(history.historyUngrouped().map((e) => e.history.lastRead), [300, 200, 100]);
      expect(history.historyUngrouped(query: 'bet').map((e) => e.manga.title), ['Beta']);
      expect(history.historyUngrouped(limit: 1, offset: 1).single.history.lastRead, 200);

      history.deleteForManga(a.id!);
      expect(history.recentHistory().map((e) => e.manga.title), ['Beta']);
      history.deleteAll();
      expect(history.recentHistory(), isEmpty);
    });

    test('recentUpdates: library chapters fetched after the manga was added, newest first', () {
      final a = addManga('Alpha', dateAdded: 2001);
      addChapters(addManga('Gone', favorite: false), 2, fetch: 5000);
      addChapters(a, 3, fetch: 2000); // fetched 2000, 2001, 2002: only 2002 is an update
      final updates = history.recentUpdates();
      expect(updates.map((u) => u.chapter.dateFetch), [2002]);
      expect(updates.single.manga.title, 'Alpha');
    });

    test('recentlyAdded and likePattern take wildcards literally', () {
      addManga('100% Real', dateAdded: 10);
      addManga('1000 Real', dateAdded: 20);
      expect(history.recentlyAdded().map((m) => m.title), ['1000 Real', '100% Real']);
      expect(history.recentlyAdded(query: '0%').map((m) => m.title), ['100% Real']);
      expect(likePattern(r'a_b\c'), r'%a\_b\\c%');
    });

    test('trackedMangaIds', () {
      final m = addManga('M');
      db.raw.execute(
        'INSERT INTO manga_sync(manga_id, sync_id, remote_id, title, last_chapter_read, total_chapters, status, '
        "score, remote_url, start_date, finish_date) VALUES (?, 2, 9, 'M', 0, 0, 0, 0, '', 0, 0)",
        [m.id],
      );
      expect(history.trackedMangaIds(), {m.id});
    });
  });

  test('providers read the overridden database', () async {
    final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    addManga('Alpha');
    expect(container.read(mangaRepositoryProvider).library().single.manga.title, 'Alpha');
    // A listener, as a widget's ref.watch would be: Riverpod pauses providers nobody listens to.
    final sub = container.listen(libraryProvider, (_, _) {});
    addTearDown(sub.close);
    final lib = await container.read(libraryProvider.future);
    expect(lib.single.manga.title, 'Alpha');
  });

  test('without an override databaseProvider fails loudly', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(() => container.read(databaseProvider), throwsA(anything));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/custom_info.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/category_repository.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/repositories/stats_repository.dart';
import 'package:yorin/data/db/repositories/track_repository.dart';
import 'package:yorin/data/db/scanlator_filter.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/domain/manga.dart';

/// The manga side of the data layer against the shipped migrations: ports of iOS `AppDatabaseTests`,
/// `CustomInfoTests`, `ScanlatorFilterTests` and the stats/habits queries.
void main() {
  late YorinDatabase db;
  late MangaRepository mangas;
  late ChapterRepository chapters;
  late CategoryRepository categories;
  late HistoryRepository history;
  late TrackRepository tracks;
  late StatsRepository stats;

  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    mangas = MangaRepository(db);
    chapters = ChapterRepository(db);
    categories = CategoryRepository(db);
    history = HistoryRepository(db);
    tracks = TrackRepository(db);
    stats = StatsRepository(db);
  });
  tearDown(() => db.close());

  MangaRecord insertManga([String title = 'Blue Lock', bool favorite = false]) {
    final manga = mangas.networkToLocal(SourceManga(url: '/m/$title', title: title), 2);
    if (!favorite) return manga;
    mangas.setFavorite(manga.id!, true);
    return mangas.byId(manga.id!)!;
  }

  /// iOS `chapters(_:)`: newest first, upload date = number × 1000.
  List<SourceChapter> sourceChapters(int from, int to) => [
        for (var n = to; n >= from; n--) SourceChapter(url: '/c/$n', name: 'Ch.$n', dateUpload: n * 1000),
      ];

  group('syncChapters', () {
    test('inserts new chapters with numbers and fetch order', () {
      final manga = insertManga();
      final result = chapters.syncChapters(sourceChapters(1, 3), manga, now: 1000);
      expect(result.added, hasLength(3));
      final stored = chapters.chaptersOf(manga.id!);
      expect(stored.map((c) => c.name), ['Ch.3', 'Ch.2', 'Ch.1']);
      expect(stored.map((c) => c.chapterNumber), [3, 2, 1]);
      // The oldest chapter gets the earliest fetch time.
      expect(stored.map((c) => c.dateFetch), [1002, 1001, 1000]);
      expect(mangas.byId(manga.id!)!.lastUpdate, 3000);
    });

    test('updates changes and removes missing chapters', () {
      final manga = insertManga();
      chapters.syncChapters(sourceChapters(1, 3), manga);
      final updated = sourceChapters(2, 4);
      updated[1] = SourceChapter(url: updated[1].url, name: 'Ch.3 (fixed)', dateUpload: updated[1].dateUpload);
      final result = chapters.syncChapters(updated, manga);
      expect(result.added.map((c) => c.url), ['/c/4']);
      expect(result.removed.map((c) => c.url), ['/c/1']);
      expect(chapters.chaptersOf(manga.id!).map((c) => c.name), ['Ch.4', 'Ch.3 (fixed)', 'Ch.2']);
    });

    test('re-uploaded chapters keep read state and are not new', () {
      final manga = insertManga();
      chapters.syncChapters(sourceChapters(1, 2), manga, now: 1000);
      final original = chapters.chaptersOf(manga.id!);
      chapters.setRead([for (final c in original) c.id!], true);

      final replaced = [const SourceChapter(url: '/c/2-new', name: 'Ch.2', dateUpload: 2000), sourceChapters(1, 1)[0]];
      final result = chapters.syncChapters(replaced, manga, now: 9000);
      expect(result.added, isEmpty);
      expect(result.removed.map((c) => c.url), ['/c/2']);
      final readded = chapters.chaptersOf(manga.id!).firstWhere((c) => c.url == '/c/2-new');
      expect(readded.read, isTrue);
      expect(readded.dateFetch, original.firstWhere((c) => c.url == '/c/2').dateFetch);
    });

    test('duplicate read chapters can be marked read', () {
      final manga = insertManga();
      chapters.syncChapters(sourceChapters(1, 1), manga);
      chapters.setRead([for (final c in chapters.chaptersOf(manga.id!)) c.id!], true);
      final alternate = [const SourceChapter(url: '/c/1-other-group', name: 'Ch.1'), sourceChapters(1, 1)[0]];
      final result = chapters.syncChapters(alternate, manga, markDuplicateReadAsRead: true);
      expect(result.added, isEmpty);
      expect(chapters.chaptersOf(manga.id!).where((c) => !c.read), isEmpty);
    });

    test('no chapters fails and an unchanged list only refreshes last_update', () {
      final manga = insertManga();
      expect(() => chapters.syncChapters([], manga), throwsA(isA<NoChaptersException>()));
      chapters.syncChapters(sourceChapters(1, 2), manga, now: 1);
      final again = chapters.syncChapters(sourceChapters(1, 2), mangas.byId(manga.id!)!, now: 2);
      expect(again.added, isEmpty);
      expect(again.removed, isEmpty);
    });

    test('cleans names and recognises numbers against the title', () {
      final manga = insertManga('Bleach');
      chapters.syncChapters(const [SourceChapter(url: '/c/567', name: 'Bleach 567: Down With Snowwhite')], manga);
      final stored = chapters.chaptersOf(manga.id!).single;
      expect(stored.name, '567: Down With Snowwhite');
      expect(stored.chapterNumber, 567);
    });

    test('library counts chapters and categories', () {
      final manga = insertManga('Blue Lock', true);
      chapters.syncChapters(sourceChapters(1, 5), manga);
      final stored = chapters.chaptersOf(manga.id!);
      chapters.setRead([stored.last.id!], true);
      chapters.setBookmark([stored.first.id!], true);
      final category = categories.create('Reading');
      categories.setCategories([manga.id!], [category.id!]);
      final entry = mangas.library().single;
      expect(entry.unread, 4);
      expect(entry.read, 1);
      expect(entry.bookmarks, 1);
      expect(entry.totalChapters, 5);
      expect(entry.categoryIds, [category.id]);
    });

    test('updates are chapters fetched after the manga was added', () {
      final manga = insertManga('Blue Lock', true);
      final added = manga.dateAdded;
      chapters.syncChapters(sourceChapters(1, 2), manga, now: added - 10);
      expect(history.recentUpdates(), isEmpty);
      chapters.syncChapters(sourceChapters(1, 4), mangas.byId(manga.id!)!, now: added + 1000);
      expect(history.recentUpdates().map((u) => u.chapter.url), ['/c/4', '/c/3']);
    });
  });

  group('custom info', () {
    test('edits survive a source refresh and reset brings the source back', () {
      final manga = insertManga('Frieren');
      final edited = mangas.setCustomInfo(
        manga.id!,
        const MangaInfoEdit(title: '  Sousou no Frieren ', author: 'Yamada', genres: ['Fantasy']),
      )!;
      expect(edited.title, 'Sousou no Frieren');
      expect(edited.author, 'Yamada');
      expect(edited.genre, 'Fantasy');
      expect(mangas.customInfo(manga.id!)!.sourceTitle, 'Frieren');

      final refreshed = mangas.updateDetails(
        manga.id!,
        const SourceManga(url: '/m/Frieren', title: 'Frieren: Beyond', author: 'Kanehito', description: 'Elf'),
      )!;
      expect(refreshed.title, 'Sousou no Frieren');
      expect(refreshed.author, 'Yamada');
      expect(refreshed.description, 'Elf');
      expect(refreshed.initialized, isTrue);
      expect(mangas.customInfo(manga.id!)!.sourceTitle, 'Frieren: Beyond');

      final reset = mangas.resetCustomInfo(manga.id!)!;
      expect(reset.title, 'Frieren: Beyond');
      expect(reset.author, 'Kanehito');
      expect(reset.genre, isNull);
      expect(mangas.customInfo(manga.id!), isNull);
    });

    test('an edit equal to the source stores nothing', () {
      final manga = insertManga('Frieren');
      mangas.setCustomInfo(manga.id!, const MangaInfoEdit(title: 'Frieren'));
      expect(mangas.customInfo(manga.id!), isNull);
    });

    test('updateDetails without edits applies the source as J2K copyFrom', () {
      final manga = insertManga('Dandadan');
      final updated = mangas.updateDetails(
        manga.id!,
        const SourceManga(url: '', title: '', genres: ['Action', 'Comedy'], status: MangaStatus.ongoing),
      )!;
      expect(updated.title, 'Dandadan');
      expect(updated.url, '/m/Dandadan');
      expect(updated.genre, 'Action, Comedy');
      expect(updated.status, 1);
    });
  });

  group('excluded scanlators', () {
    test('are stored encoded and leave the unread count', () {
      final manga = insertManga('Kagurabachi', true);
      chapters.syncChapters([
        const SourceChapter(url: '/c/2', name: 'Ch.2', scanlator: 'TCB'),
        const SourceChapter(url: '/c/1', name: 'Ch.1', scanlator: 'Other'),
      ], manga);
      final updated = mangas.setExcludedScanlators(manga.id!, {'TCB'})!;
      expect(updated.filteredScanlators, '[TCB]');
      expect(updated.excludedScanlators, {'TCB'});
      expect(mangas.library().single.unread, 1);
      mangas.setExcludedScanlators(manga.id!, {});
      expect(mangas.byId(manga.id!)!.filteredScanlators, isNull);
      expect(mangas.library().single.unread, 2);
    });
  });

  group('tracks', () {
    test('save updates in place, one per manga and tracker', () {
      final manga = insertManga('Vagabond', true);
      final saved = tracks.save(TrackRecord(mangaId: manga.id!, syncId: 2, mediaId: 656, title: 'Vagabond'));
      final again = tracks.save(saved.copyWith(lastChapterRead: 12, status: 1));
      expect(again.id, saved.id);
      expect(tracks.tracksOf(manga.id!).single.lastChapterRead, 12);
      tracks.save(TrackRecord(mangaId: manga.id!, syncId: 1, mediaId: 1, title: 'バガボンド'));
      expect(tracks.libraryTracks()[manga.id]!.map((t) => t.syncId), [1, 2]);
      expect(tracks.trackedMangaIds(), {manga.id});
      expect(tracks.tracksOn(2).single.mediaId, 656);
      tracks.delete(manga.id!, 2);
      expect(tracks.tracksOf(manga.id!).map((t) => t.syncId), [1]);
    });
  });

  group('categories', () {
    test('create appends, reorder, rename, delete drops links', () {
      final a = categories.create('A');
      final b = categories.create('B');
      expect(a.syncUuid, isNotNull);
      categories.reorder([b.id!, a.id!]);
      expect(categories.all().map((c) => c.name), ['B', 'A']);
      categories.rename(a.id!, 'Alpha');
      final manga = insertManga('X', true);
      categories.setCategories([manga.id!], [a.id!, CategoryRecord.defaultId]);
      expect(categories.categoryIdsOf(manga.id!), [a.id]);
      categories.delete(a.id!);
      expect(categories.categoryIdsOf(manga.id!), isEmpty);
    });
  });

  group('migration', () {
    test('copies read state by number, categories and tracks', () {
      final old = insertManga('Old', true);
      chapters.syncChapters(sourceChapters(1, 3), old);
      final oldChapters = chapters.chaptersOf(old.id!);
      chapters.setRead([oldChapters.firstWhere((c) => c.chapterNumber == 2).id!], true);
      history.recordRead(oldChapters.firstWhere((c) => c.chapterNumber == 2).id!, at: 500, timeRead: 9);
      final cat = categories.create('Shelf');
      categories.setCategories([old.id!], [cat.id!]);
      tracks.save(TrackRecord(mangaId: old.id!, syncId: 2, mediaId: 7, title: 'Old'));
      mangas.setChapterFlags(old.id!, 0x200);

      final fresh = mangas.networkToLocal(const SourceManga(url: '/m/new', title: 'New'), 3);
      chapters.syncChapters(sourceChapters(1, 4), fresh);
      mangas.migrate(old.id!, fresh.id!, replace: true);

      final moved = chapters.chaptersOf(fresh.id!);
      // Numbers the old manga had copy its state (only 2 was read); numbers it lacked are read up to the highest read.
      expect(moved.where((c) => c.read).map((c) => c.chapterNumber).toSet(), {2});
      final two = moved.firstWhere((c) => c.chapterNumber == 2);
      expect(history.forChapter(two.id!)!.timeRead, 9);
      expect(categories.categoryIdsOf(fresh.id!), [cat.id]);
      expect(tracks.tracksOf(fresh.id!).single.mediaId, 7);
      final newRow = mangas.byId(fresh.id!)!;
      expect(newRow.favorite, isTrue);
      expect(newRow.dateAdded, old.dateAdded);
      expect(newRow.chapterFlags, 0x200);
      expect(mangas.byId(old.id!)!.favorite, isFalse);
    });
  });

  group('sources and clearing', () {
    test('remembers source names and deletes unread non-library manga', () {
      mangas.rememberSource(2, 'MangaDex', 'en');
      mangas.rememberSource(2, 'MangaDex (EN)', 'en');
      expect(mangas.sourceName(2), 'MangaDex (EN)');
      final kept = insertManga('Read once');
      chapters.syncChapters(sourceChapters(1, 1), kept);
      history.recordRead(chapters.chaptersOf(kept.id!).single.id!, at: 10);
      insertManga('Browsed');
      insertManga('Library', true);
      expect(mangas.deleteNonLibraryManga(), 1);
      expect(mangas.byUrl('/m/Browsed', 2), isNull);
    });
  });

  group('stats and habits', () {
    test('library stats, reading log and series record', () {
      final manga = insertManga('Berserk', true);
      chapters.syncChapters(sourceChapters(1, 2), manga);
      final cs = chapters.chaptersOf(manga.id!);
      history.recordRead(cs[0].id!, at: 1000, timeRead: 60);
      history.recordRead(cs[1].id!, at: 500, timeRead: 40);
      chapters.setRead([cs[1].id!], true, finishedAt: 600);
      tracks.save(TrackRecord(mangaId: manga.id!, syncId: 2, mediaId: 1, title: 'B', score: 80));

      final s = stats.libraryStats();
      expect(s.readDuration, 100);
      expect(s.trackedManga, 1);
      expect(s.meanScore, 80);
      expect(s.trackerCounts, {2: 1});
      expect(stats.readingLog().map((e) => e.lastRead), [1000, 500]);
      expect(stats.readingSessions().map((e) => e.lastRead), [500, 1000]);
      expect(stats.finishTimes(), [600]);
      expect(stats.chapterFinishes(0, 1000).single.mangaTitle, 'Berserk');
      final record = stats.seriesReadingRecord(manga.id!);
      expect(record.timeRead, 100);
      expect(record.firstRead, 500);
      expect(record.lastRead, 1000);
      expect(stats.seriesLastRead().single.unread, 1);
      expect(stats.recapSeries()[manga.id]!.readChapters, 1);
      expect(stats.readingPaceSamples(), hasLength(2));
      expect(stats.readChapterLog(since: 0), hasLength(2));
      expect(history.lastReadTimes([cs[0].id!, cs[1].id!, 999]), {cs[0].id!: 1000, cs[1].id!: 500});

      stats.addReadingTime({'2026-12-01': 100, '2026-12-02': 0});
      stats.addReadingTime({'2026-12-01': 50});
      expect(stats.readingTimes(), {'2026-12-01': 150});
    });
  });
}

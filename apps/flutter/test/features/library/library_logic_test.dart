import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/features/library/library_filter_groups.dart';
import 'package:yorin/features/library/library_logic.dart';

LibraryManga manga(
  int id,
  String title, {
  int unread = 0,
  int read = 0,
  int total = 0,
  int lastRead = 0,
  int bookmarks = 0,
  List<int> categories = const [],
  int status = 0,
  int dateAdded = 0,
  String? genre,
  int source = 1,
}) =>
    LibraryManga(
      manga: MangaRecord(id: id, source: source, url: '/$id', title: title, status: status, dateAdded: dateAdded, genre: genre),
      unread: unread,
      read: read,
      bookmarks: bookmarks,
      totalChapters: total,
      lastRead: lastRead,
      latestFetch: 0,
      categoryIds: categories,
    );

List<String> titles(List<LibraryManga> items) => [for (final i in items) i.manga.title];

void main() {
  group('sort', () {
    final items = [
      manga(1, 'beta', unread: 3, lastRead: 10, dateAdded: 5),
      manga(2, 'Alpha', unread: 1, lastRead: 30, dateAdded: 9),
      manga(3, 'gamma', unread: 3, lastRead: 20, dateAdded: 1),
    ];

    test('title ascending is case insensitive', () {
      expect(titles(LibraryLogic.sort(items, LibrarySort.byTitle, true)), ['Alpha', 'beta', 'gamma']);
      expect(titles(LibraryLogic.sort(items, LibrarySort.byTitle, false)), ['gamma', 'beta', 'Alpha']);
    });

    test('unread ties fall back to the title', () {
      expect(titles(LibraryLogic.sort(items, LibrarySort.unread, true)), ['Alpha', 'beta', 'gamma']);
      expect(titles(LibraryLogic.sort(items, LibrarySort.unread, false)), ['gamma', 'beta', 'Alpha']);
    });

    test('date sorts are inverted: ascending is newest first', () {
      expect(titles(LibraryLogic.sort(items, LibrarySort.lastRead, true)), ['Alpha', 'gamma', 'beta']);
      expect(titles(LibraryLogic.sort(items, LibrarySort.dateAdded, true)), ['Alpha', 'beta', 'gamma']);
      expect(titles(LibraryLogic.sort(items, LibrarySort.dateAdded, false)), ['gamma', 'beta', 'Alpha']);
    });

    test('display titles win over stored ones', () {
      final sorted = LibraryLogic.sort(items, LibrarySort.byTitle, true, titles: {1: 'Zeta'});
      expect(titles(sorted), ['Alpha', 'gamma', 'beta']);
    });
  });

  group('category sort codes', () {
    test('round trip every sort and direction', () {
      for (final sort in LibrarySort.selectable) {
        for (final ascending in [true, false]) {
          final mode = SortMode(sort, ascending);
          final code = LibraryLogic.categorySortCode(mode);
          expect(code.length, 1);
          expect(LibraryLogic.categorySort(code), mode, reason: '$sort $ascending');
        }
      }
    });

    test('matches J2K letters', () {
      expect(LibraryLogic.categorySortCode(const SortMode(LibrarySort.byTitle, true)), 'a');
      expect(LibraryLogic.categorySortCode(const SortMode(LibrarySort.byTitle, false)), 'b');
      expect(LibraryLogic.categorySortCode(const SortMode(LibrarySort.latestChapter, true)), 'c');
      expect(LibraryLogic.categorySortCode(const SortMode(LibrarySort.unread, true)), 'e');
      expect(LibraryLogic.categorySortCode(const SortMode(LibrarySort.lastRead, true)), 'g');
      expect(LibraryLogic.categorySortCode(const SortMode(LibrarySort.dragAndDrop, true)), 'D');
    });

    test('manual orders and empty codes name no sort', () {
      expect(LibraryLogic.categorySort(''), isNull);
      expect(LibraryLogic.categorySort('1,2,3'), isNull);
      expect(LibraryLogic.categorySort('D')?.sort, LibrarySort.dragAndDrop);
    });

    test('a category uses its own sort, else the fallback; Default uses the stored code', () {
      const fallback = SortMode(LibrarySort.byTitle, true);
      const own = CategoryRecord(id: 4, name: 'X', order: 0, mangaOrder: 'f');
      expect(LibraryLogic.sortModeOf(own, fallback: fallback, defaultCode: ''), const SortMode(LibrarySort.unread, false));
      expect(LibraryLogic.sortModeOf(LibraryLogic.defaultCategory, fallback: fallback, defaultCode: 'g'), const SortMode(LibrarySort.lastRead, true));
      expect(LibraryLogic.sortModeOf(LibraryLogic.defaultCategory, fallback: fallback, defaultCode: ''), fallback);
    });
  });

  group('grouping', () {
    const cats = [CategoryRecord(id: 1, name: 'Reading', order: 0), CategoryRecord(id: 2, name: 'Plan', order: 1)];

    test('default shows when it has series; a series can be in several categories', () {
      final groups = LibraryLogic.group([manga(1, 'a'), manga(2, 'b', categories: [1, 2]), manga(3, 'c', categories: [2])], cats);
      expect([for (final g in groups) g.category.name], ['Default', 'Reading', 'Plan']);
      expect([for (final g in groups) g.items.length], [1, 1, 2]);
    });

    test('default is hidden when empty and categories exist, shown when there are none', () {
      expect(LibraryLogic.group([manga(2, 'b', categories: [1])], cats).first.category.name, 'Reading');
      expect(LibraryLogic.group(const [], const []).single.id, CategoryRecord.defaultId);
    });
  });

  group('filters', () {
    final items = [
      manga(1, 'a', unread: 2, read: 0, total: 2),
      manga(2, 'b', unread: 1, read: 3, total: 4, bookmarks: 1),
      manga(3, 'c', unread: 0, read: 5, total: 5, status: 2),
    ];

    List<String> run(LibraryFilters f, [LibraryContext ctx = const LibraryContext()]) => titles(LibraryLogic.filter(items, f, ctx));

    test('unread, read, not started, in progress', () {
      expect(run(const LibraryFilters(unread: 1)), ['a', 'b']);
      expect(run(const LibraryFilters(unread: 2)), ['c']);
      expect(run(const LibraryFilters(unread: 3)), ['a']);
      expect(run(const LibraryFilters(unread: 4)), ['b']);
    });

    test('tri-state filters include and exclude', () {
      expect(run(const LibraryFilters(bookmarked: 1)), ['b']);
      expect(run(const LibraryFilters(bookmarked: 2)), ['a', 'c']);
      expect(run(const LibraryFilters(completed: 1)), ['c']);
      expect(run(const LibraryFilters(completed: 2)), ['a', 'b']);
      expect(run(const LibraryFilters(tracked: 1), const LibraryContext(trackedIds: {2})), ['b']);
      expect(run(const LibraryFilters(downloaded: 1), const LibraryContext(downloadedIds: {3})), ['c']);
    });

    test('local manga count as downloaded', () {
      final local = [manga(9, 'l', source: localSourceId)];
      expect(LibraryLogic.filter(local, const LibraryFilters(downloaded: 1)).length, 1);
    });

    test('series type from genre and source name; webtoons count as manhwa', () {
      expect(LibraryLogic.seriesType(genre: 'Manhwa, Action'), SeriesType.manhwa);
      expect(LibraryLogic.seriesType(genre: 'Action', sourceName: 'Webtoons'), SeriesType.webtoon);
      expect(LibraryLogic.seriesType(genre: 'Japanese'), SeriesType.manga);
      final list = [manga(1, 'w', genre: 'webtoon'), manga(2, 'm', genre: 'manga')];
      expect(titles(LibraryLogic.filter(list, const LibraryFilters(mangaType: 2))), ['w']);
    });

    test('active count ignores the query', () {
      expect(const LibraryFilters(unread: 1, stalled: true, query: 'x').activeCount, 2);
    });

    test('stalled needs days and an old last read', () {
      const now = 100 * 86400000;
      final stalled = manga(1, 's', unread: 1, lastRead: 1 * 86400000);
      final fresh = manga(2, 'f', unread: 1, lastRead: 99 * 86400000);
      const ctx = LibraryContext(stalledDays: 30, now: now);
      expect(titles(LibraryLogic.filter([stalled, fresh], const LibraryFilters(stalled: true), ctx)), ['s']);
    });
  });

  group('search', () {
    final items = [manga(1, 'One Piece'), manga(2, 'Piece of Cake'), manga(3, 'Berserk')];

    test('every word must match and prefix hits rank first', () {
      final groups = [LibraryGroup(LibraryLogic.defaultCategory, items)];
      final ranked = LibraryLogic.ranked(groups, 'piece', const LibraryContext());
      expect(titles(ranked.first.items).first, 'Piece of Cake');
      expect(LibraryLogic.filter(items, const LibraryFilters(query: 'one piece')).length, 1);
      expect(LibraryLogic.filter(items, const LibraryFilters(query: 'zzz')), isEmpty);
    });
  });

  group('summary and reading', () {
    test('summary lines', () {
      expect(LibraryLogic.summary([manga(1, 'a', unread: 2), manga(2, 'b', unread: 9)]), '2 series · 11 unread');
      expect(LibraryLogic.summary([manga(1, 'a')]), '1 series · all caught up');
    });

    test('continue reading is started series with chapters left, latest read first', () {
      final items = [
        manga(1, 'a', unread: 1, lastRead: 5),
        manga(2, 'b', unread: 0, lastRead: 9),
        manga(3, 'c', unread: 2, lastRead: 8),
        manga(4, 'd', unread: 2),
      ];
      expect(titles(LibraryLogic.reading(items)), ['c', 'a']);
    });

    test('read fraction and chapters left', () {
      expect(manga(1, 'a', read: 1, total: 4).readFraction, 0.25);
      expect(manga(1, 'a').readFraction, 0);
      expect(LibraryLogic.chaptersLeft(1), '1 chapter left');
      expect(LibraryLogic.chaptersLeft(3), '3 chapters left');
    });
  });

  group('filter bar groups', () {
    List<String> keys(LibraryFilters f, {List<SeriesType> types = const [], bool tracking = false}) =>
        [for (final g in filterGroups(f, seriesTypes: types, hasTracking: tracking)) g.key];

    test('default order hides series type and tracked until they apply', () {
      expect(keys(const LibraryFilters()), ['u', 'r', 'd', 'c', 'b']);
      expect(keys(const LibraryFilters(), types: [SeriesType.manhwa], tracking: true), ['u', 'r', 'd', 'c', 'm', 'b', 't']);
    });

    test('active groups lead', () {
      expect(keys(const LibraryFilters(bookmarked: 1)).first, 'b');
    });

    test('apply stores the choice; read progress and unread share a filter', () {
      var f = applyFilterGroup('r', 1, const LibraryFilters(), const []);
      expect(f.unread, 2);
      f = applyFilterGroup('u', 0, f, const []);
      expect(f.unread, 3);
      f = applyFilterGroup('u', null, f, const []);
      expect(f.unread, 0);
      f = applyFilterGroup('m', 1, f, const [SeriesType.manhwa]);
      expect(f.mangaType, SeriesType.manhwa.rawValue);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/library_logic.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';

/// Ports of iOS `LibraryLogicTests`-style cases: J2K's filters, sorts, category sort codes and grouping.
void main() {
  LibraryManga item(
    int id,
    String title, {
    int unread = 0,
    int read = 0,
    int bookmarks = 0,
    int status = 0,
    String? genre,
    int source = 1,
    int lastRead = 0,
    int dateAdded = 0,
    List<int> categories = const [],
  }) =>
      LibraryManga(
        manga: MangaRecord(
          id: id,
          source: source,
          url: '/$id',
          title: title,
          status: status,
          genre: genre,
          dateAdded: dateAdded,
        ),
        unread: unread,
        read: read,
        bookmarks: bookmarks,
        totalChapters: unread + read,
        lastRead: lastRead,
        latestFetch: 0,
        categoryIds: categories,
      );

  test('unread filter values include J2K read progress', () {
    final items = [item(1, 'A', unread: 2), item(2, 'B', read: 3), item(3, 'C', unread: 1, read: 1)];
    List<int> ids(int unread) => LibraryLogic.filter(items, LibraryFilters(unread: unread)).map((i) => i.id).toList();
    expect(ids(1), [1, 3]);
    expect(ids(2), [2]);
    expect(ids(3), [1]);
    expect(ids(4), [3]);
  });

  test('tri-state filters: completed, tracked, downloaded (local always on device), bookmarked', () {
    final items = [
      item(1, 'A', status: 2, bookmarks: 1),
      item(2, 'B', status: 1),
      item(3, 'C', source: LibraryLogic.localSourceId),
    ];
    const context = LibraryContext(trackedIds: {2}, downloadedIds: {1});
    List<int> ids(LibraryFilters f) => LibraryLogic.filter(items, f, context).map((i) => i.id).toList();
    expect(ids(const LibraryFilters(completed: 1)), [1]);
    expect(ids(const LibraryFilters(completed: 2)), [2, 3]);
    expect(ids(const LibraryFilters(tracked: 1)), [2]);
    expect(ids(const LibraryFilters(downloaded: 1)), [1, 3]);
    expect(ids(const LibraryFilters(bookmarked: 2)), [2, 3]);
    expect(const LibraryFilters(completed: 1, stalled: true).activeCount, 2);
  });

  test('series type from genres and source names; webtoons count as manhwa', () {
    expect(LibraryLogic.seriesType('Action, Manhwa', ''), SeriesType.manhwa);
    expect(LibraryLogic.seriesType('Japanese', 'Webtoons'), SeriesType.manga);
    expect(LibraryLogic.seriesType(null, 'Webtoons.com'), SeriesType.webtoon);
    expect(LibraryLogic.seriesType('Chinese', ''), SeriesType.manhua);
    expect(LibraryLogic.seriesType(null, 'xkcd'), SeriesType.comic);
    final items = [item(1, 'A', genre: 'Webtoon'), item(2, 'B', genre: 'Manga')];
    expect(
      LibraryLogic.filter(items, LibraryFilters(mangaType: SeriesType.manhwa.code)).map((i) => i.id),
      [1],
    );
    expect(LibraryLogic.presentTypes(items, const LibraryContext()), [SeriesType.manhwa]);
  });

  test('stalled and query', () {
    const day = 86400000;
    final items = [item(1, 'Frieren', unread: 1, lastRead: 0), item(2, 'Dandadan', unread: 2, lastRead: 1)];
    final context = LibraryContext(stalledDays: 7, now: 8 * day);
    expect(LibraryLogic.filter(items, const LibraryFilters(stalled: true), context).map((i) => i.id), [2]);
    expect(LibraryLogic.filter(items, const LibraryFilters(query: 'fri')).map((i) => i.id), [1]);
  });

  test('sorts: title ties, inverted date sorts', () {
    final items = [
      item(1, 'b', unread: 1, dateAdded: 10),
      item(2, 'A', unread: 3, dateAdded: 30),
      item(3, 'c', unread: 1, dateAdded: 20),
    ];
    List<int> ids(LibrarySort s, bool asc) => LibraryLogic.sort(items, s, ascending: asc).map((i) => i.id).toList();
    expect(ids(LibrarySort.title, true), [2, 1, 3]);
    expect(ids(LibrarySort.unread, true), [1, 3, 2]);
    expect(ids(LibrarySort.unread, false), [2, 3, 1]);
    // "Ascending" date added means newest first in J2K.
    expect(ids(LibrarySort.dateAdded, true), [2, 3, 1]);
  });

  test('category sort codes round-trip as J2K letters', () {
    expect(LibraryLogic.categorySortCode(const LibrarySortMode(LibrarySort.title)), 'a');
    expect(LibraryLogic.categorySortCode(const LibrarySortMode(LibrarySort.title, ascending: false)), 'b');
    expect(LibraryLogic.categorySortCode(const LibrarySortMode(LibrarySort.latestChapter)), 'c');
    expect(LibraryLogic.categorySortCode(const LibrarySortMode(LibrarySort.lastRead, ascending: false)), 'h');
    expect(LibraryLogic.categorySortCode(const LibrarySortMode(LibrarySort.dragAndDrop)), 'D');
    for (final sort in LibrarySort.values.where((s) => s != LibrarySort.dragAndDrop)) {
      for (final asc in [true, false]) {
        final mode = LibrarySortMode(sort, ascending: asc);
        expect(LibraryLogic.categorySort(LibraryLogic.categorySortCode(mode)), mode);
      }
    }
    expect(LibraryLogic.categorySort('12/13'), isNull);
    expect(LibraryLogic.categorySort(''), isNull);
  });

  test('grouping: Default only when it has manga or no categories exist; category sort applies', () {
    final items = [item(1, 'b', categories: [5]), item(2, 'a', categories: [5]), item(3, 'z')];
    const cat = CategoryRecord(id: 5, name: 'Reading', order: 0, mangaOrder: 'b');
    final groups = LibraryLogic.sorted(
      LibraryLogic.group(items, [cat]),
      fallback: const LibrarySortMode(LibrarySort.title),
      defaultCode: '',
    );
    expect(groups.map((g) => g.id), [0, 5]);
    expect(groups[1].items.map((i) => i.id), [1, 2]);
    expect(LibraryLogic.group([items[0]], [cat]).map((g) => g.id), [5]);
    expect(LibraryLogic.group(const [], const []).map((g) => g.id), [0]);
  });
}

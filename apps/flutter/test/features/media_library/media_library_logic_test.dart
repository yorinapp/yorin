import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/features/media_library/media_library_logic.dart';

MediaCategoryRecord _cat(int id, String name, int order) =>
    MediaCategoryRecord(id: id, name: name, order: order, syncUuid: 'u$id');

MediaLibraryItem _item(int id, {int seen = 0, int total = 0, int lastSeen = 0, List<int> categories = const [], int added = 0}) =>
    MediaLibraryItem(id: id, title: 'T$id', seen: seen, total: total, lastSeen: lastSeen, categoryIds: categories, dateAdded: added);

void main() {
  group('MediaStatus.derived', () {
    test('completed, watching and plan to watch', () {
      expect(MediaStatus.derived(seen: 12, total: 12, lastSeen: 5), MediaStatus.completed);
      expect(MediaStatus.derived(seen: 3, total: 12, lastSeen: 0), MediaStatus.watching);
      expect(MediaStatus.derived(seen: 0, total: 12, lastSeen: 9), MediaStatus.watching);
      expect(MediaStatus.derived(seen: 0, total: 12, lastSeen: 0), MediaStatus.planToWatch);
      expect(MediaStatus.derived(seen: 0, total: 0, lastSeen: 0), MediaStatus.planToWatch);
    });
  });

  group('MediaLibraryGrouping', () {
    final categories = [
      for (final (i, s) in MediaStatus.values.indexed) _cat(i + 1, s.title, i),
      _cat(10, 'Favourites', 5),
    ];

    test('items with no category go to the status that matches what was watched', () {
      final tabs = MediaLibraryGrouping.tabs(categories, [
        _item(1, seen: 2, total: 12, lastSeen: 100),
        _item(2),
        _item(3, seen: 12, total: 12, lastSeen: 50),
      ]);
      Iterable<int> ids(String name) => tabs.firstWhere((t) => t.name == name).items.map((i) => i.id);
      expect(ids('Watching'), [1]);
      expect(ids('Plan to watch'), [2]);
      expect(ids('Completed'), [3]);
      expect(ids('Favourites'), isEmpty);
      expect(tabs.map((t) => t.name), ['Watching', 'Plan to watch', 'Completed', 'On hold', 'Dropped', 'Favourites']);
    });

    test('an item in a category shows only there', () {
      final tabs = MediaLibraryGrouping.tabs(categories, [_item(1, seen: 2, total: 12, categories: [10])]);
      expect(tabs.firstWhere((t) => t.name == 'Favourites').items.single.id, 1);
      expect(tabs.firstWhere((t) => t.name == 'Watching').items, isEmpty);
    });

    test('an item whose categories are gone falls back to its status', () {
      final tabs = MediaLibraryGrouping.tabs(categories, [_item(1, categories: [99])]);
      expect(tabs.firstWhere((t) => t.name == 'Plan to watch').items.single.id, 1);
    });

    test('tabs sort by recency, then date added, then title', () {
      final tabs = MediaLibraryGrouping.tabs([_cat(1, 'Mine', 0)], [
        _item(1, categories: [1], lastSeen: 5),
        _item(2, categories: [1], lastSeen: 9),
        _item(3, categories: [1], added: 7),
      ]);
      expect(tabs.single.items.map((i) => i.id), [2, 1, 3]);
    });

    test('missing defaults', () {
      expect(MediaLibraryGrouping.missingDefaults(const []).length, 5);
      expect(MediaLibraryGrouping.missingDefaults(categories), isEmpty);
    });
  });

  group('MediaLibrarySort', () {
    final items = [
      MediaLibraryItem(id: 1, title: 'b', lastSeen: 3, dateAdded: 1, newEpisodes: 0),
      MediaLibraryItem(id: 2, title: 'a', lastSeen: 1, dateAdded: 9, newEpisodes: 4),
      MediaLibraryItem(id: 3, title: 'c', lastSeen: 2, dateAdded: 5, newEpisodes: 2),
    ];
    List<int> ids(MediaLibrarySort s, {bool reversed = false}) => s.sorted(items, reversed: reversed).map((i) => i.id).toList();

    test('each sort', () {
      expect(ids(MediaLibrarySort.title), [2, 1, 3]);
      expect(ids(MediaLibrarySort.lastWatched), [1, 3, 2]);
      expect(ids(MediaLibrarySort.dateAdded), [2, 3, 1]);
      expect(ids(MediaLibrarySort.newEpisodes), [2, 3, 1]);
      expect(ids(MediaLibrarySort.title, reversed: true), [3, 1, 2]);
    });
  });

  group('MediaCategorySelection', () {
    final items = [_item(1, categories: [1, 2]), _item(2, categories: [1])];

    test('checks are on, mixed or off', () {
      final checks = MediaCategorySelection.checks([1, 2, 3], items);
      expect(checks[1], MediaCategoryCheck.on);
      expect(checks[2], MediaCategoryCheck.mixed);
      expect(checks[3], MediaCategoryCheck.off);
    });

    test('a tap turns a dash or off on and on off', () {
      expect(MediaCategoryCheck.mixed.tapped, MediaCategoryCheck.on);
      expect(MediaCategoryCheck.off.tapped, MediaCategoryCheck.on);
      expect(MediaCategoryCheck.on.tapped, MediaCategoryCheck.off);
    });

    test('apply adds, removes and leaves dashes alone, returning only changes', () {
      final changes = MediaCategorySelection.apply({
        1: MediaCategoryCheck.off,
        2: MediaCategoryCheck.mixed,
        3: MediaCategoryCheck.on,
      }, items);
      expect(changes[1], [2, 3]);
      expect(changes[2], [3]);
      expect(MediaCategorySelection.apply({1: MediaCategoryCheck.on}, items), isEmpty);
    });
  });

  test('category names are validated ignoring case and the title itself', () {
    final existing = [_cat(1, 'Favourites', 0)];
    expect(MediaCategoryNames.validated('  New ', existing), 'New');
    expect(MediaCategoryNames.validated('favourites', existing), isNull);
    expect(MediaCategoryNames.validated('favourites', existing, excluding: 1), 'favourites');
    expect(MediaCategoryNames.validated('   ', existing), isNull);
  });

  group('ContinueWatchingHides', () {
    test('hidden until watched again', () {
      final hides = const ContinueWatchingHides().hide(2, at: 250);
      final items = [(1, 100), (2, 200), (3, 300)];
      List<int> visible(List<(int, int)> list) =>
          hides.visible(list, mediaId: (e) => e.$1, lastWatched: (e) => e.$2).map((e) => e.$1).toList();
      expect(visible(items), [1, 3]);
      expect(visible([(1, 100), (2, 400)]), [1, 2]);
      expect(hides.prune({2: 400}).hiddenAt, isEmpty);
    });

    test('undo and persistence', () {
      final hides = const ContinueWatchingHides().hide(7, at: 10).hide(8, at: 11);
      expect(ContinueWatchingHides.decode(hides.encode()).hiddenAt, {7: 10, 8: 11});
      expect(hides.unhide(7).isHidden(7, lastWatched: 5), isFalse);
      expect(ContinueWatchingHides.decode('nonsense').hiddenAt, isEmpty);
    });

    test('keeps the newest when full', () {
      var hides = const ContinueWatchingHides();
      for (var id = 0; id <= ContinueWatchingHides.limit; id++) {
        hides = hides.hide(id, at: id);
      }
      expect(hides.hiddenAt.length, ContinueWatchingHides.limit);
      expect(hides.hiddenAt.containsKey(0), isFalse);
    });
  });

  test('continue caption', () {
    expect(MediaLibraryText.caption(kind: MediaKind.tv, number: 5, season: 1, remainingMs: 12 * 60000), 'S1·E5 · 12m left');
    expect(MediaLibraryText.caption(kind: MediaKind.movie, number: 1, remainingMs: 3720000), 'Movie · 1h 2m left');
    expect(MediaLibraryText.caption(kind: MediaKind.anime, number: 5.5, remainingMs: 0), 'E5.5');
    expect(MediaLibraryText.duration(40000), '40s');
  });

  test('MediaShelf filters kinds', () {
    expect(MediaShelf.shows.includes(MediaKind.tv), isTrue);
    expect(MediaShelf.shows.includes(MediaKind.movie), isFalse);
    expect(MediaShelf.movies.includes(MediaKind.movie), isTrue);
    expect(MediaShelf.all.includes(MediaKind.anime), isTrue);
  });
}

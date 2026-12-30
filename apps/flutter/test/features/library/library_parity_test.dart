import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/library/library_logic.dart';
import 'package:yorin/features/library/library_options_sheet.dart' show renamedCategoryKeys;
import 'package:yorin/features/library/library_providers.dart';
import 'package:yorin/features/library/library_settings.dart';
import 'package:yorin/features/library/library_shelves.dart';

const _day = 86400000;

LibraryManga _manga(
  int id,
  String title, {
  int unread = 0,
  int read = 0,
  int total = 0,
  int lastRead = 0,
  int latestFetch = 0,
  int dateAdded = 0,
  List<int> categories = const [],
}) =>
    LibraryManga(
      manga: MangaRecord(id: id, source: 1, url: '/$id', title: title, dateAdded: dateAdded),
      unread: unread,
      read: read,
      bookmarks: 0,
      totalChapters: total,
      lastRead: lastRead,
      latestFetch: latestFetch,
      categoryIds: categories,
    );

void main() {
  group('TrackStatusBadge (iOS LibraryInsights)', () {
    test('each tracker numbers its statuses its own way', () {
      expect(TrackStatusBadge.from(syncId: 7, status: 2), TrackStatusBadge.completed); // MangaUpdates
      expect(TrackStatusBadge.from(syncId: 1, status: 6), TrackStatusBadge.planToRead); // MyAnimeList
      expect(TrackStatusBadge.from(syncId: 3, status: 5), TrackStatusBadge.planToRead); // Kitsu
      expect(TrackStatusBadge.from(syncId: 2, status: 4), TrackStatusBadge.dropped); // AniList
    });

    test('the most settled status wins; reading is not shown on covers', () {
      expect(TrackStatusBadge.summary(const [(2, 1), (2, 2)]), TrackStatusBadge.completed);
      expect(TrackStatusBadge.summary(const []), isNull);
      expect(TrackStatusBadge.reading.isShownOnCovers, isFalse);
      expect(TrackStatusBadge.onHold.isShownOnCovers, isTrue);
    });
  });

  group('category paging (iOS LibraryCategoryPaging.selection)', () {
    test('a selection that disappears moves to the next category still there, else the one before', () {
      expect(selectedCategory(2, [1, 3], previous: [1, 2, 3]), 3);
      expect(selectedCategory(3, [1, 2], previous: [1, 2, 3]), 2);
      expect(selectedCategory(9, [1, 2]), 1);
      expect(selectedCategory(null, [4, 5]), 4);
      expect(selectedCategory(5, const []), isNull);
    });
  });

  test('renaming a category carries the update include and exclude lists over (iOS renameCategory)', () {
    expect(renamedCategoryKeys(['A', 'B'], from: 'A', to: 'C'), ['C', 'B']);
    final same = ['A'];
    expect(identical(renamedCategoryKeys(same, from: 'X', to: 'Y'), same), isTrue);
  });

  group('smart shelves (iOS SmartShelfLogic)', () {
    const now = 100 * _day;
    test('caught up, new chapters, untouched and almost finished pick their series', () {
      final done = _manga(1, 'Done', read: 5, total: 5, lastRead: 90 * _day);
      final fresh = _manga(2, 'Fresh', unread: 2, read: 1, total: 3, lastRead: 50 * _day, latestFetch: 60 * _day);
      final old = _manga(3, 'Old', unread: 4, total: 4, dateAdded: 10 * _day);
      final close = _manga(4, 'Close', unread: 1, read: 9, total: 10, lastRead: 99 * _day);
      final items = [done, fresh, old, close];
      expect(SmartShelfLogic.items(items, SmartShelf.caughtUp, now: now).map((i) => i.id), [1]);
      expect(SmartShelfLogic.items(items, SmartShelf.newChapters, now: now).map((i) => i.id), [2]);
      expect(SmartShelfLogic.items(items, SmartShelf.untouched, now: now).map((i) => i.id), [3, 2]);
      expect(SmartShelfLogic.items(items, SmartShelf.almostFinished, now: now).map((i) => i.id), [4]);
      expect(SmartShelfRow.subtitle(SmartShelf.untouched, old, now: now), 'Added 90 days ago');
      expect(SmartShelfRow.subtitle(SmartShelf.caughtUp, done, now: now), 'All 5 read');
    });
  });

  group('up next (iOS UpNextLogic)', () {
    test('series read lately with chapters fetched since, newest arrivals first', () {
      const now = 100 * _day;
      final a = _manga(1, 'A', unread: 2, read: 1, total: 3, lastRead: 98 * _day, latestFetch: 99 * _day);
      final stale = _manga(2, 'B', unread: 2, read: 1, total: 3, lastRead: 10 * _day, latestFetch: 99 * _day);
      final chapters = {
        1: const [
          ChapterRecord(id: 11, mangaId: 1, url: '/c3', name: 'Ch. 3', sourceOrder: 0, dateFetch: 99 * _day),
          ChapterRecord(id: 12, mangaId: 1, url: '/c2', name: 'Ch. 2', sourceOrder: 1, dateFetch: 10 * _day),
          ChapterRecord(id: 13, mangaId: 1, url: '/c1', name: 'Ch. 1', sourceOrder: 2, read: true, dateFetch: 10 * _day),
        ],
      };
      final entries = UpNextLogic.entries([a, stale], chapters: chapters, now: now, days: 14);
      expect(entries.map((e) => e.id), [1]);
      expect(entries.single.next.name, 'Ch. 2');
      expect(entries.single.newCount, 1);
    });
  });

  group('the library groups (iOS LibraryModel.groups)', () {
    ProviderContainer container({
      required List<LibraryManga> items,
      LibraryGroupsDecorator? decorate,
      Set<int> hidden = const {},
    }) {
      final c = ProviderContainer(overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
        libraryProvider.overrideWith((ref) => Stream.value(items)),
        categoriesProvider.overrideWith((ref) => Stream.value(const [CategoryRecord(id: 1, name: 'Reading', order: 0)])),
        libraryContextProvider.overrideWithValue(const LibraryContext(stalledDays: 0, now: 0)),
        libraryGroupsDecoratorProvider.overrideWithValue(decorate),
        libraryHiddenCategoriesProvider.overrideWithValue(hidden),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('smart groups get the filtered series, are sorted, and hide like the others', () async {
      final items = [_manga(1, 'Zeta', unread: 1, categories: [1]), _manga(2, 'Alpha', categories: [1])];
      List<LibraryManga>? seen;
      final c = container(
        items: items,
        hidden: {1},
        decorate: (ref, stored, visible) {
          seen = visible;
          return (
            stored: stored,
            smart: [LibraryGroup(const CategoryRecord(id: -5, name: '✨ Smart', order: 10000), [...visible])],
          );
        },
      );
      c.listen(libraryProvider, (_, _) {});
      c.listen(categoriesProvider, (_, _) {});
      await c.read(libraryProvider.future);
      await c.read(categoriesProvider.future);
      c.read(libraryQueryProvider.notifier).set('');
      final groups = c.read(libraryGroupsProvider);
      // "Reading" is hidden; the smart group stays, its series in title order.
      expect(groups.map((g) => g.id), [-5]);
      expect(groups.single.items.map((i) => i.manga.title), ['Alpha', 'Zeta']);
      expect(seen, hasLength(2));
    });

    test('the tracked ids follow the tracker entries', () async {
      final c = ProviderContainer(overrides: [
        libraryTracksProvider.overrideWith((ref) => Stream.value({7: const []})),
      ]);
      addTearDown(c.dispose);
      c.listen(libraryTracksProvider, (_, _) {});
      await c.read(libraryTracksProvider.future);
      expect(c.read(libraryTrackedIdsProvider), {7});
    });
  });

  group('stalled settings (iOS LibraryInsightsSettings)', () {
    test('on by default at 30 days, under the native keys', () async {
      final store = SettingsStore(MemorySettingsBackend());
      final c = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))]);
      addTearDown(c.dispose);
      expect(c.read(librarySettingsProvider).stalledDays, 30);
      expect(c.read(librarySettingsProvider).statusBadges, isTrue);
      expect(LibrarySettingKeys.stalledFilter.name, 'library_filter_stalled');
      expect(LibrarySettingsNotifier.activeStalledDays(enabled: true, days: 45), 30);
      expect(LibrarySettingsNotifier.activeStalledDays(enabled: false, days: 60), 0);
    });
  });
}

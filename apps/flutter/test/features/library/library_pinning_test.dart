// Pin to top in the manga, media and novel libraries (iOS `LibraryPinningTests`): pinned titles first in every group,
// whatever the sort; a franchise card takes its newest member's pin; the badge and the wording.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/features/library/library_cells.dart';
import 'package:yorin/features/library/library_logic.dart';
import 'package:yorin/features/library/library_pinning.dart';
import 'package:yorin/features/media_library/media_library_logic.dart';

LibraryManga _manga(int id, String title, {int pinnedAt = 0}) => LibraryManga(
      manga: MangaRecord(id: id, source: 1, url: '/$id', title: title, favorite: true),
      unread: 0,
      read: 0,
      bookmarks: 0,
      totalChapters: 0,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: const [],
      pinnedAt: pinnedAt,
    );

void main() {
  test('every group puts its pinned series first, newest pin first, the rest in the active order', () {
    final group = LibraryGroup(LibraryLogic.defaultCategory, [
      _manga(1, 'A'),
      _manga(2, 'B', pinnedAt: 100),
      _manga(3, 'C'),
      _manga(4, 'D', pinnedAt: 200),
    ]);
    final shown = LibraryLogic.pinnedFirst([group, LibraryGroup(LibraryLogic.defaultCategory, const [])]);
    expect([for (final i in shown.first.items) i.id], [4, 2, 1, 3]);
    expect(shown.last.items, isEmpty);
  });

  test('whatever the sort: a descending title sort changes only the unpinned part', () {
    final items = [_manga(1, 'A'), _manga(2, 'B', pinnedAt: 10), _manga(3, 'C'), _manga(4, 'D')];
    final sorted = LibraryLogic.sort(items, LibrarySort.byTitle, false);
    final group = LibraryLogic.pinnedFirst([LibraryGroup(LibraryLogic.defaultCategory, sorted)]).single;
    expect([for (final i in group.items) i.id], [2, 4, 3, 1]);
  });

  test('a franchise card takes its newest member pin and pins all its members', () {
    MediaLibraryItem item(int id, int pin, int lastSeen) => MediaLibraryItem(id: id, title: 'T$id', lastSeen: lastSeen, pinnedAt: pin);
    final grouped = AnimeSeasonGrouping.group(
      [item(1, 50, 100), item(2, 0, 200), item(3, 70, 0)],
      const {
        1: AnimeSeasonMembership(franchise: 1, label: 'S1'),
        2: AnimeSeasonMembership(franchise: 1, label: 'S2'),
        3: AnimeSeasonMembership(franchise: 1, label: 'S3'),
      },
    );
    expect(grouped.single.id, 2);
    expect(grouped.single.pinnedAt, 70);
    expect(grouped.single.pinIds, [1, 2, 3]);
    expect(item(9, 0, 0).pinIds, [9]);
  });

  test('the pin badge shows, speaks and counts as a badge', () {
    const plain = CoverBadgeData();
    const pinned = CoverBadgeData(pinned: true);
    expect(plain.isEmpty, isTrue);
    expect(pinned.isEmpty, isFalse);
    expect(pinned.spokenLabel('Berserk'), 'Berserk, Pinned');
  });

  test('"Unpin" only when every title is pinned', () {
    expect(PinAction.allPinned(const []), isFalse);
    expect(PinAction.allPinned(const [5, 0]), isFalse);
    expect(PinAction.allPinned(const [5, 7]), isTrue);
  });
}

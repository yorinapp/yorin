import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_library/media_library_logic.dart';
import 'package:yorin/features/media_library/media_library_view.dart' show CardSnapScrollPhysics;

MediaLibraryItem _item(int id, {required int seen, required int total, required int lastSeen, int added = 0, int fresh = 0}) =>
    MediaLibraryItem(id: id, title: 'T$id', seen: seen, total: total, lastSeen: lastSeen, dateAdded: added, newEpisodes: fresh);

void main() {
  // Ported from iOS `AnimeSeasonGroupingTests`.
  group('AnimeSeasonGrouping', () {
    test('one card per franchise: the season watched last, the new episodes summed', () {
      final items = [
        _item(1, seen: 24, total: 24, lastSeen: 100),
        _item(2, seen: 4, total: 23, lastSeen: 200, fresh: 2),
        _item(3, seen: 0, total: 12, lastSeen: 0),
        _item(4, seen: 1, total: 12, lastSeen: 50, fresh: 1),
      ];
      const memberships = {
        1: AnimeSeasonMembership(franchise: 10, label: 'S1'),
        2: AnimeSeasonMembership(franchise: 10, label: 'S2'),
        4: AnimeSeasonMembership(franchise: 10, label: 'Movie'),
      };
      final grouped = AnimeSeasonGrouping.group(items, memberships);
      expect([for (final i in grouped) i.id], [2, 3]);
      expect(grouped[0].seasonBadge, 'Continue S2 · E5');
      expect(grouped[0].newEpisodes, 3);
      expect(grouped[0].groupedIds, [1, 2, 4]);
      expect(grouped[1].seasonBadge, isNull);
    });

    test('a tie on the last watch goes to the one added last', () {
      final items = [_item(1, seen: 0, total: 2, lastSeen: 0, added: 5), _item(2, seen: 0, total: 2, lastSeen: 0, added: 9)];
      const memberships = {1: AnimeSeasonMembership(franchise: 1, label: 'S1'), 2: AnimeSeasonMembership(franchise: 1, label: 'S2')};
      final grouped = AnimeSeasonGrouping.group(items, memberships);
      expect(grouped.single.id, 2);
      expect(grouped.single.seasonBadge, 'Start S2');
    });

    test('off (no memberships) changes nothing', () {
      final items = [_item(1, seen: 1, total: 2, lastSeen: 1), _item(2, seen: 0, total: 2, lastSeen: 0)];
      expect([for (final i in AnimeSeasonGrouping.group(items, const {})) i.id], [1, 2]);
    });

    test('badges', () {
      expect(AnimeSeasonGrouping.badge(label: 'S3 P2', seen: 10, total: 10), 'S3 P2 · Watched');
      expect(AnimeSeasonGrouping.badge(label: 'S2', seen: 0, total: 12), 'Start S2');
      expect(AnimeSeasonGrouping.badge(label: 'S2', seen: 4, total: 0), 'Continue S2 · E5');
    });
  });

  group('CardSnapScrollPhysics (iOS viewAligned)', () {
    const extent = 274.0;
    test('a slow release rests on the nearest card', () {
      expect(CardSnapScrollPhysics.target(100, 100, 0, extent, 0, 2000), 0);
      expect(CardSnapScrollPhysics.target(200, 200, 0, extent, 0, 2000), extent);
    });

    test('a fling moves at least one card its way, and coasts further when fast', () {
      expect(CardSnapScrollPhysics.target(20, 30, 400, extent, 0, 2000), extent);
      expect(CardSnapScrollPhysics.target(300, 290, -400, extent, 0, 2000), extent);
      expect(CardSnapScrollPhysics.target(20, 900, 2000, extent, 0, 2000), extent * 3);
    });

    test('stays within the row', () {
      expect(CardSnapScrollPhysics.target(1900, 5000, 3000, extent, 0, 1950), 1950);
    });
  });
}

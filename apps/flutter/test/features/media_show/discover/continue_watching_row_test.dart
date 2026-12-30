import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/domain/media/player_policies.dart';
import 'package:yorin/features/media_show/discover/discover_screen.dart';

MediaHistoryItem item(int id, {int lastSeen = 100}) => MediaHistoryItem(
      media: MediaRecord(id: id, kind: MediaKind.anime, sourceId: 1, url: 'u$id', title: 'T$id'),
      episode: MediaEpisodeRecord(id: id * 10, mediaId: id, url: 'e$id', name: 'E', positionMs: 1000, durationMs: 60000),
      history: MediaHistoryRecord(episodeId: id * 10, lastSeen: lastSeen),
    );

void main() {
  group('Continue watching removal (iOS ContinueWatchingStore)', () {
    test('a removed card is hidden, the others stay in order', () {
      final hides = ContinueWatchingHides()..hide(2, 500);
      final shown = ContinueWatchingRow.visible([item(1), item(2), item(3)], hides);
      expect(shown.map((i) => i.media.id), [1, 3]);
    });

    test('watching the title again brings the card back', () {
      final hides = ContinueWatchingHides()..hide(2, 500);
      expect(ContinueWatchingRow.visible([item(2, lastSeen: 501)], hides), hasLength(1));
    });

    test('undo shows the card again', () {
      final hides = ContinueWatchingHides()
        ..hide(2, 500)
        ..unhide(2);
      expect(ContinueWatchingRow.visible([item(2)], hides), hasLength(1));
    });

    test('hidden from the later of the last watch and now', () {
      expect(ContinueWatchingRow.hiddenAt(item(1, lastSeen: 900), 400), 900);
      expect(ContinueWatchingRow.hiddenAt(item(1, lastSeen: 100), 400), 400);
    });
  });
}

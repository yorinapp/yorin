import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/features/novels/books/books_platform.dart' show importedToOpen;
import 'package:yorin/features/novels/books/novel_tracker_importer.dart';
import 'package:yorin/features/tracking/tracker_import/tracker_import_logic.dart';

NovelRemoteEntry _entry(TrackerId tracker, int id, String title, {int? malId, List<String> alt = const []}) => NovelRemoteEntry(
      tracker: tracker,
      track: TrackRecord(mangaId: 0, syncId: tracker.id, mediaId: id, title: title),
      title: title,
      altTitles: alt,
      malId: malId,
      status: TrackerImportStatus.current,
    );

void main() {
  group('NovelTrackerImport.merge (iOS NovelTrackerImporter.merge)', () {
    test('a MyAnimeList entry joins the AniList one with its idMal, else stands alone', () {
      final items = NovelTrackerImport.merge({
        TrackerId.aniList: [_entry(TrackerId.aniList, 1, 'Mushoku Tensei', malId: 70261)],
        TrackerId.myAnimeList: [
          _entry(TrackerId.myAnimeList, 70261, 'Jobless Reincarnation'),
          _entry(TrackerId.myAnimeList, 5, 'Overlord'),
        ],
      });
      expect(items, hasLength(2));
      expect(items.first.entries.keys, {TrackerId.aniList, TrackerId.myAnimeList});
      expect(items.first.main.tracker, TrackerId.aniList);
      expect(items.last.entries.keys, {TrackerId.myAnimeList});
    });

    test('a matching title joins too, and Hardcover books are their own items', () {
      final items = NovelTrackerImport.merge({
        TrackerId.aniList: [_entry(TrackerId.aniList, 1, 'Overlord')],
        TrackerId.myAnimeList: [_entry(TrackerId.myAnimeList, 5, 'Overlord')],
        TrackerId.hardcover: [_entry(TrackerId.hardcover, 9, 'Overlord')],
      });
      expect(items, hasLength(2));
      expect(items.first.entries.keys, {TrackerId.aniList, TrackerId.myAnimeList});
      expect(items.last.entries.keys, {TrackerId.hardcover});
    });
  });

  test('ids and urls of an item (iOS externalIDs and trackerURLs)', () {
    final item = NovelImportItem({
      TrackerId.aniList: _entry(TrackerId.aniList, 1, 'A', malId: 2),
      TrackerId.hardcover: _entry(TrackerId.hardcover, 3, 'A'),
    });
    expect(NovelTrackerImport.externalIds(item), {'anilist': '1', 'mal': '2', 'hardcover': '3'});
    expect(NovelTrackerImport.trackerUrls(item), ['anilist:1', 'hardcover:3']);
  });

  test('stored statuses map to list statuses and their categories', () {
    expect(importStatusOfStored(1), TrackerImportStatus.current);
    expect(importStatusOfStored(5), TrackerImportStatus.planning);
    expect(importStatusOfStored(2).category(TrackerImportKind.manga), 'Completed');
    expect(importStatusOfStored(3).category(TrackerImportKind.manga), 'Paused');
  });

  test('an import opens the book only for one file or when none failed (iOS NovelImporter.run)', () {
    expect(importedToOpen(7, picked: 1, failed: 0), 7);
    expect(importedToOpen(7, picked: 3, failed: 0), 7);
    expect(importedToOpen(7, picked: 3, failed: 1), isNull);
    expect(importedToOpen(null, picked: 1, failed: 1), isNull);
  });
}

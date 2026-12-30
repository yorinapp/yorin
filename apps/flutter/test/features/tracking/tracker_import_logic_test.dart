import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_tracking/tracker_models.dart' show AnimeStatus;
import 'package:yorin/features/tracking/tracker_import/tracker_import_logic.dart';

TrackerImportEntry entry(String title, {int tracker = 2, int id = 1, TrackerImportKind kind = TrackerImportKind.manga,
        TrackerImportStatus status = TrackerImportStatus.current, List<String> alt = const []}) =>
    TrackerImportEntry(tracker: tracker, kind: kind, remoteId: id, title: title, altTitles: alt, status: status);

void main() {
  test('statuses map from AniList, MyAnimeList and anime lists, repeating folding into current', () {
    expect(TrackerImportStatus.fromAniList('REPEATING'), TrackerImportStatus.current);
    expect(TrackerImportStatus.fromAniList('planning'), TrackerImportStatus.planning);
    expect(TrackerImportStatus.fromAniList('?'), isNull);
    expect(TrackerImportStatus.fromMyAnimeList('plan_to_read'), TrackerImportStatus.planning);
    expect(TrackerImportStatus.fromMyAnimeList('on_hold'), TrackerImportStatus.paused);
    expect(TrackerImportStatus.fromAnime(AnimeStatus.rewatching), TrackerImportStatus.current);
  });

  test('categories follow the kind', () {
    expect(TrackerImportStatus.current.category(TrackerImportKind.manga), 'Reading');
    expect(TrackerImportStatus.current.category(TrackerImportKind.anime), 'Watching');
    expect(TrackerImportStatus.planning.category(TrackerImportKind.manga), 'Plan to read');
    expect(TrackerImportStatus.paused.category(TrackerImportKind.show), 'On hold');
  });

  test('the first source with a strong match wins, with its best result', () {
    final e = entry('One Piece');
    final match = TrackerImport.bestMatch(e, const [
      TrackerImportCandidate(sourceIndex: 1, title: 'One Piece', key: 'b'),
      TrackerImportCandidate(sourceIndex: 0, title: 'Two Pieces of Cake', key: 'x'),
      TrackerImportCandidate(sourceIndex: 2, title: 'One Piece', key: 'c'),
    ]);
    expect(match?.key, 'b');
    expect(TrackerImport.bestMatch(e, const [TrackerImportCandidate(sourceIndex: 0, title: 'Naruto', key: 'n')]), isNull);
  });

  test('dedupe keeps the first tracker per title and kind, and respects chosen statuses', () {
    final list = [
      entry('Berserk', tracker: 2, id: 1),
      entry('Berserk', tracker: 1, id: 9),
      entry('Berserk', tracker: 1, id: 9, kind: TrackerImportKind.anime),
      entry('Monster', id: 3, status: TrackerImportStatus.dropped),
    ];
    final kept = TrackerImport.deduplicated(list);
    expect([for (final e in kept) e.id], ['2-manga-1', '1-anime-9', '2-manga-3']);
    final noDropped = TrackerImport.deduplicated(list, statuses: {TrackerImportStatus.current});
    expect(noDropped.length, 2);
    expect(TrackerImport.counts(kept)[TrackerImportKind.manga]![TrackerImportStatus.dropped], 1);
  });

  test('progress marks unread numbered chapters at or below it, never lowers', () {
    final chapters = [
      (id: 1, number: 1.0, read: false),
      (id: 2, number: 2.0, read: true),
      (id: 3, number: 3.0, read: false),
      (id: 4, number: -1.0, read: false),
    ];
    expect(TrackerImport.chaptersToMarkRead(chapters, 2), [1]);
    expect(TrackerImport.chaptersToMarkRead(chapters, 0), isEmpty);
  });
}

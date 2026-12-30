import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/features/details/details_rows.dart';
import 'package:yorin/features/details/details_sheets.dart';
import 'package:yorin/features/details/reading_pace.dart';
import 'package:yorin/features/media_show/detail/media_detail_model.dart';
import 'package:yorin/features/tracking/tracking_providers.dart';
import 'package:yorin/features/tracking/tracking_sheet.dart';
import 'package:yorin/sources/media/media_errors.dart';

TrackRecord _track(TrackerId tracker) => TrackRecord(mangaId: 1, syncId: tracker.id, mediaId: 1, title: 't');

void main() {
  test('the manga tracking sheet lists only the trackers iOS offers (TrackingViews.swift:21)', () {
    // In `TrackerID.allCases` order (MyAnimeList is 1, AniList 2).
    // Comick is native Android's only (its `TrackerManager`), so the Android build lists it last.
    expect(mangaSheetTrackers.where((t) => t != TrackerId.comick), [
      TrackerId.myAnimeList,
      TrackerId.aniList,
      TrackerId.kitsu,
      TrackerId.mangaUpdates,
    ]);
    expect(mangaSheetTrackers.any((t) => t.isEnhanced), isFalse);
  });

  test('linked trackers follow tracker order and leave out non-manga trackers (iOS `trackedBy`)', () {
    final tracks = [_track(TrackerId.kitsu), _track(TrackerId.trakt), _track(TrackerId.aniList)];
    expect(linkedMangaTrackers(tracks), [TrackerId.aniList.title, TrackerId.kitsu.title]);
    expect(linkedMangaTrackers(const []), isEmpty);
  });

  test('a new category with a name in use, ignoring case, picks that category (iOS `CategoryPicker.existing`)', () {
    const categories = [CategoryRecord(id: 4, name: 'Reading', order: 0), CategoryRecord(id: 5, name: 'Done', order: 1)];
    expect(existingCategory('reading', categories)?.id, 4);
    expect(existingCategory('  DONE ', categories)?.id, 5);
    expect(existingCategory('Later', categories), isNull);
  });

  test('unread downloaded chapters use their files\' page counts for the estimate', () {
    const chapters = [
      ChapterRecord(id: 1, mangaId: 1, url: 'a', name: 'a', sourceOrder: 1),
      ChapterRecord(id: 2, mangaId: 1, url: 'b', name: 'b', sourceOrder: 0, lastPageRead: 9, pagesLeft: 10),
    ];
    const pace = ReadingPace(secondsPerPage: 6);
    // Without the file count, chapter 1 takes the series' median (20 pages); with it, its own 60.
    expect(ReadingPace.labels(chapters, pace)[1], '~2 min');
    expect(ReadingPace.labels(chapters, pace, downloaded: {1: 60})[1], '~6 min');
  });

  group('Continue from another device', () {
    const position = ReadingPositionInfo(
      chapterId: 3,
      chapterName: 'Chapter 3',
      page: 4,
      read: false,
      updatedAt: 1000,
      deviceId: 'ipad',
      deviceName: '',
    );

    test('only another device\'s unfinished position past its first page is offered', () {
      final hint = ContinueHint.fromPosition(position, installId: 'iphone')!;
      expect(hint.page, 5);
      expect(hint.deviceName, 'another device');
      expect(ContinueHint.fromPosition(position, installId: 'ipad'), isNull);
      expect(
        ContinueHint.fromPosition(
          const ReadingPositionInfo(chapterId: 3, chapterName: '', page: 0, read: false, updatedAt: 1, deviceId: 'ipad'),
          installId: 'iphone',
        ),
        isNull,
      );
      expect(
        ContinueHint.fromPosition(
          const ReadingPositionInfo(chapterId: 3, chapterName: '', page: 4, read: true, updatedAt: 1, deviceId: 'ipad'),
          installId: 'iphone',
        ),
        isNull,
      );
    });

    test('the live Continue On record wins only when it is newer', () {
      final synced = ContinueHint.fromPosition(position, installId: 'iphone');
      const older = ContinueHint(chapterId: 9, chapterName: '', page: 1, deviceName: 'Mac', updatedAt: 500);
      const newer = ContinueHint(chapterId: 9, chapterName: '', page: 1, deviceName: 'Mac', updatedAt: 2000);
      expect(ContinueHint.newest(synced, older), same(synced));
      expect(ContinueHint.newest(synced, newer), same(newer));
      expect(ContinueHint.newest(null, older), same(older));
    });
  });

  test('a Cloudflare check on a media page is kept as the challenge, not an error', () {
    final challenge = ChallengeRequired('example.org');
    const state = MediaDetailState();
    final checked = state.copyWith(challenge: challenge, loading: false);
    expect(checked.challenge, challenge);
    expect(checked.error, isNull);
    expect(checked.copyWith(loading: true).challenge, challenge);
    expect(checked.copyWith(challenge: null).challenge, isNull);
  });
}

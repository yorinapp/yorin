// Details parity with iOS: duplicate detection ("Already in library?"), the Continue-from-device hint, and the media
// page's "Download…" choices and AniList match ranking.

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/continue_on.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/features/details/details_rows.dart';
import 'package:yorin/features/details/duplicate_manga.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/media_show/detail/episodes_tab.dart';
import 'package:yorin/features/media_show/detail/media_detail_parts.dart';

MangaRecord manga(int id, String title, {int source = 1, bool favorite = true}) =>
    MangaRecord(id: id, source: source, url: '/m/$id', title: title, favorite: favorite);

void main() {
  group('TitleNormalizer', () {
    test('folds case, width, accents and punctuation', () {
      expect(TitleNormalizer.normalize('Pokémon: Adventures!'), TitleNormalizer.normalize('pokemon adventures'));
      expect(TitleNormalizer.normalize('ＯＮＥ ＰＩＥＣＥ'), 'onepiece');
      expect(TitleNormalizer.normalize('...'), '');
    });
  });

  group('DuplicateFinder', () {
    test('favourites with the same title, other sources first, never itself', () {
      final adding = manga(1, 'One Piece', source: 5, favorite: false);
      final library = [
        manga(2, 'one piece', source: 5),
        manga(3, 'ONE PIECE!', source: 9),
        manga(4, 'One Piece', source: 9, favorite: false),
        manga(5, 'Naruto', source: 9),
        adding,
      ];
      expect(DuplicateFinder.duplicates(adding, library).map((m) => m.id), [3, 2]);
    });

    test('an empty normalised title matches nothing', () {
      expect(DuplicateFinder.duplicates(manga(1, '!!!', favorite: false), [manga(2, '???')]), isEmpty);
    });
  });

  group('ContinueHint', () {
    final now = DateTime(2026, 12, 16, 12);
    int ago(Duration d) => now.subtract(d).millisecondsSinceEpoch;

    test('ago reads like iOS', () {
      expect(ContinueHint.ago(ago(const Duration(seconds: 20)), now), 'just now');
      expect(ContinueHint.ago(ago(const Duration(minutes: 5)), now), '5 min ago');
      expect(ContinueHint.ago(ago(const Duration(hours: 3)), now), '3 h ago');
      expect(ContinueHint.ago(ago(const Duration(days: 1, hours: 2)), now), 'yesterday');
      expect(ContinueHint.ago(ago(const Duration(days: 3)), now), '3 days ago');
    });

    test('fromRecord needs a manga chapter on this page and a page past the first', () {
      const chapters = [ChapterRecord(id: 7, mangaId: 1, url: '/c/7', name: 'Chapter 7')];
      NowPlayingRecord record({int position = 4, String unit = 'ch:/c/7', NowPlayingKind kind = NowPlayingKind.manga}) =>
          NowPlayingRecord(
            deviceId: 'd',
            deviceName: 'iPad',
            kind: kind,
            itemKey: 'k',
            unitKey: unit,
            position: position,
            length: 20,
            state: NowPlayingState.paused,
            at: 1000,
          );
      final hint = ContinueHint.fromRecord(record(), chapters, clockOffset: 100)!;
      expect((hint.chapterId, hint.chapterName, hint.page, hint.resumePage, hint.updatedAt, hint.deviceName),
          (7, 'Chapter 7', 5, 4, 900, 'iPad'));
      expect(ContinueHint.fromRecord(record(position: 0), chapters, clockOffset: 0), isNull);
      expect(ContinueHint.fromRecord(record(unit: 'ch:/c/8'), chapters, clockOffset: 0), isNull);
      expect(ContinueHint.fromRecord(record(kind: NowPlayingKind.media), chapters, clockOffset: 0), isNull);
    });
  });

  group('EpisodeBulkDownload', () {
    // 1-3 watched, 4 unwatched, 5 watched, 6-20 unwatched; 7 already downloaded.
    final entries = [
      for (var i = 1; i <= 20; i++) BulkEntry(id: i, seen: i <= 3 || i == 5, downloaded: i == 7),
    ];

    test('titles match iOS', () {
      expect(EpisodeBulkDownload.values.map((c) => c.title), ['Next 5', 'Next 10', 'All unwatched', 'All']);
    });

    test('Next N starts after the last watched episode and skips downloaded ones', () {
      expect(EpisodeBulkDownload.next5.episodes(entries), [6, 8, 9, 10]);
      expect(EpisodeBulkDownload.next10.episodes(entries), [6, 8, 9, 10, 11, 12, 13, 14, 15]);
    });

    test('All unwatched and All', () {
      expect(EpisodeBulkDownload.unwatched.episodes(entries), [4, 6, for (var i = 8; i <= 20; i++) i]);
      expect(EpisodeBulkDownload.all.episodes(entries).length, 19);
    });

    test('nothing watched starts from the first', () {
      final fresh = [for (var i = 1; i <= 3; i++) BulkEntry(id: i, seen: false)];
      expect(EpisodeBulkDownload.next5.episodes(fresh), [1, 2, 3]);
    });

    test('Download selected keeps watching order and skips downloaded', () {
      expect(EpisodeBulkDownload.selected({9, 7, 2}, entries), [2, 9]);
    });
  });

  group('AniList match ranking', () {
    test('best title score first, AniList order breaks ties', () {
      const found = [
        CatalogMedia(id: 1, romaji: 'Something Else'),
        CatalogMedia(id: 2, romaji: 'Frieren', english: 'Frieren: Beyond Journey’s End'),
        CatalogMedia(id: 3, romaji: 'Frieren'),
      ];
      final ranked = rankAniListMatches(found, ['Frieren']);
      expect(ranked.map((r) => r.media.id), [2, 3, 1]);
      expect(ranked.first.score, 100);
    });
  });
}

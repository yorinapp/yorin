import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/features/recents/library_update/update_rules.dart';

const _day = Duration(days: 1);

int _ms(DateTime d) => d.millisecondsSinceEpoch;

/// Chapters released every [every] days, the latest [ago] days before [now].
List<int> _weekly(DateTime now, {int count = 8, int every = 7, int ago = 2}) =>
    [for (var i = 0; i < count; i++) _ms(DateTime(now.year, now.month, now.day).subtract(_day * (ago + i * every)))];

LibraryManga _lib(int id) => LibraryManga(
      manga: MangaRecord(id: id, source: 1, url: '/$id', title: 'M$id', favorite: true, initialized: true),
      unread: 0,
      read: 3,
      bookmarks: 0,
      totalChapters: 10,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: const [],
    );

void main() {
  // A Wednesday, noon.
  final now = DateTime(2026, 12, 23, 12);

  group('Predict next release time', () {
    test('uses the key Android stores', () {
      expect(UpdateRestriction.outsideReleasePeriod.raw, 'manga_outside_release_period');
    });

    test('a weekly series whose release is days away is skipped; one that is due or overdue is checked', () {
      // Latest release 2 days ago, a week apart: the next one is 5 days away.
      final soon = LibraryUpdateLogic.nextExpectedRelease(_weekly(now, ago: 2), now: now)!;
      expect(soon.isAfter(DateTime(now.year, now.month, now.day + 1)), isTrue);
      // Latest release 7 days ago: due today. 10 days ago: overdue.
      final due = LibraryUpdateLogic.nextExpectedRelease(_weekly(now, ago: 7), now: now)!;
      final overdue = LibraryUpdateLogic.nextExpectedRelease(_weekly(now, ago: 10), now: now);
      expect(due.isAfter(DateTime(now.year, now.month, now.day + 1)), isFalse);
      // 10 days since the last of a 7-day series is not yet a hiatus: still checked.
      expect(overdue == null || !overdue.isAfter(DateTime(now.year, now.month, now.day + 1)), isTrue);
    });

    test('too few releases or a long break tell nothing, so the series is always checked', () {
      expect(LibraryUpdateLogic.nextExpectedRelease(const [], now: now), isNull);
      expect(LibraryUpdateLogic.nextExpectedRelease(_weekly(now, count: 2), now: now), isNull);
      expect(LibraryUpdateLogic.nextExpectedRelease(_weekly(now, ago: 90), now: now), isNull);
    });

    test('decision skips only with the restriction on, and only past tomorrow', () {
      final next = {1: DateTime(2026, 12, 28), 2: DateTime(2026, 12, 24), 3: DateTime(2026, 12, 20)};
      final on = LibraryUpdateRules(restrictions: {UpdateRestriction.outsideReleasePeriod.raw}, nextRelease: next, now: now);
      final off = LibraryUpdateRules(nextRelease: next, now: now);
      LibraryUpdateSkipReason? why(int id, LibraryUpdateRules r) => LibraryUpdateLogic.decision(_lib(id), r).skipReason;
      expect(why(1, on), LibraryUpdateSkipReason.outsideReleasePeriod);
      expect(why(2, on), isNull, reason: 'tomorrow is inside the window');
      expect(why(3, on), isNull, reason: 'overdue is due');
      expect(why(4, on), isNull, reason: 'no expectation yet');
      expect(why(1, off), isNull);
      expect(LibraryUpdateSkipReason.outsideReleasePeriod.restriction, UpdateRestriction.outsideReleasePeriod);
    });

    test('the preview groups the skipped series under their reason', () {
      final rules = LibraryUpdateRules(
        restrictions: {UpdateRestriction.outsideReleasePeriod.raw},
        nextRelease: {1: DateTime(2026, 12, 30)},
        now: now,
      );
      final preview = LibraryUpdatePreview.build([_lib(1), _lib(2)], rules);
      expect(preview.willUpdate.map((e) => e.id), [2]);
      expect(preview.skipped.single.reason, LibraryUpdateSkipReason.outsideReleasePeriod);
    });
  });

  test('the chapter table gives each series\' release dates, upload date first', () {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(() => db.raw.close());
    final id = MangaRepository(db).save(const MangaRecord(source: 1, url: '/a', title: 'A')).id!;
    ChapterRepository(db).insertAll([
      ChapterRecord(mangaId: id, url: '/1', name: '1', dateUpload: 1000, dateFetch: 9000),
      ChapterRecord(mangaId: id, url: '/2', name: '2', dateFetch: 2000),
    ]);
    expect(ChapterRepository(db).releaseDatesByManga()[id]!..sort(), [1000, 2000]);
  });
}

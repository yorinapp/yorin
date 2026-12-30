import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/downloads/chapter_download_logic.dart';
import 'package:yorin/data/downloads/download_paths.dart';
import 'package:yorin/data/downloads/downloaded_library.dart';

ChapterRecord chapter(int id, {bool read = false, bool bookmark = false, String? scanlator, String? name, int? order}) => ChapterRecord(
  id: id,
  mangaId: 1,
  url: '/c/$id',
  name: name ?? 'Chapter $id',
  read: read,
  bookmark: bookmark,
  scanlator: scanlator,
  sourceOrder: order ?? 100 - id,
);

void main() {
  group('DownloadPaths', () {
    test('validFilename cleans like J2K', () {
      expect(DownloadPaths.validFilename('  ..a/b:c? '), 'a_b_c_');
      expect(DownloadPaths.validFilename('...'), '(invalid)');
      expect(DownloadPaths.validFilename('x' * 300).length, 240);
    });

    test('chapter folder name carries the scanlator', () {
      expect(DownloadPaths.chapterDirectoryName(chapter(1, scanlator: 'Team A')), 'Team A_Chapter 1');
      expect(DownloadPaths.chapterDirectoryName(chapter(1, scanlator: '  ')), 'Chapter 1');
    });

    test('imageExtension sniffs the first bytes', () {
      expect(DownloadPaths.imageExtension([0x89, 0x50, 0x4E, 0x47, 0, 0]), 'png');
      expect(DownloadPaths.imageExtension([0x47, 0x49, 0x46]), 'gif');
      expect(DownloadPaths.imageExtension([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]), 'webp');
      expect(DownloadPaths.imageExtension([1, 2, 3]), 'jpg');
      expect(DownloadPaths.pageFileName(0, 'jpg'), '001.jpg');
    });

    // iOS DownloadPageNameTests: named by their place in the chapter, so sorting the folder keeps the reading order.
    test('page names follow the place in the chapter', () {
      final names = [for (var i = 0; i < 12; i++) DownloadPaths.pageFileName(i, 'jpg', count: 12)];
      expect(names.first, '001.jpg');
      expect(names.last, '012.jpg');
      expect([...names]..sort(), names);
    });

    test('long chapters get more digits and still sort', () {
      final names = [for (var i = 0; i < 1200; i++) DownloadPaths.pageFileName(i, 'jpg', count: 1200)];
      expect(names[999], '1000.jpg');
      expect(names[8], '0009.jpg');
      expect([...names]..sort(), names);
    });

    test('cbz entries drop their extension', () {
      expect(DownloadPaths.chapterNameOfEntry('Chapter 1.cbz'), 'Chapter 1');
      expect(DownloadPaths.chapterNameOfEntry('Chapter 1'), 'Chapter 1');
    });
  });

  group('formattedSize', () {
    test('uses decimal units', () {
      expect(formattedSize(0), 'Zero KB');
      expect(formattedSize(512), '512 bytes');
      expect(formattedSize(1500000), '1.5 MB');
      expect(formattedSize(250000000), '250 MB');
      expect(formattedSize(2500000000), '2.5 GB');
    });
  });

  group('DownloadAheadLogic', () {
    final all = readingOrder([for (var i = 1; i <= 6; i++) chapter(i, read: i <= 2)]);
    test('picks the next unread chapters after the current one', () {
      final picked = DownloadAheadLogic.selection(current: all[2], chaptersOldestFirst: all, count: 2, isDownloaded: (c) => false);
      expect([for (final c in picked) c.id], [4, 5]);
    });

    test('skips downloaded or queued ones without looking further', () {
      final picked = DownloadAheadLogic.selection(current: all[2], chaptersOldestFirst: all, count: 2, isDownloaded: (c) => c.id == 4);
      expect([for (final c in picked) c.id], [5]);
    });
  });

  group('AutoDownloadNew', () {
    test('respects favourites, included and excluded categories', () {
      bool run(List<int> cats, {Set<String> inc = const {}, Set<String> exc = const {}, bool fav = true}) =>
          AutoDownloadNew.shouldDownload(favorite: fav, categories: cats, included: inc, excluded: exc);
      expect(run([], fav: false), isFalse);
      expect(run([]), isTrue);
      expect(run([], inc: {'3'}), isFalse);
      expect(run([], inc: {'0'}), isTrue);
      expect(run([3], inc: {'3'}), isTrue);
      expect(run([3, 4], inc: {'3'}, exc: {'4'}), isFalse);
    });
  });

  group('QueueDownloadLogic', () {
    test('takes unread chapters from the next one on, in reading order', () {
      final list = [for (var i = 1; i <= 5; i++) chapter(i, read: i == 1 || i == 3)];
      final picked = QueueDownloadLogic.selection(list, count: 2, isDownloaded: (c) => false);
      expect([for (final c in picked) c.id], [2, 4]);
      expect(QueueDownloadLogic.selection(list, count: 0, isDownloaded: (c) => false), isEmpty);
    });

    test('allowed needs the setting and, when asked, charging', () {
      expect(QueueDownloadLogic.allowed(enabled: false, onlyWhileCharging: false, charging: true), isFalse);
      expect(QueueDownloadLogic.allowed(enabled: true, onlyWhileCharging: true, charging: false), isFalse);
      expect(QueueDownloadLogic.allowed(enabled: true, onlyWhileCharging: true, charging: true), isTrue);
    });
  });

  group('RollingDownloads', () {
    test('is on only when both halves are', () {
      expect(RollingDownloads.current(downloadAhead: 0, removeAfterReadSlots: 1), isNull);
      expect(RollingDownloads.current(downloadAhead: 2, removeAfterReadSlots: -1), isNull);
      final on = RollingDownloads.current(downloadAhead: 5, removeAfterReadSlots: 9)!;
      expect((on.ahead, on.behind), (3, 5));
      expect(on.summary, 'Keep 3 ahead · delete 5 behind');
    });

    test('enabling keeps the half already on', () {
      final r = RollingDownloads.enabling(downloadAhead: 3, removeAfterReadSlots: -1);
      expect((r.ahead, r.behind), (3, 1));
      expect(r.removeAfterReadSlots, 0);
    });
  });

  group('DeleteAfterReadLogic', () {
    final list = readingOrder([for (var i = 1; i <= 5; i++) chapter(i)]);
    test('deletes the chapter slots behind the finished one', () {
      expect(DeleteAfterReadLogic.target(finished: list[3], chaptersOldestFirst: list, slots: 0)!.id, 4);
      expect(DeleteAfterReadLogic.target(finished: list[3], chaptersOldestFirst: list, slots: 2)!.id, 2);
      expect(DeleteAfterReadLogic.target(finished: list[1], chaptersOldestFirst: list, slots: 2), isNull);
      expect(DeleteAfterReadLogic.target(finished: list[3], chaptersOldestFirst: list, slots: -1), isNull);
    });

    test('keeps bookmarked chapters', () {
      final marked = readingOrder([chapter(1, bookmark: true), chapter(2)]);
      expect(DeleteAfterReadLogic.target(finished: marked[1], chaptersOldestFirst: marked, slots: 1), isNull);
    });
  });

  group('Excluded categories (Android "Don\'t remove on read")', () {
    test('a title in an excluded category is excluded; no category means the default one', () {
      expect(DeleteAfterReadLogic.inExcludedCategory({'Keep'}, ['Keep', 'Other']), isTrue);
      expect(DeleteAfterReadLogic.inExcludedCategory({'Keep'}, ['Other']), isFalse);
      expect(DeleteAfterReadLogic.inExcludedCategory({''}, const []), isTrue);
      expect(DeleteAfterReadLogic.inExcludedCategory({'Keep'}, const []), isFalse);
      expect(DeleteAfterReadLogic.inExcludedCategory(const {}, ['Keep']), isFalse);
    });

    test('there the read chapters stay and unread ones still go; elsewhere all go', () {
      final chapters = [chapter(1, read: true), chapter(2)];
      expect(DeleteAfterReadLogic.deletable(chapters, excludedCategory: true).map((c) => c.id), [2]);
      expect(DeleteAfterReadLogic.deletable(chapters, excludedCategory: false).map((c) => c.id), [1, 2]);
    });
  });

  group('DownloadCleanupLogic', () {
    const day = DownloadCleanupLogic.day;
    test('deletes read chapters read long enough ago', () {
      const now = 100 * day;
      final expired = DownloadCleanupLogic.expired(
        const [
          CleanupCandidate(chapterId: 1, read: true, bookmarked: false, lastRead: 90 * day),
          CleanupCandidate(chapterId: 2, read: true, bookmarked: false, lastRead: 99 * day),
          CleanupCandidate(chapterId: 3, read: false, bookmarked: false, lastRead: 1),
          CleanupCandidate(chapterId: 4, read: true, bookmarked: true, lastRead: 1),
          CleanupCandidate(chapterId: 5, read: true, bookmarked: false),
        ],
        days: 7,
        keepBookmarked: true,
        now: now,
      );
      expect(expired, {1});
      expect(
        DownloadCleanupLogic.expired(
          const [CleanupCandidate(chapterId: 4, read: true, bookmarked: true, lastRead: 1)],
          days: 7,
          keepBookmarked: false,
          now: now,
        ),
        {4},
      );
      expect(DownloadCleanupLogic.expired(const [], days: 0, keepBookmarked: true, now: now), isEmpty);
    });

    test('runs at most every six hours', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1000 * 100000);
      expect(DownloadCleanupLogic.due(0, now), isTrue);
      expect(DownloadCleanupLogic.due(100000 - 3600, now), isFalse);
      expect(DownloadCleanupLogic.due(100000 - 7 * 3600, now), isTrue);
    });
  });

  group('naturalCompare', () {
    test('compares digit runs as numbers', () {
      final names = ['Chapter 10', 'Chapter 2', 'chapter 1'];
      names.sort(naturalCompare);
      expect(names, ['chapter 1', 'Chapter 2', 'Chapter 10']);
    });
  });
}

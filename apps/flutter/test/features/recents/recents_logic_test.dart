import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/features/recents/media_recents.dart';
import 'package:yorin/features/recents/reading_activity.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_paging.dart';

// Noon on a Wednesday, so day arithmetic never crosses midnight in any zone.
final _now = DateTime(2026, 12, 16, 12);
int _at(int daysAgo, [int hour = 10]) =>
    DateTime(_now.year, _now.month, _now.day - daysAgo, hour).millisecondsSinceEpoch;

MangaRecord _manga(int id, String title, {bool favorite = true, int added = 0, String? filtered}) => MangaRecord(
      id: id,
      source: 1,
      url: '/$id',
      title: title,
      favorite: favorite,
      dateAdded: added,
      filteredScanlators: filtered,
    );

ChapterRecord _chapter(
  int id,
  int mangaId,
  int order, {
  bool read = false,
  int fetch = 0,
  int upload = 0,
  String? scanlator,
  int pagesLeft = 0,
}) =>
    ChapterRecord(
      id: id,
      mangaId: mangaId,
      url: '/$mangaId/$id',
      name: 'Chapter ${100 - order}',
      chapterNumber: (100 - order).toDouble(),
      sourceOrder: order,
      read: read,
      dateFetch: fetch,
      dateUpload: upload,
      scanlator: scanlator,
      pagesLeft: pagesLeft,
    );

HistoryEntry _history(MangaRecord m, ChapterRecord c, int lastRead) =>
    HistoryEntry(history: HistoryRecord(id: c.id, chapterId: c.id!, lastRead: lastRead), chapter: c, manga: m);

void main() {
  group('dayTitle', () {
    test('Today, Yesterday, the weekday within a week, then the date', () {
      String title(int ago) => RecentsLogic.dayTitle(DateTime(2026, 12, 16 - ago), now: _now);
      expect(title(0), 'Today');
      expect(title(1), 'Yesterday');
      expect(title(2), 'Monday');
      expect(title(6), 'Thursday');
      expect(title(7), 'Wednesday, December 9');
      expect(RecentsLogic.dayTitle(DateTime(2025, 3, 2), now: _now), 'Sunday, March 2, 2025');
    });

    test('day first outside the month-first regions, as iOS formats by the device region', () {
      expect(RecentsLogic.dayTitle(DateTime(2026, 12, 9), now: _now, monthFirst: false), 'Wednesday, 9 December');
      expect(RecentsLogic.dayTitle(DateTime(2025, 3, 2), now: _now, monthFirst: false), 'Sunday, 2 March 2025');
      expect(RecentsLogic.writesMonthFirst('US'), isTrue);
      expect(RecentsLogic.writesMonthFirst('GB'), isFalse);
      expect(RecentsLogic.writesMonthFirst('AU'), isFalse);
    });
  });

  group('MediaHistoryDays.title', () {
    test('anime history headers: weekday, then day and abbreviated month in the device order', () {
      expect(MediaHistoryDays.title(DateTime(2026, 12, 14), now: _now, monthFirst: false), 'Monday, 14 Dec');
      expect(MediaHistoryDays.title(DateTime(2026, 12, 12), now: _now, monthFirst: true), 'Saturday, Dec 12');
      expect(MediaHistoryDays.title(DateTime(2026, 12, 15), now: _now), 'Yesterday');
    });
  });

  group('timeSpan', () {
    String span(Duration ago) => RecentsLogic.timeSpan(_now.subtract(ago).millisecondsSinceEpoch, now: _now);
    test('reads like a relative date formatter', () {
      expect(span(const Duration(seconds: 27)), '27 seconds ago');
      expect(span(const Duration(minutes: 1)), '1 minute ago');
      expect(span(const Duration(hours: 5)), '5 hours ago');
      expect(span(const Duration(days: 1)), 'yesterday');
      expect(span(const Duration(days: 3)), '3 days ago');
      expect(span(const Duration(days: 8)), 'last week');
      expect(span(const Duration(days: 21)), '3 weeks ago');
      expect(span(const Duration(days: 400)), 'last year');
    });

    test('nothing for an unset time', () => expect(RecentsLogic.timeSpan(0, now: _now), ''));
  });

  group('lastReadText', () {
    test('uses the number, or the name without one', () {
      expect(RecentsLogic.lastReadText(_chapter(1, 1, 89)), 'Last read chapter 11');
      expect(RecentsLogic.lastReadText(_chapter(1, 1, 0).copyWith(chapterNumber: 12.5)), 'Last read chapter 12.5');
      expect(RecentsLogic.lastReadText(_chapter(1, 1, 0).copyWith(chapterNumber: -1, name: 'Extra')), 'Last read: Extra');
    });
  });

  group('nextChapter', () {
    test('is the first unread after the chapter in reading order', () {
      final chapters = [for (var i = 0; i < 4; i++) _chapter(i + 1, 1, i)]; // source order 0 is the newest
      // Reading order is 4, 3, 2, 1 (ids); after id 3 comes id 2.
      expect(RecentsLogic.nextChapter(chapters[2], chapters)!.id, 2);
    });

    test('skips read chapters and is null at the end', () {
      final chapters = [
        _chapter(1, 1, 0),
        _chapter(2, 1, 1, read: true),
        _chapter(3, 1, 2),
      ];
      expect(RecentsLogic.nextChapter(chapters[2], chapters)!.id, 1);
      expect(RecentsLogic.nextChapter(chapters[0], chapters), isNull);
    });
  });

  group('latestPerManga', () {
    test('one row per manga with its newest activity; finished manga drop out unless read rows show', () {
      final a = _manga(1, 'A');
      final b = _manga(2, 'B');
      final done = _manga(3, 'Done');
      final a1 = _chapter(11, 1, 1, read: true);
      final a2 = _chapter(12, 1, 0); // next to read
      final b1 = _chapter(21, 2, 0, pagesLeft: 3);
      final d1 = _chapter(31, 3, 0, read: true);
      final input = RecentsInput(
        history: [_history(a, a1, _at(1)), _history(b, b1, _at(0)), _history(done, d1, _at(2))],
        chapters: {
          1: [a2, a1],
          2: [b1],
          3: [d1],
        },
      );
      final items = RecentsLogic.latestPerManga(input);
      expect([for (final i in items) i.manga.title], ['B', 'A']);
      expect(items[1].chapter!.id, 12);
      expect(items[1].lastReadChapter!.id, 11);
      expect(RecentsLogic.body(items[0], expanded: false, now: _now), contains('3 pages left'));
      final withRead = RecentsLogic.latestPerManga(input, showRead: true);
      expect([for (final i in withRead) i.manga.title], ['B', 'A', 'Done']);
    });

    test('new unread chapters and additions compete by date', () {
      final u = _manga(1, 'Updated');
      final n = _manga(2, 'New', added: _at(0));
      final input = RecentsInput(
        updates: [
          UpdateEntry(chapter: _chapter(1, 1, 0, fetch: _at(1)), manga: u),
          UpdateEntry(chapter: _chapter(2, 1, 1, fetch: _at(1)), manga: u),
        ],
        added: [n],
      );
      final items = RecentsLogic.latestPerManga(input);
      expect([for (final i in items) i.kind], [RecentKind.added, RecentKind.update]);
      expect(items[1].extra, hasLength(1));
    });
  });

  group('groupedSections', () {
    test('four updates, nine in all with reading, four additions; blocks ordered by their newest row', () {
      RecentItem item(int id, RecentKind kind, int date) => RecentItem(
            manga: _manga(id, 'M$id'),
            chapter: kind == RecentKind.added ? null : _chapter(id, id, 0),
            kind: kind,
            date: date,
          );
      final items = [
        for (var i = 0; i < 6; i++) item(100 + i, RecentKind.update, 1000 - i),
        for (var i = 0; i < 12; i++) item(200 + i, RecentKind.read, 900 - i),
        for (var i = 0; i < 6; i++) item(300 + i, RecentKind.added, 2000 - i),
      ]..sort((a, b) => b.date.compareTo(a.date));
      final sections = RecentsLogic.groupedSections(items);
      expect([for (final s in sections) s.kind], [
        RecentSectionKind.newAdditions,
        RecentSectionKind.newChapters,
        RecentSectionKind.continueReading,
      ]);
      expect(sections[0].items, hasLength(4));
      expect(sections[1].items, hasLength(4));
      expect(sections[2].items, hasLength(5));
    });
  });

  group('history', () {
    test('folds a manga per day and puts rows under day headers', () {
      final m = _manga(1, 'A');
      final c1 = _chapter(1, 1, 2, read: true);
      final c2 = _chapter(2, 1, 1, read: true);
      final c3 = _chapter(3, 1, 0);
      final input = RecentsInput(
        history: [_history(m, c2, _at(0, 11)), _history(m, c1, _at(0, 9)), _history(m, c1.copyWith(id: 4, url: '/x'), _at(1))],
        chapters: {1: [c3, c2, c1]},
      );
      final sections = RecentsLogic.sections(type: RecentsViewType.history, input: input, query: '', now: _now);
      expect([for (final s in sections) s.title], ['Today', 'Yesterday']);
      final today = sections.first.items.single;
      // The newest read chapter is finished, so the row shows the next one to read.
      expect(today.chapter!.id, 3);
      expect(today.lastReadChapter!.id, 2);
      expect(today.extra, hasLength(2));
    });

    test('Never grouping keeps one row per chapter', () {
      final m = _manga(1, 'A');
      final c1 = _chapter(1, 1, 1);
      final c2 = _chapter(2, 1, 0);
      final items = RecentsLogic.historyItems(
        RecentsInput(history: [_history(m, c1, _at(0, 9)), _history(m, c2, _at(0, 10))], chapters: {1: [c2, c1]}),
        grouping: RecentsHistoryGrouping.never,
      );
      expect(items, hasLength(2));
    });
  });

  group('updates', () {
    test('fold per manga and day, newest day first, rows by upload date unless sorted by fetch time', () {
      final a = _manga(1, 'A');
      final b = _manga(2, 'B');
      final updates = [
        UpdateEntry(chapter: _chapter(1, 1, 0, fetch: _at(0, 10), upload: 100), manga: a),
        UpdateEntry(chapter: _chapter(2, 1, 1, fetch: _at(0, 9), upload: 90), manga: a),
        UpdateEntry(chapter: _chapter(3, 2, 0, fetch: _at(0, 11), upload: 500), manga: b),
        UpdateEntry(chapter: _chapter(4, 2, 0, fetch: _at(1, 11), upload: 50), manga: b),
      ];
      final byUpload = RecentsLogic.updateSections(updates, byFetched: false, now: _now);
      expect([for (final s in byUpload) s.title], ['Today', 'Yesterday']);
      expect([for (final i in byUpload.first.items) i.manga.title], ['B', 'A']);
      expect(byUpload.first.items.last.extra, hasLength(1));
      final byFetch = RecentsLogic.updateSections(updates, byFetched: true, now: _now);
      expect([for (final i in byFetch.first.items) i.manga.title], ['B', 'A']);
      final bySeries = RecentsLogic.updateSections(updates, grouping: RecentsHistoryGrouping.bySeries, now: _now);
      expect(bySeries.expand((s) => s.items), hasLength(2));
    });
  });

  group('search', () {
    test('filters by title or its cached English title and shows finished manga', () {
      final m = _manga(1, 'Sousou no Frieren');
      final c = _chapter(1, 1, 0, read: true);
      final input = RecentsInput(
        history: [_history(m, c, _at(0))],
        chapters: {1: [c]},
        englishTitles: {'Sousou no Frieren': "Frieren: Beyond Journey's End"},
      );
      expect(RecentsLogic.sections(type: RecentsViewType.grouped, input: input, query: '', now: _now), isEmpty);
      final found = RecentsLogic.sections(type: RecentsViewType.grouped, input: input, query: 'beyond', now: _now);
      expect(found.single.items.single.manga.id, 1);
      expect(RecentsLogic.sections(type: RecentsViewType.all, input: input, query: 'nope', now: _now), isEmpty);
    });
  });

  group('scanlators', () {
    test('hidden scanlators are left out, except the chapter being kept', () {
      final m = _manga(1, 'A', filtered: '[Bad][Worse]');
      final chapters = [_chapter(1, 1, 0, scanlator: 'Bad'), _chapter(2, 1, 1, scanlator: 'Good'), _chapter(3, 1, 2)];
      expect(excludedScanlators(m), {'Bad', 'Worse'});
      expect([for (final c in visibleChapters(chapters, m)) c.id], [2, 3]);
      expect([for (final c in visibleChapters(chapters, m, keeping: 1)) c.id], [1, 2, 3]);
    });
  });

  group('download buttons', () {
    test('show by read and downloaded state', () {
      expect(RecentsDownloadButtons.onlyUnread.shows(read: true, downloaded: false), isFalse);
      expect(RecentsDownloadButtons.onlyDownloaded.shows(read: true, downloaded: true), isTrue);
      expect(RecentsDownloadButtons.unreadOrDownloaded.shows(read: true, downloaded: false), isFalse);
      expect(RecentsDownloadButtons.none.shows(read: false, downloaded: true), isFalse);
      expect(RecentsDownloadButtons.all.shows(read: true, downloaded: false), isTrue);
    });
  });

  group('paging', () {
    HistoryEntry entry(int id, int lastRead) =>
        _history(_manga(1, 'A'), _chapter(id, 1, id), lastRead);

    test('streams: which lists a view pages', () {
      expect(RecentsPaging.pagedStreams(RecentsViewType.grouped, ''), (history: false, updates: false));
      expect(RecentsPaging.pagedStreams(RecentsViewType.grouped, 'x'), (history: true, updates: true));
      expect(RecentsPaging.pagedStreams(RecentsViewType.history, ''), (history: true, updates: false));
    });

    test('replace and append keep hasMore and skip repeated rows', () {
      var rows = const PagedRows<HistoryEntry>().replacedWith([entry(1, 50), entry(2, 40)], 2);
      expect(rows.hasMore, isTrue);
      rows = rows.appended([entry(2, 40), entry(3, 30)], 100, (e) => e.id);
      expect([for (final e in rows.entries) e.id], [1, 2, 3]);
      expect(rows.hasMore, isFalse);
      expect(rows.reloadLimit, RecentsPaging.firstPage);
    });

    test('completeAfter is the newest frontier of the lists that have more', () {
      final history = PagedRows<HistoryEntry>(entries: [entry(1, 500), entry(2, 300)], hasMore: true);
      final updates = PagedRows<UpdateEntry>(
        entries: [UpdateEntry(chapter: _chapter(9, 1, 0, fetch: 400), manga: _manga(1, 'A'))],
        hasMore: true,
      );
      expect(RecentsPaging.completeAfter(history, updates), 400);
      expect(RecentsPaging.completeAfter(const PagedRows(), const PagedRows()), 0);
      expect(RecentsPaging.nextStream(history, updates, RecentsViewType.all, ''), (history: false, updates: true));
    });
  });

  group('ReadingActivity', () {
    test('counts the last seven days and the streak', () {
      final entries = [
        ReadingLogEntry(lastRead: _at(0), timeRead: 60000 * 20),
        ReadingLogEntry(lastRead: _at(0, 15), timeRead: 60000 * 10),
        ReadingLogEntry(lastRead: _at(1), timeRead: 0),
        ReadingLogEntry(lastRead: _at(2), timeRead: 0),
        ReadingLogEntry(lastRead: _at(10), timeRead: 60000 * 99),
      ];
      final activity = ReadingActivity.from(entries, now: _now);
      expect(activity.days, hasLength(7));
      expect(activity.chapters, 4);
      expect(activity.timeRead, 60000 * 30);
      expect(activity.streak, 3);
      expect(activity.readToday, isTrue);
      expect(activity.hasHistory, isTrue);
      expect(activity.days.last.chapters, 2);
      expect(activity.maxPerDay, 2);
    });

    test('a streak stays alive until the day ends and breaks after a gap', () {
      expect(ReadingActivity.from([ReadingLogEntry(lastRead: _at(1), timeRead: 0)], now: _now).streak, 1);
      expect(ReadingActivity.from([ReadingLogEntry(lastRead: _at(2), timeRead: 0)], now: _now).streak, 0);
      expect(ReadingActivity.from(const [], now: _now).hasHistory, isFalse);
    });

    test('durations read like the stats pages', () {
      expect(formatReadDuration(0), '0m');
      expect(formatReadDuration(59999), '0m');
      expect(formatReadDuration(60000 * 12), '12m');
      expect(formatReadDuration(60000 * 65), '1h 5m');
      expect(formatReadDuration(60000 * 60 * 26), '1d 2h');
    });
  });
}

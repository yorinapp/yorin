/// J2K's Recents rules (`RecentsPresenter.getRecents`), ported from iOS `App/Recents/RecentsLogic.swift`. Pure logic
/// (only the texts come from Flutter's localizations): days and weeks are in the local time zone, weeks start on [RecentsLogic.weekStart].
library;

import 'dart:ui' show PlatformDispatcher;

import '../../data/db/records.dart';
import '../../data/db/repositories/history_repository.dart';
import '../../l10n/l10n.dart';

/// J2K's Recents view types (`RecentsViewType`); [index] is what the `recents_view_type` preference stores.
enum RecentsViewType {
  grouped,
  all,
  history,
  updates;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        grouped => l10n.recentsViewTypeGrouped,
        all => l10n.recentsViewTypeAll,
        history => l10n.recentsViewTypeHistory,
        updates => l10n.recentsViewTypeUpdates,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());
}

/// J2K's `RecentsPresenter.GroupType`: how history folds a manga's chapters into one row.
enum RecentsHistoryGrouping {
  bySeries('BySeries'),
  byWeek('ByWeek'),
  byDay('ByDay'),
  never('Never');

  const RecentsHistoryGrouping(this.raw);

  /// The stored value, J2K's enum name.
  final String raw;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        bySeries => l10n.recentsGroupingBySeries,
        byWeek => l10n.recentsGroupingByWeek,
        byDay => l10n.recentsGroupingByDay,
        never => l10n.recentsGroupingNever,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  static RecentsHistoryGrouping fromRaw(String? raw, RecentsHistoryGrouping fallback) =>
      values.firstWhere((g) => g.raw == raw, orElse: () => fallback);
}

/// J2K's `RecentMangaAdapter.ShowRecentsDLs`: which rows show a download button.
enum RecentsDownloadButtons {
  none('None'),
  onlyUnread('OnlyUnread'),
  onlyDownloaded('OnlyDownloaded'),
  unreadOrDownloaded('UnreadOrDownloaded'),
  all('All');

  const RecentsDownloadButtons(this.raw);
  final String raw;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        none => l10n.recentsDownloadButtonsNone,
        onlyUnread => l10n.recentsDownloadButtonsOnlyUnread,
        onlyDownloaded => l10n.recentsDownloadButtonsOnlyDownloaded,
        unreadOrDownloaded => l10n.recentsDownloadButtonsUnreadOrDownloaded,
        all => l10n.recentsDownloadButtonsAll,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());

  static RecentsDownloadButtons fromRaw(String? raw) =>
      values.firstWhere((g) => g.raw == raw, orElse: () => RecentsDownloadButtons.all);

  /// Whether a chapter's row shows its download button.
  bool shows({required bool read, required bool downloaded}) => switch (this) {
        RecentsDownloadButtons.none => false,
        RecentsDownloadButtons.onlyUnread => !read,
        RecentsDownloadButtons.onlyDownloaded => downloaded,
        RecentsDownloadButtons.unreadOrDownloaded => !read || downloaded,
        RecentsDownloadButtons.all => true,
      };
}

/// A chapter grouped under a Recents row (J2K's `extraChapters`), with when it was read.
class RecentChapter {
  const RecentChapter({required this.chapter, this.lastRead});
  final ChapterRecord chapter;
  final Millis? lastRead;
}

enum RecentKind {
  /// Reading history. `chapter` may be the next chapter after a finished one (`lastReadChapter`).
  read,

  /// New chapters of a library manga.
  update,

  /// Added to the library recently, nothing read or fetched since.
  added,
}

/// One Recents row (J2K's `RecentMangaItem`): a manga, the chapter a tap opens, and the other chapters of the same
/// manga grouped under it.
class RecentItem {
  RecentItem({
    required this.manga,
    required this.chapter,
    required this.kind,
    required this.date,
    this.lastRead,
    this.lastReadChapter,
    this.extra = const [],
  });

  final MangaRecord manga;
  final ChapterRecord? chapter;
  final RecentKind kind;

  /// Last read time, fetch time or time added: what the row is sorted by.
  final Millis date;

  /// When the row's chapter, or [lastReadChapter], was read.
  Millis? lastRead;

  /// The finished chapter when [chapter] is the next one to read ("Last read chapter 11").
  ChapterRecord? lastReadChapter;
  List<RecentChapter> extra;

  String get id => '${kind.name}-${manga.id ?? 0}-${chapter?.id ?? 0}-$date';
}

enum RecentSectionKind { newChapters, continueReading, newAdditions, plain, day }

/// A block of rows: J2K's headers in the grouped view, days in updates, none elsewhere.
class RecentSection {
  const RecentSection({required this.kind, required this.title, required this.items, this.day});
  final RecentSectionKind kind;
  final String? title;
  final List<RecentItem> items;
  final DateTime? day;

  String get id => day == null ? kind.name : 'day-${day!.millisecondsSinceEpoch}';
}

/// The options of J2K's Recents sheet that change which rows show and how they group.
class RecentsLogicOptions {
  const RecentsLogicOptions({
    this.historyGrouping = RecentsHistoryGrouping.byDay,
    this.updatesGrouping = RecentsHistoryGrouping.byDay,
    this.showRead = false,
    this.sortUpdatesByFetched = false,
    this.showRecentlyAdded = false,
  });

  final RecentsHistoryGrouping historyGrouping;
  final RecentsHistoryGrouping updatesGrouping;

  /// J2K's "show read chapters in Grouped and All": finished manga stay with their last chapter.
  final bool showRead;

  /// J2K's "sort by fetched time" for updates; otherwise each day sorts by upload date.
  final bool sortUpdatesByFetched;

  /// The "Recently added" row replaces the grouped view's New additions; off by default.
  final bool showRecentlyAdded;
}

class RecentsInput {
  const RecentsInput({
    this.history = const [],
    this.updates = const [],
    this.added = const [],
    this.chapters = const {},
    this.completeAfter = 0,
    this.englishTitles = const {},
  });

  final List<HistoryEntry> history;
  final List<UpdateEntry> updates;
  final List<MangaRecord> added;

  /// Each manga's chapters in source order (newest first), to find the next chapter.
  final Map<int, List<ChapterRecord>> chapters;

  /// With history and updates still paging in, the time down to which both are fully loaded: the all view holds
  /// back older rows until the pages that could outrank them are in. 0 when everything is loaded.
  final Millis completeAfter;

  /// Cached English titles by library title, so the search finds either name.
  final Map<String, String> englishTitles;

  bool matches(String title, String query) {
    final q = query.toLowerCase();
    return title.toLowerCase().contains(q) || (englishTitles[title]?.toLowerCase().contains(q) ?? false);
  }

  RecentsInput copyWith({List<HistoryEntry>? history, List<UpdateEntry>? updates, List<MangaRecord>? added}) =>
      RecentsInput(
        history: history ?? this.history,
        updates: updates ?? this.updates,
        added: added ?? this.added,
        chapters: chapters,
        completeAfter: completeAfter,
        englishTitles: englishTitles,
      );
}

/// A manga's hidden scanlators, stored `[a][b]` as in J2K (iOS `ScanlatorFilter`).
Set<String> excludedScanlators(MangaRecord? manga) {
  final stored = manga?.filteredScanlators;
  if (stored == null || stored.isEmpty) return {};
  if (!stored.startsWith('[') || !stored.endsWith(']') || stored.length < 2) return {stored};
  return {for (final s in stored.substring(1, stored.length - 1).split('][')) if (s.isNotEmpty) s};
}

/// The chapters a manga shows, its hidden scanlators taken out; [keeping] stays even when hidden.
List<ChapterRecord> visibleChapters(List<ChapterRecord> chapters, MangaRecord? manga, {int? keeping}) {
  final excluded = excludedScanlators(manga);
  if (excluded.isEmpty) return chapters;
  return [
    for (final c in chapters)
      if (c.id == keeping || c.scanlator == null || c.scanlator!.trim().isEmpty || !excluded.contains(c.scanlator)) c,
  ];
}

abstract final class RecentsLogic {
  /// The first day of the week, as iOS `Calendar.current` has it for the region (set at launch from the device's
  /// region with [firstWeekdayForRegion]); Monday until then.
  static int weekStart = DateTime.monday;

  /// The region's first weekday as CLDR has it (the `firstDay` territories): Sunday in the US, Canada, Japan and
  /// others, Saturday in much of the Middle East, Friday in the Maldives, else Monday.
  static int firstWeekdayForRegion(String? region) {
    final code = region?.toUpperCase();
    if (code == null || code.isEmpty) return DateTime.monday;
    if (_sundayFirst.contains(code)) return DateTime.sunday;
    if (_saturdayFirst.contains(code)) return DateTime.saturday;
    if (code == 'MV') return DateTime.friday;
    return DateTime.monday;
  }

  static const _sundayFirst = {
    'AG', 'AS', 'BD', 'BR', 'BS', 'BT', 'BW', 'BZ', 'CA', 'CN', 'CO', 'DM', 'DO', 'ET', 'GT', 'GU', 'HK', 'HN', //
    'ID', 'IL', 'IN', 'JM', 'JP', 'KE', 'KH', 'KR', 'LA', 'MH', 'MM', 'MO', 'MT', 'MX', 'MZ', 'NI', 'NP', 'PA', //
    'PE', 'PH', 'PK', 'PR', 'PT', 'PY', 'SA', 'SG', 'SV', 'TH', 'TT', 'TW', 'UM', 'US', 'VE', 'VI', 'WS', 'YE', //
    'ZA', 'ZW',
  };
  static const _saturdayFirst = {'AE', 'AF', 'BH', 'DJ', 'DZ', 'EG', 'IQ', 'IR', 'JO', 'KW', 'LY', 'OM', 'QA', 'SD', 'SY'};

  static List<RecentSection> sections({
    required RecentsViewType type,
    required RecentsInput input,
    required String query,
    RecentsLogicOptions options = const RecentsLogicOptions(),
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final filtered = _filtered(input, query);
    // A search also shows finished manga, as J2K's.
    final showRead = options.showRead || query.isNotEmpty;
    switch (type) {
      case RecentsViewType.updates:
        return updateSections(
          filtered.updates,
          byFetched: options.sortUpdatesByFetched,
          grouping: options.updatesGrouping,
          now: at,
        );
      case RecentsViewType.history:
        return daySections(historyItems(filtered, grouping: options.historyGrouping), now: at);
      case RecentsViewType.all:
        return _allSections(filtered, showRead: showRead);
      case RecentsViewType.grouped:
        // A search shows everything that matches, as J2K's ungrouped list.
        if (query.isNotEmpty) return _allSections(filtered, showRead: showRead);
        return groupedSections(latestPerManga(filtered, showRead: showRead), withAdditions: !options.showRecentlyAdded);
    }
  }

  static List<RecentSection> _allSections(RecentsInput input, {required bool showRead}) {
    final items = [for (final i in latestPerManga(input, showRead: showRead)) if (i.date >= input.completeAfter) i];
    return items.isEmpty ? const [] : [RecentSection(kind: RecentSectionKind.plain, title: null, items: items)];
  }

  static RecentsInput _filtered(RecentsInput input, String query) {
    if (query.isEmpty) return input;
    return input.copyWith(
      history: [for (final e in input.history) if (input.matches(e.manga.title, query)) e],
      updates: [for (final e in input.updates) if (input.matches(e.manga.title, query)) e],
      added: [for (final m in input.added) if (input.matches(m.title, query)) m],
    );
  }

  // Next chapter

  /// The first unread chapter after [chapter] in reading order (J2K's `getNextChapter`).
  static ChapterRecord? nextChapter(ChapterRecord chapter, List<ChapterRecord> chapters) {
    // Source order 0 is the newest, so reading order is the reverse.
    final reading = [...chapters]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
    final index = reading.indexWhere((c) => c.id == chapter.id);
    if (index < 0) return reading.where((c) => !c.read).firstOrNull;
    return reading.skip(index + 1).where((c) => !c.read).firstOrNull;
  }

  /// For a read chapter, the row shows the next one to read and remembers the finished one. Without a next chapter
  /// a finished manga has nothing to continue (null), unless read rows are shown, when it keeps its last chapter.
  static RecentItem? _continuing(RecentItem item, List<ChapterRecord> chapters, {bool showRead = false}) {
    final chapter = item.chapter;
    if (chapter == null || !chapter.read) return item;
    final visible = visibleChapters(chapters, item.manga, keeping: chapter.id);
    final next = nextChapter(chapter, visible);
    if (next == null) return showRead ? item : null;
    return RecentItem(manga: item.manga, chapter: next, kind: RecentKind.read, date: item.date)
      ..lastRead = item.lastRead
      ..lastReadChapter = chapter
      ..extra = [RecentChapter(chapter: chapter, lastRead: item.lastRead), ...item.extra];
  }

  // Updates

  /// New chapters folded per manga and day, week or series, or one row each, newest day first; a row sits under the
  /// day of its newest chapter. Each day's rows sort by upload date, or by fetch time with "sort by fetched time".
  static List<RecentSection> updateSections(
    List<UpdateEntry> updates, {
    bool byFetched = true,
    RecentsHistoryGrouping grouping = RecentsHistoryGrouping.byDay,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final groups = <String, List<UpdateEntry>>{};
    for (final entry in updates) {
      final fetched = dateOf(entry.chapter.dateFetch);
      final mangaId = entry.manga.id ?? 0;
      final key = switch (grouping) {
        RecentsHistoryGrouping.bySeries => '$mangaId|series',
        RecentsHistoryGrouping.byWeek => '$mangaId|${startOfWeek(fetched).millisecondsSinceEpoch}',
        RecentsHistoryGrouping.byDay => '$mangaId|${startOfDay(fetched).millisecondsSinceEpoch}',
        RecentsHistoryGrouping.never => '$mangaId|${entry.chapter.id}',
      };
      (groups[key] ??= []).add(entry);
    }
    final rows = <({DateTime day, RecentItem item, Millis uploaded})>[];
    for (final entries in groups.values) {
      // Newest chapter on top, the rest folded under it ("and 2 more").
      final chapters = [for (final e in entries) e.chapter]..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder));
      final date = chapters.map((c) => c.dateFetch).reduce((a, b) => a > b ? a : b);
      final item = RecentItem(manga: entries.first.manga, chapter: chapters.first, kind: RecentKind.update, date: date)
        ..extra = [for (final c in chapters.skip(1)) RecentChapter(chapter: c)];
      final uploaded = chapters.map((c) => c.dateUpload).reduce((a, b) => a > b ? a : b);
      rows.add((day: startOfDay(dateOf(date)), item: item, uploaded: uploaded));
    }
    final byDay = <DateTime, List<({DateTime day, RecentItem item, Millis uploaded})>>{};
    for (final row in rows) {
      (byDay[row.day] ??= []).add(row);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        RecentSection(
          kind: RecentSectionKind.day,
          day: day,
          title: dayTitle(day, now: at),
          items: [
            for (final row in ([...byDay[day]!]..sort((l, r) {
              if (byFetched || l.uploaded == r.uploaded) return r.item.date.compareTo(l.item.date);
              return r.uploaded.compareTo(l.uploaded);
            })))
              row.item,
          ],
        ),
    ];
  }

  // History

  /// Reading history with each manga's chapters folded per day, week or series, newest first. The newest row of
  /// each manga shows the next chapter when the last read one is finished.
  static List<RecentItem> historyItems(
    RecentsInput input, {
    RecentsHistoryGrouping grouping = RecentsHistoryGrouping.byWeek,
  }) {
    final groups = <String, List<HistoryEntry>>{};
    for (final entry in input.history) {
      final read = dateOf(entry.history.lastRead);
      final mangaId = entry.manga.id ?? 0;
      final key = switch (grouping) {
        RecentsHistoryGrouping.bySeries => '$mangaId|series',
        RecentsHistoryGrouping.byWeek => '$mangaId|${startOfWeek(read).millisecondsSinceEpoch}',
        RecentsHistoryGrouping.byDay => '$mangaId|${startOfDay(read).millisecondsSinceEpoch}',
        RecentsHistoryGrouping.never => '$mangaId|${entry.chapter.id}',
      };
      (groups[key] ??= []).add(entry);
    }
    final items = <RecentItem>[
      for (final entries in groups.values)
        () {
          final sorted = [...entries]..sort((a, b) => b.history.lastRead.compareTo(a.history.lastRead));
          return RecentItem(
            manga: sorted.first.manga,
            chapter: sorted.first.chapter,
            kind: RecentKind.read,
            date: sorted.first.history.lastRead,
          )
            ..lastRead = sorted.first.history.lastRead
            ..extra = [
              for (final e in sorted.skip(1)) RecentChapter(chapter: e.chapter, lastRead: e.history.lastRead),
            ];
        }(),
    ]..sort(_newestRow);
    final seen = <int>{};
    for (var i = 0; i < items.length; i++) {
      final mangaId = items[i].manga.id ?? 0;
      if (!seen.add(mangaId)) continue;
      final next = _continuing(items[i], input.chapters[mangaId] ?? const []);
      if (next != null) items[i] = next;
    }
    return items;
  }

  /// History rows under day headers (Today, Yesterday, the weekday, then the date), each row under the day it was
  /// last read.
  static List<RecentSection> daySections(List<RecentItem> items, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final byDay = <DateTime, List<RecentItem>>{};
    for (final item in items) {
      (byDay[startOfDay(dateOf(item.date))] ??= []).add(item);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        RecentSection(
          kind: RecentSectionKind.day,
          day: day,
          title: dayTitle(day, now: at),
          items: [...byDay[day]!]..sort(_newestRow),
        ),
    ];
  }

  // Grouped and all

  /// One row per manga, its most recent activity (J2K's `getAllRecentsTypes`): reading, new unread chapters, or
  /// being added. Finished manga with nothing new drop out.
  static List<RecentItem> latestPerManga(RecentsInput input, {bool showRead = false}) {
    final candidates = <RecentItem>[];
    final readByManga = <int, List<HistoryEntry>>{};
    for (final e in input.history) {
      (readByManga[e.manga.id ?? 0] ??= []).add(e);
    }
    for (final MapEntry(key: mangaId, value: entries) in readByManga.entries) {
      final sorted = [...entries]..sort((a, b) => b.history.lastRead.compareTo(a.history.lastRead));
      final item = RecentItem(
        manga: sorted.first.manga,
        chapter: sorted.first.chapter,
        kind: RecentKind.read,
        date: sorted.first.history.lastRead,
      )..lastRead = sorted.first.history.lastRead;
      final next = _continuing(item, input.chapters[mangaId] ?? const [], showRead: showRead);
      if (next != null) candidates.add(next);
    }
    final unread = <int, List<UpdateEntry>>{};
    for (final e in input.updates) {
      if (!e.chapter.read) (unread[e.manga.id ?? 0] ??= []).add(e);
    }
    for (final entries in unread.values) {
      // The first new chapter in reading order (J2K's `getFirstUpdatedChapter`).
      final chapters = [for (final e in entries) e.chapter]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
      final date = chapters.map((c) => c.dateFetch).reduce((a, b) => a > b ? a : b);
      candidates.add(
        RecentItem(manga: entries.first.manga, chapter: chapters.first, kind: RecentKind.update, date: date)
          ..extra = [for (final c in chapters.skip(1)) RecentChapter(chapter: c)],
      );
    }
    for (final manga in input.added) {
      candidates.add(RecentItem(manga: manga, chapter: null, kind: RecentKind.added, date: manga.dateAdded));
    }
    final latest = <int, RecentItem>{};
    for (final item in candidates) {
      final id = item.manga.id ?? 0;
      final current = latest[id];
      // Ties keep the earlier candidate (read, then update, then added), as Swift's `max(by:)` does.
      if (current == null || current.date < item.date) latest[id] = item;
    }
    return latest.values.toList()..sort(_newestRow);
  }

  /// J2K's grouped view: up to 4 manga with new chapters, continue reading up to 9 rows in all, and 4 new
  /// additions (unless the "Recently added" row replaces them), each block ordered by its newest row.
  static List<RecentSection> groupedSections(List<RecentItem> items, {L10n? l10n, bool withAdditions = true}) {
    final s = l10n ?? currentL10n();
    final newChapters = items.where((i) => i.kind == RecentKind.update).take(4).toList();
    final reading = items.where((i) => i.kind == RecentKind.read).take(9 - newChapters.length).toList();
    final added = withAdditions ? items.where((i) => i.kind == RecentKind.added).take(4).toList() : <RecentItem>[];
    return [
      RecentSection(kind: RecentSectionKind.newChapters, title: s.recentsNewChapters, items: newChapters),
      RecentSection(kind: RecentSectionKind.continueReading, title: s.recentsContinueReading, items: reading),
      RecentSection(kind: RecentSectionKind.newAdditions, title: s.recentsNewAdditions, items: added),
    ].where((s) => s.items.isNotEmpty).toList()
      ..sort((a, b) => (b.items.first.date).compareTo(a.items.first.date));
  }

  // Helpers

  static int _newestRow(RecentItem a, RecentItem b) => b.date.compareTo(a.date);

  static DateTime dateOf(Millis millis) => DateTime.fromMillisecondsSinceEpoch(millis);

  static DateTime startOfDay(DateTime t) => DateTime(t.year, t.month, t.day);

  static DateTime startOfWeek(DateTime t) {
    final day = startOfDay(t);
    final back = (day.weekday - weekStart + 7) % 7;
    return DateTime(day.year, day.month, day.day - back);
  }

  /// ICU select keys for the weekday (Monday first, as [DateTime.weekday]) and the month names.
  static const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
  static const _months = [
    'january', 'february', 'march', 'april', 'may', 'june', 'july', 'august', 'september', 'october', //
    'november', 'december',
  ];

  /// Whether the device region writes the month before the day ("Monday, Dec 14") as iOS date formats do there;
  /// elsewhere the day comes first ("Monday, 14 Dec"). Read from the device locale, not the app's `Localizations`
  /// (which is always en_US because the app ships English only), the way iOS formats dates by the device region.
  static bool get deviceWritesMonthFirst => writesMonthFirst(PlatformDispatcher.instance.locale.countryCode);

  /// The regions whose English date formats put the month first.
  static bool writesMonthFirst(String? countryCode) =>
      countryCode == null || const {'US', 'CA', 'PH', 'FM', 'MH', 'PW', 'AS', 'GU', 'MP', 'PR', 'UM', 'VI'}.contains(countryCode);

  /// Day headers: Today, Yesterday, the weekday within the last week, then the date ("Sunday, March 2, 2025" in the
  /// US, "Sunday, 2 March 2025" elsewhere, as iOS `.weekday(.wide).month(.wide).day()` formats it).
  static String dayTitle(DateTime day, {DateTime? now, bool? monthFirst, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final at = now ?? DateTime.now();
    final today = startOfDay(at);
    final target = startOfDay(day);
    // Whole days apart, DST-safe.
    final days = DateTime.utc(today.year, today.month, today.day).difference(DateTime.utc(target.year, target.month, target.day)).inDays;
    if (days == 0) return s.recentsToday;
    if (days == 1) return s.recentsYesterday;
    final weekday = s.libraryWeekday(_weekdays[target.weekday - 1]);
    if (days >= 0 && days < 7) return weekday;
    final month = s.recentsMonth(_months[target.month - 1]);
    final sameYear = target.year == today.year;
    final year = '${target.year}';
    if (monthFirst ?? deviceWritesMonthFirst) {
      return sameYear ? s.recentsDateMonthFirst(weekday, month, target.day) : s.recentsDateMonthFirstYear(weekday, month, target.day, year);
    }
    return sameYear ? s.recentsDateDayFirst(weekday, month, target.day) : s.recentsDateDayFirstYear(weekday, month, target.day, year);
  }

  /// J2K's `timeSpanFromNow`: "5 minutes ago", "yesterday" (iOS `RelativeDateTimeFormatter`, `.full`, `.named`).
  static String timeSpan(Millis millis, {DateTime? now, L10n? l10n}) {
    if (millis <= 0) return '';
    return RelativeDateText.format(dateOf(millis), now ?? DateTime.now(), l10n: l10n);
  }

  /// The chapter number for "Last read chapter 11", or the name when it has no number.
  static String lastReadText(ChapterRecord chapter, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    if (chapter.chapterNumber <= 0) return s.recentsLastReadName(chapter.name);
    final n = chapter.chapterNumber;
    final text = n == n.roundToDouble() ? '${n.round()}' : _trimZeros(n.toStringAsFixed(2));
    return s.recentsLastReadChapter(text);
  }

  static String _trimZeros(String s) => s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;

  /// The row's text under the chapter name (J2K's `RecentMangaHolder.updateBody`). [showUpdatedTime] is J2K's
  /// "show updated time" for new chapters.
  static String body(RecentItem item, {required bool expanded, bool showUpdatedTime = true, DateTime? now, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final lines = <String>[];
    switch (item.kind) {
      case RecentKind.added:
        lines.add(s.recentsAddedAgo(timeSpan(item.manga.dateAdded, now: now, l10n: s)));
      case RecentKind.update:
        final chapter = item.chapter;
        if (chapter != null && showUpdatedTime) lines.add(s.recentsFetchedAgo(timeSpan(chapter.dateFetch, now: now, l10n: s)));
        if (!expanded && item.extra.isNotEmpty) lines.add(s.recentsAndMore(item.extra.length));
      case RecentKind.read:
        final read = s.recentsReadAgo(timeSpan(item.lastRead ?? 0, now: now, l10n: s));
        final finished = item.lastReadChapter;
        final chapter = item.chapter;
        if (finished != null) {
          lines.add(expanded ? lastReadText(finished, l10n: s) : '$read · ${lastReadText(finished, l10n: s)}');
        } else if (chapter != null && !chapter.read && chapter.pagesLeft > 0) {
          lines.add('$read · ${s.recentsPagesLeft(chapter.pagesLeft)}');
        } else {
          lines.add(read);
        }
    }
    return lines.join('\n');
  }
}

/// Foundation's English relative dates with named forms, in the device's calendar: "5 minutes ago", "in 2 hours",
/// "yesterday", "last week", "last month". The largest calendar unit that differs is said (calendar months and
/// years, not 30 or 365 days), as `RelativeDateTimeFormatter` (`.full`, `.named`) does; [rounded] rounds that unit
/// to the nearest one, as `Date.formatted(.relative(presentation: .named))` does.
abstract final class RelativeDateText {
  static String format(DateTime date, DateTime now, {bool rounded = false, L10n? l10n}) {
    final (unit, value) = _largest(now, date, rounded: rounded);
    return _say(l10n ?? currentL10n(), unit, value);
  }

  static const _names = ['year', 'month', 'week', 'day', 'hour', 'minute', 'second'];

  /// The largest non-zero unit between [from] and [to] (Foundation's `dateComponents([.year, .month, .weekOfMonth,
  /// .day, .hour, .minute, .second], from:to:)`), signed: negative in the past.
  static (int, int) _largest(DateTime from, DateTime to, {required bool rounded}) {
    final sign = to.isBefore(from) ? -1 : 1;
    bool passes(DateTime d) => sign > 0 ? d.isAfter(to) : d.isBefore(to);
    var months = 0;
    // Whole months first (years are 12 of them), then days from there.
    var years = 0;
    while (!passes(_addMonths(from, (years + 1) * 12 * sign))) {
      years++;
    }
    months = years * 12;
    while (months < years * 12 + 11 && !passes(_addMonths(from, (months + 1) * sign))) {
      months++;
    }
    final base = _addMonths(from, months * sign);
    var days = 0;
    while (days < 31 && !passes(_addDays(base, (days + 1) * sign))) {
      days++;
    }
    final rest = to.difference(_addDays(base, days * sign)).abs();
    final parts = [
      years,
      months - years * 12,
      days ~/ 7,
      days % 7,
      rest.inHours,
      rest.inMinutes % 60,
      rest.inSeconds % 60,
    ];
    for (var unit = 0; unit < parts.length; unit++) {
      if (parts[unit] == 0) continue;
      var value = parts[unit];
      if (rounded) {
        // To the nearest: one more of the unit when that lands closer to the date.
        final at = _add(from, unit, value * sign);
        final next = _add(from, unit, (value + 1) * sign);
        if (next.difference(to).abs() < to.difference(at).abs()) value++;
      }
      return (unit, value * sign);
    }
    return (6, 0);
  }

  static DateTime _add(DateTime date, int unit, int value) => switch (unit) {
        0 => _addMonths(date, value * 12),
        1 => _addMonths(date, value),
        2 => _addDays(date, value * 7),
        3 => _addDays(date, value),
        4 => date.add(Duration(hours: value)),
        5 => date.add(Duration(minutes: value)),
        _ => date.add(Duration(seconds: value)),
      };

  /// Calendar months, the day clamped to the month's last (Foundation: 31 January plus a month is 28 February).
  static DateTime _addMonths(DateTime date, int months) {
    final index = date.year * 12 + date.month - 1 + months;
    final year = index ~/ 12;
    final month = index % 12 + 1;
    final last = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, date.day > last ? last : date.day, date.hour, date.minute, date.second,
        date.millisecond, date.microsecond);
  }

  static DateTime _addDays(DateTime date, int days) => DateTime(
      date.year, date.month, date.day + days, date.hour, date.minute, date.second, date.millisecond, date.microsecond);

  /// ICU's English long forms, with the named ones for -1, 0 and 1.
  static String _say(L10n s, int unit, int value) {
    final name = _names[unit];
    switch ((unit, value)) {
      case (6, 0):
        return s.recentsRelativeNow;
      case (3, -1):
        return s.recentsRelativeYesterday;
      case (3, 0):
        return s.recentsRelativeToday;
      case (3, 1):
        return s.recentsRelativeTomorrow;
      case (< 3, -1):
        return s.recentsRelativeLast(name);
      case (_, 0):
        return s.recentsRelativeThis(name);
      case (< 3, 1):
        return s.recentsRelativeNext(name);
    }
    final n = value.abs();
    final ago = value < 0;
    return switch (unit) {
      0 => ago ? s.recentsYearsAgo(n) : s.recentsInYears(n),
      1 => ago ? s.recentsMonthsAgo(n) : s.recentsInMonths(n),
      2 => ago ? s.recentsWeeksAgo(n) : s.recentsInWeeks(n),
      3 => ago ? s.recentsDaysAgo(n) : s.recentsInDays(n),
      4 => ago ? s.recentsHoursAgo(n) : s.recentsInHours(n),
      5 => ago ? s.recentsMinutesAgo(n) : s.recentsInMinutes(n),
      _ => ago ? s.recentsSecondsAgo(n) : s.recentsInSeconds(n),
    };
  }
}

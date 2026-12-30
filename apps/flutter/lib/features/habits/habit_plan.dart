/// Today's reading plan and streak (iOS `HabitPlan`, `HabitStore`; `docs/reading-plan.md`): worked out from the Binge
/// queue, the chapters finished today and the days met, and kept live from the database.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../l10n/l10n.dart';
import '../recents/recents_logic.dart';
import 'habit_dates.dart';
import 'habit_logic.dart';
import 'habit_settings.dart';
import 'personal_store.dart';
import 'reading_plan.dart';

/// The first unread chapter in reading order (iOS `UpNextLogic.nextChapter(in:)`); [chapters] are in source order
/// (newest first).
ChapterRecord? nextUnreadChapter(List<ChapterRecord> chapters) {
  final reading = [...chapters]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
  for (final c in reading) {
    if (!c.read) return c;
  }
  return null;
}

/// One queued series in today's plan, with where it is and where to read next.
class PlanRow {
  const PlanRow({required this.key, required this.manga, required this.done, required this.target, this.nextChapterId});

  final SeriesKey key;
  final MangaRecord manga;
  final int done;
  final int target;

  /// The series' next unread chapter, for "Next in your plan".
  final int? nextChapterId;

  bool get finished => done >= target;
}

class HabitPlan {
  const HabitPlan({
    this.rows = const [],
    this.skipped = const [],
    this.done = 0,
    this.target = 0,
    this.goalMet = false,
    this.streak = const PlanStreak(),
    this.day = '',
  });

  /// Today's rows in queue order; empty unless the goal is the queue's plan.
  final List<PlanRow> rows;

  /// Series with nothing left to read, whose count has left the total.
  final List<SeriesKey> skipped;

  /// Chapters of the plan read and wanted today (queue mode), or finished and the goal (number mode).
  final int done;
  final int target;
  final bool goalMet;
  final PlanStreak streak;

  /// The local day this was worked out for.
  final String day;

  double get fraction => target > 0 ? (done / target).clamp(0, 1).toDouble() : 0;

  /// Whether [goalMet] was worked out for today (a day turned over since means it needs refreshing).
  bool isFresh(DateTime now) => day == ReadingPlan.localDay(now);

  /// "14 / 24".
  String get todayText => '$done / $target';

  String get streakText => currentL10n().habitsDayCount(streak.current);

  String get bestText => currentL10n().habitsDayCount(streak.longest);

  PlanRow? row(SeriesKey series) {
    for (final r in rows) {
      if (r.key == series) return r;
    }
    return null;
  }

  /// The first row after [series] still short of its count, wrapping round; never [series] itself.
  PlanRow? nextRow(SeriesKey series) {
    final index = rows.indexWhere((r) => r.key == series);
    if (index < 0) {
      for (final r in rows) {
        if (!r.finished && r.nextChapterId != null) return r;
      }
      return null;
    }
    final ordered = [...rows.sublist(index + 1), ...rows.sublist(0, index)];
    for (final r in ordered) {
      if (!r.finished && r.nextChapterId != null) return r;
    }
    return null;
  }

  /// Works out the plan as of [now].
  static HabitPlan compute({
    required StatsRepository stats,
    required MangaRepository mangas,
    required ChaptersOf chaptersOf,
    required HabitSettingsState settings,
    required PersonalState personal,
    required DateTime now,
  }) {
    final today = ReadingPlan.localDay(now);
    if (!settings.goalEnabled) return HabitPlan(day: today);
    final summary = HabitSummary(finishTimes: stats.finishTimes(), now: now, goal: settings.activeGoal);
    var rows = <PlanRow>[];
    var skipped = <SeriesKey>[];
    int done, target;
    bool met;
    if (settings.queueMode) {
      final entries = <PlanQueueEntry>[];
      final found = <SeriesKey, (MangaRecord, ChapterRecord?)>{};
      for (final key in personal.queue) {
        final count = personal.dailyCount(key);
        if (count == null) continue;
        var left = 0;
        final source = key.source, url = key.url;
        final manga = source == null || url == null ? null : mangas.byUrl(url, source);
        final id = manga?.id;
        if (manga != null && id != null) {
          final visible = visibleChapters(chaptersOf(id), manga);
          left = visible.where((c) => !c.read).length;
          found[key] = (manga, nextUnreadChapter(visible));
        }
        entries.add(PlanQueueEntry(series: key.rawValue, dailyCount: count, left: left));
      }
      final (start, end) = ReadingDay.range(now);
      final progress = ReadingPlan.planProgress(
        queue: entries,
        finishedToday: [
          for (final f in stats.planFinishes(start, end))
            PlanFinished(series: SeriesKey.of(f.source, f.mangaUrl).rawValue, chapter: f.chapterUrl),
        ],
      );
      for (final row in progress.rows) {
        final key = SeriesKey(row.series);
        final hit = found[key];
        if (hit == null) continue;
        rows.add(PlanRow(key: key, manga: hit.$1, done: row.done, target: row.target, nextChapterId: hit.$2?.id));
      }
      skipped = [for (final s in progress.skipped) SeriesKey(s)];
      done = progress.done;
      target = progress.target;
      met = progress.met;
    } else {
      done = summary.today;
      target = summary.goal ?? 0;
      met = summary.goalMet;
      rows = const [];
    }
    final metDays = <String>{...settings.metDays};
    if (met) metDays.add(today);
    final goal = summary.goal;
    if (!settings.queueMode && goal != null) {
      // Number mode counts every day whose chapters reached the goal, as it always has.
      for (final e in summary.perDay.entries) {
        if (e.value >= goal) metDays.add(ReadingPlan.localDay(e.key));
      }
    }
    return HabitPlan(
      rows: rows,
      skipped: skipped,
      done: done,
      target: target,
      goalMet: met,
      streak: ReadingPlan.streak(now: now, metDays: metDays),
      day: today,
    );
  }
}

typedef ChaptersOf = List<ChapterRecord> Function(int mangaId);

/// The plan, live: recomputed when chapters are finished or read, the queue or the settings change.
final habitPlanProvider = StreamProvider<HabitPlan>((ref) {
  final settings = ref.watch(habitSettingsProvider);
  final personal = ref.watch(personalProvider);
  final db = ref.watch(databaseProvider);
  final stats = ref.watch(statsRepositoryProvider);
  final mangas = ref.watch(mangaRepositoryProvider);
  final chapters = ref.watch(chapterRepositoryProvider);
  return db.watch({'chapter_finishes', 'chapters', 'mangas', 'history'}, () {
    final plan = HabitPlan.compute(
      stats: stats,
      mangas: mangas,
      chaptersOf: chapters.chaptersOf,
      settings: settings,
      personal: personal,
      now: DateTime.now(),
    );
    if (plan.goalMet && !settings.metDays.contains(plan.day)) {
      unawaited(ref.read(habitSettingsProvider.notifier).addMetDay(plan.day));
    }
    return plan;
  });
});

/// Chapters finished per day, live (the "today" pill, the heatmap).
final finishTimesProvider = StreamProvider<List<Millis>>((ref) {
  final stats = ref.watch(statsRepositoryProvider);
  return ref.watch(databaseProvider).watch({'chapter_finishes'}, stats.finishTimes);
});

/// Today's count and the goal streak.
final habitSummaryProvider = Provider<HabitSummary>((ref) {
  final times = ref.watch(finishTimesProvider).value ?? const <Millis>[];
  final goal = ref.watch(habitSettingsProvider.select((s) => s.activeGoal));
  return HabitSummary(finishTimes: times, now: DateTime.now(), goal: goal);
});

/// Active reading time per local day from [since] ("2026-01-01"), live.
final readingTimesProvider = StreamProvider.family<Map<String, Millis>, String>((ref, since) {
  final stats = ref.watch(statsRepositoryProvider);
  return ref.watch(databaseProvider).watch({'reading_days'}, () => stats.readingTimes(since: since));
});

/// Series the reader chose to keep reading today, so the nudge leaves them alone.
class KeptReadingNotifier extends Notifier<({String day, Set<SeriesKey> keys})> {
  @override
  ({String day, Set<SeriesKey> keys}) build() => (day: ReadingPlan.localDay(DateTime.now()), keys: const {});

  Set<SeriesKey> get today {
    final day = ReadingPlan.localDay(DateTime.now());
    return state.day == day ? state.keys : const {};
  }

  void keepReading(SeriesKey series) =>
      state = (day: ReadingPlan.localDay(DateTime.now()), keys: {...today, series});
}

final keptReadingProvider = NotifierProvider<KeptReadingNotifier, ({String day, Set<SeriesKey> keys})>(KeptReadingNotifier.new);

/// The end-of-chapter nudge (`docs/reading-plan.md`, behaviour 4): a series that reached its count today says so,
/// offers the next series in the plan, and lets you keep reading.
class PlanNudge {
  const PlanNudge({required this.series, required this.title, required this.done, required this.today, this.next});
  final SeriesKey series;
  final String title;

  /// Chapters of this series read today.
  final int done;
  final String today;
  final PlanRow? next;
}

/// The nudge for [manga], or null: not in the plan, still short of its count, already told to keep reading, or in
/// number mode.
PlanNudge? planNudge(HabitPlan plan, HabitSettingsState settings, Set<SeriesKey> kept, MangaRecord? manga) {
  if (manga == null || !settings.queueMode) return null;
  final key = SeriesKey.manga(manga);
  final row = plan.row(key);
  if (row == null || !row.finished || kept.contains(key)) return null;
  return PlanNudge(series: key, title: manga.title, done: row.done, today: plan.todayText, next: plan.nextRow(key));
}

/// What a finished chapter leads to in the reader: the "Chapter 7 today" note (with the goal on) and the nudge when
/// the series reached its count. Call after the chapter was finished; reads the live plan.
({String? toast, PlanNudge? nudge}) afterFinishing(
  WidgetRef ref, {
  required MangaRecord? manga,
  required bool wantsToast,
}) {
  final settings = ref.read(habitSettingsProvider);
  final plan = ref.read(habitPlanProvider).value ?? const HabitPlan();
  String? text;
  if (wantsToast && settings.goalEnabled && settings.readerToast) {
    text = settings.queueMode
        ? HabitSummary.toastText(today: plan.done, goal: plan.target)
        : HabitSummary.toastText(today: ref.read(habitSummaryProvider).today, goal: settings.activeGoal);
  }
  final kept = ref.read(keptReadingProvider.notifier).today;
  return (toast: text, nudge: planNudge(plan, settings, kept, manga));
}

/// A series personal data names, found in the database: library series with their counts, others (queued or listed
/// from a source) with the stored manga only.
class ResolvedSeries {
  const ResolvedSeries({required this.key, required this.manga, this.unread});

  final SeriesKey key;
  final MangaRecord manga;

  /// Unread chapters, when the series is in the library.
  final int? unread;

  String? get subtitle {
    final u = unread;
    if (u == null) return null;
    return u == 0 ? currentL10n().habitsAllCaughtUp : currentL10n().habitsUnreadCount(u);
  }

  /// Looks up [keys] in the library, then the database; unknown ones are left out.
  static Map<SeriesKey, ResolvedSeries> load(List<SeriesKey> keys, List<LibraryManga> library, MangaRepository mangas) {
    if (keys.isEmpty) return const {};
    final found = <SeriesKey, ResolvedSeries>{};
    for (final item in library) {
      final key = SeriesKey.manga(item.manga);
      found[key] = ResolvedSeries(key: key, manga: item.manga, unread: item.unread);
    }
    for (final key in keys.toSet()) {
      if (found.containsKey(key)) continue;
      final source = key.source, url = key.url;
      if (source == null || url == null) continue;
      final manga = mangas.byUrl(url, source);
      if (manga != null) found[key] = ResolvedSeries(key: key, manga: manga);
    }
    return found;
  }
}

/// Everything the [ResolvedSeries] of [keys] need, as one provider argument.
final resolvedSeriesProvider = Provider.family<Map<SeriesKey, ResolvedSeries>, List<SeriesKey>>((ref, keys) {
  final library = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
  return ResolvedSeries.load(keys, library, ref.watch(mangaRepositoryProvider));
});

/// Local day "2026-11-14" for a [DateTime].
String dayKey(DateTime d) => ReadingDay.key(d);

/// Shown as the pill's second line: "3 chapters · 24m", "7/10 chapters · 1h 5m", or "Nothing yet".
String todayFigures({required HabitSummary summary, required HabitPlan plan, required bool queueMode, required int timeToday}) {
  final l10n = currentL10n();
  final String chapters;
  if (queueMode) {
    chapters = l10n.habitsFiguresOfChapters(plan.done, plan.target);
  } else if (summary.goal != null) {
    chapters = l10n.habitsFiguresOfChapters(summary.today, summary.goal!);
  } else if (summary.today > 0) {
    chapters = l10n.habitsChapterCount(summary.today);
  } else {
    chapters = l10n.habitsNothingYet;
  }
  if (timeToday < 60000) return chapters;
  return l10n.habitsFiguresWithTime(chapters, seriesDurationText(timeToday ~/ 1000));
}

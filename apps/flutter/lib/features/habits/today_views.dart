/// Today's reading near the top of Library and Recents, the pick-up-again row, the catch-up banner, the recap card
/// and the reader's end-of-chapter nudge (iOS `TodayViews`, `CatchUpViews`, `PlanNudge`, `RecapReadyCard`).
library;

import '../../design/widgets/glass.dart' show FloatingBannerSurface;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/off_main_read.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../data/db/yorin_database.dart';
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../library/title_aliases.dart' show titleAliasesProvider;
import '../../l10n/l10n.dart';
import '../recents/recents_logic.dart';
import 'binge_queue_screen.dart';
import 'day_chapters_screen.dart';
import 'habit_dates.dart';
import 'habit_logic.dart';
import 'habit_open.dart';
import 'habit_plan.dart';
import 'habit_settings.dart';
import 'habit_widgets.dart';
import 'habits_navigation.dart';
import 'recap_models.dart';
import '../../design/widgets/page_sheet.dart';

/// Today's reading: a ring (with a daily goal) or a book, "Today" over the chapters read and the time spent, and
/// the goal streak. Tapping it opens today's chapters (or today's plan) in a full-screen page.
class TodayPill extends ConsumerWidget {
  const TodayPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final summary = ref.watch(habitSummaryProvider);
    final plan = ref.watch(habitPlanProvider).value ?? const HabitPlan();
    final settings = ref.watch(habitSettingsProvider);
    final queueMode = settings.queueMode;
    final todayKey = ReadingDay.key(DateTime.now());
    final timeToday = ref.watch(readingTimesProvider(todayKey)).value?[todayKey] ?? 0;
    final card = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(card);
    final double? progress = queueMode ? plan.fraction : (summary.goal == null ? null : summary.progress);
    final showStreak = (queueMode || summary.goal != null) && plan.streak.current > 0;
    final label = queueMode
        ? context.l10n.habitsPlanPillLabel(plan.done, context.l10n.habitsChapterCount(plan.target))
        : summary.goal == null
            ? context.l10n.habitsReadTodayLabel(context.l10n.habitsChapterCount(summary.today))
            : context.l10n.habitsReadTodayGoalLabel(context.l10n.habitsChapterCount(summary.today), summary.goal!);
    return PressableCard(
      semanticLabel: label,
      onTap: () => showPageSheet<void>(
        context,
        (_) => queueMode ? const BingeQueueScreen(todayList: true, inSheet: true) : DayChaptersScreen(day: DateTime.now(), inSheet: true),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
        decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            _badge(progress, accent),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.l10n.habitsToday, style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
                Text(
                  todayFigures(summary: summary, plan: plan, queueMode: queueMode, timeToday: timeToday),
                  style: IosType.subheadline.semibold.tabular.copyWith(color: palette.onSurface),
                ),
              ],
            ),
            if (showStreak)
              Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: ShapeDecoration(color: HabitColors.orange.withValues(alpha: 0.14), shape: const StadiumBorder()),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    const Icon(CupertinoIcons.flame_fill, size: 12, color: HabitColors.orange),
                    Text('${plan.streak.current}', style: IosType.footnote.bold.tabular.copyWith(color: HabitColors.orange)),
                  ],
                ),
              ),
            Icon(CupertinoIcons.chevron_right, size: 11, color: palette.secondaryText.withValues(alpha: 0.6)),
          ],
        ),
      ),
    );
  }

  /// The goal ring with a book inside, or the book alone without a goal.
  Widget _badge(double? progress, Color accent) {
    final done = progress != null && progress >= 1;
    return SizedBox(
      width: 34,
      height: 34,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), shape: BoxShape.circle)),
          if (progress != null)
            Padding(
              padding: const EdgeInsets.all(3),
              child: RingChart(fraction: progress, color: done ? HabitColors.orange : accent, stroke: 3, size: 28),
            ),
          Icon(done ? CupertinoIcons.checkmark : CupertinoIcons.book_fill, size: 13, color: done ? HabitColors.orange : accent),
        ],
      ),
    );
  }
}

/// Bumps when one of [tables] changes. A cheap trigger for the providers below: they used to watch
/// [recentHistoryProvider], which re-ran the whole grouped-history query on every change only to be ignored.
final _tablesTick = StreamProvider.family<int, String>((ref, tables) {
  final watched = tables.split(',').toSet();
  var n = 0;
  return ref.watch(databaseProvider).watch(watched, () => n++);
});

/// Every library series' last read, live. The query groups the whole history and runs again after each write to the
/// chapters (reading progress, every few seconds, while Recents is open under the reader): on a background isolate.
final _seriesLastReadProvider = StreamProvider<List<SeriesLastRead>>(
  (ref) => watchOffMainIsolate(ref.watch(databaseProvider), const {'history', 'chapters', 'mangas'}, null, _readSeriesLastRead),
);

List<SeriesLastRead> _readSeriesLastRead(YorinDatabase db, void _) => StatsRepository(db).seriesLastRead();

/// Series left for a month with unread chapters, most recently left first, for Recents' "Pick up again" row.
final pickUpAgainProvider = Provider<List<SeriesLastRead>>((ref) {
  final hidden = ref.watch(catchUpHiddenProvider);
  final all = ref.watch(_seriesLastReadProvider).value ?? const <SeriesLastRead>[];
  final now = DateTime.now();
  final due = [for (final s in all) if (CatchUp.isDue(s, now: now, hidden: hidden)) s];
  // Most recently left first: the likeliest to pick up again.
  return due.reversed.take(10).toList();
});

/// The top of Library and Recents: the "today" pill, and in Recents, series to pick up again.
class HabitsHeader extends ConsumerWidget {
  const HabitsHeader({
    super.key,
    this.showsPickUpAgain = false,
    this.showsToday,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
  });

  final bool showsPickUpAgain;

  /// Around the pill and the row when either shows (Recents' list row has 2 above and 6 below).
  final EdgeInsetsGeometry padding;

  /// Recents' Today's reading option; null (Library) shows the pill only with the daily goal on.
  final bool? showsToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(habitSettingsProvider);
    final stalled = showsPickUpAgain && settings.pickUpAgain ? ref.watch(pickUpAgainProvider) : const <SeriesLastRead>[];
    final showToday = showsToday ?? settings.goalEnabled;
    if (!showToday && stalled.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          if (showToday) const TodayPill(),
          if (stalled.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Icon(CupertinoIcons.arrow_uturn_right, size: 14, color: palette.secondaryText),
                    Text(context.l10n.habitsPickUpAgain, style: IosType.subheadline.semibold.copyWith(color: palette.secondaryText)),
                  ],
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(spacing: 10, children: [for (final s in stalled) _PickUpCard(series: s)]),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PickUpCard extends ConsumerWidget {
  const _PickUpCard({required this.series});

  final SeriesLastRead series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final title = ref.watch(titleAliasesProvider).display(series.manga.title);
    // iOS `card(_:)`: `.padding(8).themedCard()`, so 8 + the card's own 16 around a 36x52 cover and a text column at
    // most 140 wide. Its own size, not the full-width [HabitCard]: inside the horizontal scroll an infinite width
    // broke the row's layout and drew every card on top of the first one (titles garbled together).
    return PressableCard(
      onTap: () => openSeries(context, series.manga),
      semanticLabel: '$title, ${CatchUp.text(series)}',
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: ShapeDecoration(
          color: palette.card(dark: context.isDark),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            SizedBox(
              width: 36,
              height: 52,
              child: CoverImage(
                url: series.manga.thumbnailUrl,
                headers: habitSourceHeaders(ref, series.manga.source),
                radius: 6,
                framed: false,
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.footnote.semibold.copyWith(color: palette.onSurface),
                  ),
                  Text(context.l10n.habitsCatchUpNew(series.unread), maxLines: 1, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// On a series' page, above the read button: "You stopped at Ch. 84 · 23 new since" for a series not opened in a
/// month with unread chapters, to resume or hide. Looked at once per visit.
class CatchUpBanner extends ConsumerStatefulWidget {
  const CatchUpBanner({super.key, required this.mangaId, required this.chapters});

  final int mangaId;
  final List<ChapterRecord> chapters;

  @override
  ConsumerState<CatchUpBanner> createState() => _CatchUpBannerState();
}

class _CatchUpBannerState extends ConsumerState<CatchUpBanner> {
  SeriesLastRead? _series;

  @override
  void initState() {
    super.initState();
    final latest = ref.read(statsRepositoryProvider).seriesLastRead(mangaId: widget.mangaId).firstOrNull;
    if (latest != null && CatchUp.isDue(latest, now: DateTime.now(), hidden: ref.read(catchUpHiddenProvider))) _series = latest;
  }

  /// The chapter stopped at when unfinished, else the next one in reading order.
  void _resume(SeriesLastRead series) {
    ChapterRecord? last;
    for (final c in widget.chapters) {
      if (c.id == series.chapterId) last = c;
    }
    final target = last == null ? null : (last.read ? RecentsLogic.nextChapter(last, widget.chapters) : last);
    final id = target?.id;
    if (id != null) openChapter(context, ref, series.manga, id);
  }

  @override
  Widget build(BuildContext context) {
    final series = _series;
    if (series == null) return const SizedBox.shrink();
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(card);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: FloatingBannerSurface(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            Icon(CupertinoIcons.arrow_turn_up_right, size: 20, color: accent),
            Expanded(child: Text(CatchUp.text(series), maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              onPressed: () {
                ref.read(catchUpHiddenProvider.notifier).hide(series.id, series.lastRead);
                setState(() => _series = null);
              },
              child: Text(context.l10n.habitsHide, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              minimumSize: Size.zero,
              color: palette.primary,
              borderRadius: BorderRadius.circular(16),
              onPressed: () => _resume(series),
              child: Text(context.l10n.habitsResume, style: IosType.footnote.semibold.copyWith(color: palette.onPrimary)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A finished recap to offer in Recents, or null (iOS `RecapReminder.ready`).
final recapReadyProvider = Provider<RecapPeriod?>((ref) {
  ref.watch(_tablesTick('history'));
  final seen = ref.watch(recapsSeenProvider);
  final now = DateTime.now();
  final since = RecapPeriod(RecapKind.month, containing: now).previous().start.millisecondsSinceEpoch;
  final log = ref.read(statsRepositoryProvider).readingLog(since: since);
  return RecapReminder.ready(
    readDates: [for (final e in log) if (e.lastRead > 0) HabitDates.fromMillis(e.lastRead)],
    now: now,
    seen: seen,
  );
});

/// Recents' "Your week recap is ready" card: opens the recap, or is dismissed for good. Shows nothing when no recap
/// is ready.
class RecapReadyCard extends ConsumerWidget {
  const RecapReadyCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(recapReadyProvider);
    if (period == null) return const SizedBox.shrink();
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: HabitCard(
        padding: 12,
        radius: 18,
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: PressableCard(
                semanticLabel: context.l10n.habitsRecapReady(period.kind.noun),
                onTap: () => openRecap(context, period),
                child: Row(
                  spacing: 12,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(11)),
                      child: Icon(period.kind == RecapKind.week ? CupertinoIcons.sparkles : CupertinoIcons.calendar_badge_plus, size: 22, color: palette.onPrimary),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(context.l10n.habitsRecapReady(period.kind.noun), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                          Text(period.title(), style: IosType.caption.copyWith(color: palette.secondaryText)),
                        ],
                      ),
                    ),
                    Icon(CupertinoIcons.chevron_right, size: 13, color: palette.secondaryText),
                  ],
                ),
              ),
            ),
            Semantics(
              button: true,
              label: context.l10n.habitsDismissRecap,
              child: GestureDetector(
                onTap: () => ref.read(recapsSeenProvider.notifier).markSeen(period.key),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
                  child: Icon(CupertinoIcons.xmark, size: 12, color: palette.secondaryText),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card over the bottom of the reader after a series reached its count today.
class PlanNudgeCard extends ConsumerWidget {
  const PlanNudgeCard({super.key, required this.nudge, required this.onDismiss, required this.onOpenNext});

  final PlanNudge nudge;

  /// "Keep reading": hides the card (the series is remembered so it doesn't come back today).
  final VoidCallback onDismiss;

  /// "Next in your plan": the reader closes itself and opens the row's next chapter.
  final void Function(PlanRow next) onOpenNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const white = Color(0xFFFFFFFF);
    final next = nudge.next;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xE0000000),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: white.withValues(alpha: 0.12)),
          ),
          child: DefaultTextStyle(
            style: IosType.body.copyWith(color: white, decoration: TextDecoration.none),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(context.l10n.habitsChapterDone, style: IosType.caption2.bold.copyWith(color: white.withValues(alpha: 0.55), decoration: TextDecoration.none)),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(child: Text(context.l10n.habitsThatsOfToday(nudge.done, nudge.title), style: IosType.title3.bold.copyWith(color: white, decoration: TextDecoration.none))),
                    const SizedBox(width: 8),
                    Text(context.l10n.habitsTodayCount(nudge.today), style: IosType.subheadline.tabular.copyWith(color: white.withValues(alpha: 0.7), decoration: TextDecoration.none)),
                  ],
                ),
                if (next != null && next.nextChapterId != null)
                  GestureDetector(
                    onTap: () => onOpenNext(next),
                    child: Semantics(
                      button: true,
                      label: context.l10n.habitsNextInPlanLabel(next.manga.title, next.target - next.done),
                      excludeSemantics: true,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 3,
                          children: [
                            Text(context.l10n.habitsNextInPlan, style: IosType.caption2.bold.copyWith(color: HabitColors.orange, decoration: TextDecoration.none)),
                            Text(next.manga.title, style: IosType.headline.copyWith(color: white, decoration: TextDecoration.none)),
                            Text(context.l10n.habitsLeftToday(next.target - next.done, next.target), style: IosType.caption.copyWith(color: white.withValues(alpha: 0.7), decoration: TextDecoration.none)),
                          ],
                        ),
                      ),
                    ),
                  ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  minimumSize: const Size.fromHeight(36),
                  color: white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  onPressed: () {
                    ref.read(keptReadingProvider.notifier).keepReading(nudge.series);
                    onDismiss();
                  },
                  child: Text(context.l10n.habitsKeepReading(nudge.title), maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: white)),
                ),
                Text(context.l10n.habitsExtraChaptersCount,
                    style: IosType.caption.copyWith(color: white.withValues(alpha: 0.55), decoration: TextDecoration.none)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

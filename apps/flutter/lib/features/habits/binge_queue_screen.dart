/// The binge queue: series lined up to read next, in the reader's order (iOS `BingeQueueView`). Drag to reorder,
/// swipe to take one out. Finishing a series offers the next one here. With the goal built from the queue
/// (`docs/reading-plan.md`) it also holds each series' chapters a day, today's total and the streak; opened from the
/// Today pill ([todayList]) it is today's list: each row opens that series at its next chapter.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../l10n/l10n.dart';
import '../recents/recents_logic.dart';
import 'habit_open.dart';
import 'habit_plan.dart';
import 'habit_settings.dart';
import 'habit_widgets.dart';
import 'personal_store.dart';
import 'reading_plan.dart';
import '../../design/widgets/bottom_inset.dart';

class BingeQueueScreen extends ConsumerWidget {
  const BingeQueueScreen({super.key, this.todayList = false, this.inSheet = false});

  final bool todayList;
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final settings = ref.watch(habitSettingsProvider);
    final personal = ref.watch(personalProvider);
    final plan = ref.watch(habitPlanProvider).value ?? const HabitPlan();
    final planMode = settings.queueMode;
    final keys = todayList && planMode ? [for (final r in plan.rows) r.key] : personal.queue;
    final resolved = ref.watch(resolvedSeriesProvider(personal.queue));
    final footer = planMode
        ? context.l10n.habitsPlanFooter
        : context.l10n.habitsQueueFooter;
    return InlineTitlePage(
      title: todayList ? context.l10n.habitsTodaysPlan : context.l10n.habitsBingeQueue,
      trailing: inSheet
          ? CupertinoButton(padding: EdgeInsets.zero, minimumSize: Size.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonDone))
          : null,
      child: keys.isEmpty
          ? SingleChildScrollView(
              child: HabitEmpty(
                icon: CupertinoIcons.list_number,
                title: todayList ? context.l10n.habitsNothingLeftToday : context.l10n.habitsNothingQueued,
                message: todayList ? context.l10n.habitsNothingLeftTodayMessage : context.l10n.habitsNothingQueuedMessage,
              ),
            )
          : CustomScrollView(
              slivers: [
                if (planMode && personal.queue.isNotEmpty) SliverToBoxAdapter(child: _Header(plan: plan)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: palette.cardColor(context), borderRadius: BorderRadius.circular(10)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ReorderableList(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: keys.length,
                          onReorderItem: (from, to) {
                            if (todayList && planMode) return;
                            HapticFeedback.selectionClick();
                            ref.read(personalProvider.notifier).moveQueue(from, to);
                          },
                          itemBuilder: (context, index) {
                            final key = keys[index];
                            return Dismissible(
                              key: ValueKey(key.rawValue),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                color: const Color(0xFFFF3B30),
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                child: const Icon(CupertinoIcons.delete, color: Color(0xFFFFFFFF)),
                              ),
                              onDismissed: (_) => ref.read(personalProvider.notifier).removeFromQueue(key),
                              child: _Row(
                                key: ValueKey('row-${key.rawValue}'),
                                index: index,
                                number: index + 1,
                                series: resolved[key],
                                planRow: plan.row(key),
                                planMode: planMode,
                                todayList: todayList,
                                inSheet: inSheet,
                                skipped: plan.skipped.contains(key),
                                count: personal.dailyCount(key),
                                last: index == keys.length - 1,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 8, 32, 32),
                    child: Text(footer, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                  ),
                ),
                const SliverBottomInset(),
              ],
            ),
    );
  }
}

extension on Palette {
  Color cardColor(BuildContext context) => Color.lerp(background, const Color(0xFFFFFFFF), context.isDark ? 0.07 : 0.75)!;
}

/// "Today 14 / 24 · 12 days (best 30)" over a bar.
class _Header extends StatelessWidget {
  const _Header({required this.plan});

  final HabitPlan plan;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: HabitCard(
        padding: 14,
        child: Semantics(
          label: context.l10n.habitsPlanCardLabel(plan.done, context.l10n.habitsChapterCount(plan.target), plan.streakText, plan.streak.longest),
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(context.l10n.habitsToday, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  const SizedBox(width: 8),
                  Text(plan.todayText, style: IosType.title3.bold.tabular.copyWith(color: palette.onSurface)),
                  const Spacer(),
                  if (plan.streak.current > 0 || plan.streak.longest > 0)
                    Row(
                      spacing: 4,
                      children: [
                        const Icon(CupertinoIcons.flame_fill, size: 14, color: HabitColors.orange),
                        Text(context.l10n.habitsStreakBest(plan.streakText, plan.streak.longest), style: IosType.subheadline.semibold.copyWith(color: HabitColors.orange)),
                      ],
                    ),
                ],
              ),
              ProgressBar(value: plan.fraction, color: plan.goalMet ? HabitColors.orange : palette.primary, height: 6),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({
    super.key,
    required this.index,
    required this.number,
    required this.series,
    required this.planRow,
    required this.planMode,
    required this.todayList,
    required this.inSheet,
    required this.skipped,
    required this.count,
    required this.last,
  });

  final int index;
  final int number;
  final ResolvedSeries? series;
  final PlanRow? planRow;
  final bool planMode;
  final bool todayList;
  final bool inSheet;
  final bool skipped;
  final int? count;
  final bool last;

  String? _subtitle(L10n l10n, ResolvedSeries s) {
    if (!planMode) return s.subtitle;
    final row = planRow;
    if (row == null) {
      if (skipped) return l10n.habitsNothingLeftToRead;
      return count == null ? l10n.habitsNotInTodaysPlan : s.subtitle;
    }
    return row.finished ? l10n.habitsRowTodayDone(row.done, row.target) : l10n.habitsRowTodayProgress(row.done, row.target);
  }

  void _open(BuildContext context, WidgetRef ref, ResolvedSeries s) {
    if (inSheet) Navigator.of(context).pop();
    final chapterId = planRow?.nextChapterId;
    if (todayList && chapterId != null) {
      openChapter(context, ref, s.manga, chapterId);
    } else {
      openSeries(context, s.manga);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final s = series;
    final body = s == null
        ? Padding(
            padding: const EdgeInsets.all(16),
            child: Text(context.l10n.habitsSeriesNotFound, style: IosType.body.copyWith(color: palette.secondaryText)),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              spacing: 8,
              children: [
                SizedBox(width: 18, child: Text('$number', style: IosType.footnote.tabular.copyWith(color: palette.secondaryText))),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _open(context, ref, s),
                    child: SeriesRow(title: s.manga.title, sourceId: s.manga.source, coverUrl: s.manga.thumbnailUrl, subtitle: _subtitle(context.l10n, s)),
                  ),
                ),
                if (planMode && !todayList)
                  DailyCountStepper(
                    count: count,
                    title: s.manga.title,
                    onChange: (c) => ref.read(personalProvider.notifier).setDailyCount(s.key, c),
                  ),
                if (!(todayList && planMode))
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(CupertinoIcons.line_horizontal_3, size: 20, color: palette.secondaryText),
                    ),
                  ),
              ],
            ),
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.cardColor(context),
        border: last ? null : Border(bottom: BorderSide(color: palette.separator, width: 0.5)),
      ),
      child: body,
    );
  }
}

/// Chapters a day for a queued series: 1 to 20, or none (not in today's plan).
class DailyCountStepper extends StatelessWidget {
  const DailyCountStepper({super.key, required this.count, required this.title, required this.onChange});

  final int? count;
  final String title;
  final void Function(int?) onChange;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final c = count;
    Widget button(IconData icon, String label, VoidCallback? onTap) => Semantics(
          button: true,
          label: label,
          enabled: onTap != null,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              width: 32,
              height: 36,
              child: Icon(icon, size: 22, color: onTap == null ? palette.secondaryText.withValues(alpha: 0.4) : palette.primary),
            ),
          ),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          CupertinoIcons.minus_circle,
          context.l10n.habitsFewerChaptersADayFor(title),
          c == null ? null : () => onChange(c > ReadingPlan.countMin ? c - 1 : null),
        ),
        if (c != null)
          SizedBox(
            width: 22,
            child: Semantics(
              label: context.l10n.habitsChaptersADayCount(c),
              excludeSemantics: true,
              child: Text('$c', textAlign: TextAlign.center, style: IosType.subheadline.semibold.tabular.copyWith(color: palette.onSurface)),
            ),
          ),
        button(
          CupertinoIcons.add_circled,
          context.l10n.habitsMoreChaptersADayFor(title),
          c == ReadingPlan.countMax ? null : () => onChange(((c ?? 0) + 1).clamp(ReadingPlan.countMin, ReadingPlan.countMax)),
        ),
      ],
    );
  }
}

/// At the end of a series' last chapter: the next queued series with chapters left, opened at its next chapter
/// (iOS `QueueNextOffer`).
class QueueNextOffer extends ConsumerWidget {
  const QueueNextOffer({super.key, required this.manga});

  final MangaRecord? manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = manga;
    if (current == null) return const SizedBox.shrink();
    final queue = ref.watch(personalProvider.select((p) => p.queue));
    final me = SeriesKey.manga(current);
    if (!queue.any((k) => k != me)) return const SizedBox.shrink();
    final mangas = ref.read(mangaRepositoryProvider);
    final chapters = ref.read(chapterRepositoryProvider);
    final found = <SeriesKey, (MangaRecord, ChapterRecord)>{};
    for (final key in queue) {
      if (key == me) continue;
      final source = key.source, url = key.url;
      final m = source == null || url == null ? null : mangas.byUrl(url, source);
      final id = m?.id;
      if (m == null || id == null) continue;
      final next = nextUnreadChapter(visibleChapters(chapters.chaptersOf(id), m));
      if (next != null) found[key] = (m, next);
    }
    final nextKey = BingeQueueLogic.next(me, queue, hasChaptersLeft: found.containsKey);
    final hit = nextKey == null ? null : found[nextKey];
    if (hit == null) return const SizedBox.shrink();
    final palette = context.palette;
    return CupertinoButton(
      color: palette.primary,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      minimumSize: Size.zero,
      borderRadius: BorderRadius.circular(18),
      onPressed: () {
        HapticFeedback.mediumImpact();
        openChapter(context, ref, hit.$1, hit.$2.id!);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(CupertinoIcons.play_fill, size: 12, color: palette.onPrimary),
          Flexible(
            child: Text(context.l10n.habitsNextInQueue(hit.$1.title), maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.semibold.copyWith(color: palette.onPrimary)),
          ),
        ],
      ),
    );
  }
}

/// A button on the details page that adds or removes a series from the queue (iOS `BingeQueueButton`).
class BingeQueueButton extends ConsumerWidget {
  const BingeQueueButton({super.key, required this.manga});

  final MangaRecord manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = SeriesKey.manga(manga);
    final queued = ref.watch(personalProvider.select((p) => p.isQueued(key)));
    final palette = context.palette;
    return CupertinoButton(
      padding: const EdgeInsets.all(7),
      minimumSize: Size.zero,
      color: palette.primary.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(8),
      onPressed: () {
        HapticFeedback.selectionClick();
        ref.read(personalProvider.notifier).toggleQueued(key);
      },
      child: Icon(
        queued ? CupertinoIcons.text_badge_minus : CupertinoIcons.text_badge_plus,
        size: 18,
        color: palette.primary,
        semanticLabel: queued ? context.l10n.habitsRemoveFromQueue : context.l10n.habitsAddToQueue,
      ),
    );
  }
}

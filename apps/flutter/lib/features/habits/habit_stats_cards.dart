/// The stats page's habit cards (iOS `HabitStatsCards`): a calendar heatmap of chapters finished (tap a day for its
/// chapters), active reading time today and per day, and the way to the year in review.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'habit_logic.dart';
import 'habit_plan.dart';
import 'habit_widgets.dart';
import 'habits_navigation.dart';

class HabitStatsCards extends ConsumerWidget {
  const HabitStatsCards({super.key});

  static const weekCount = 26;
  static const chartDays = 14;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(habitSummaryProvider);
    final start = HabitDates.addDays(DateTime.now(), -(chartDays - 1));
    final times = ref.watch(readingTimesProvider(ReadingDay.key(start))).value ?? const {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 22,
      children: [_heatmap(context, summary), _time(context, times)],
    );
  }

  Color _level(BuildContext context, int level) {
    final palette = context.palette;
    if (level == 0) return palette.onSurface.withValues(alpha: 0.08);
    return palette.primary.withValues(alpha: const [0, 0.3, 0.5, 0.75, 1][level].toDouble());
  }

  Widget _heatmap(BuildContext context, HabitSummary summary) {
    final palette = context.palette;
    final weeks = HeatmapGrid.weeks(count: weekCount, today: DateTime.now());
    final now = DateTime.now();
    return HabitSection(
      title: context.l10n.habitsReadingCalendar,
      icon: CupertinoIcons.calendar,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  for (final week in weeks)
                    Column(
                      spacing: 3,
                      children: [
                        for (final day in week)
                          Semantics(
                            button: true,
                            label: context.l10n.habitsDayYear(HabitDates.monthDay(day), '${day.year}'),
                            value: context.l10n.habitsChapterCount(summary.perDay[day] ?? 0),
                            child: GestureDetector(
                              onTap: () => openReadingDay(context, day),
                              child: Container(
                                width: 13,
                                height: 13,
                                decoration: BoxDecoration(
                                  color: _level(context, HeatmapGrid.level(summary.perDay[day] ?? 0)),
                                  borderRadius: BorderRadius.circular(3),
                                  border: HabitDates.sameDay(day, now) ? Border.all(color: palette.onSurface.withValues(alpha: 0.5)) : null,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            DefaultTextStyle(
              style: IosType.caption2.copyWith(color: palette.secondaryText),
              child: Row(
                spacing: 4,
                children: [
                  Text(context.l10n.habitsLess),
                  for (var l = 0; l < 5; l++)
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: _level(context, l), borderRadius: BorderRadius.circular(2))),
                  Text(context.l10n.habitsMore),
                  const Spacer(),
                  // Flexible, so a narrow card shortens the link instead of overflowing.
                  Flexible(
                    child: GestureDetector(
                      onTap: () => openYearInReview(context, now.year),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Icon(CupertinoIcons.sparkles, size: 12, color: palette.primary),
                          Flexible(
                            child: Text(
                              context.l10n.habitsYearInReview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.caption.semibold.copyWith(color: palette.primary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _time(BuildContext context, Map<String, Millis> times) {
    final palette = context.palette;
    final today = HabitDates.startOfDay(DateTime.now());
    final days = [for (var back = chartDays - 1; back >= 0; back--) HabitDates.addDays(today, -back)];
    final minutes = [for (final d in days) (times[ReadingDay.key(d)] ?? 0) / 60000];
    final todayTime = times[ReadingDay.key(today)] ?? 0;
    return HabitSection(
      title: context.l10n.habitsReadingTime,
      icon: CupertinoIcons.timer,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: 6,
              children: [
                Text(durationText(todayTime), style: IosType.title3.bold.tabular.copyWith(color: palette.onSurface)),
                Text(context.l10n.habitsTodayLower, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              ],
            ),
            BarsChart(
              values: minutes,
              color: palette.primary,
              height: 120,
              radius: 3,
              yLabel: context.l10n.habitsMinutesAxis,
              labels: dayNumberLabels(days),
              labelEvery: 2,
            ),
            Text(
              context.l10n.habitsReadingTimeFooter,
              style: IosType.caption2.copyWith(color: palette.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

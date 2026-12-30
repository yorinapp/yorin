/// The stats page's insight cards (iOS `ReadingInsightsCards`): habits (longest binge, average session), favourite
/// genres, busiest hours and days, chapters per week and the most-read series.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'habit_widgets.dart';
import 'reading_insights.dart';

class ReadingInsightsCards extends StatelessWidget {
  const ReadingInsightsCards({super.key, required this.insights});

  final ReadingInsights insights;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (insights.isEmpty) {
      return HabitSection(
        title: context.l10n.habitsReadingInsights,
        icon: CupertinoIcons.sparkles,
        child: HabitCard(
          child: Row(
            children: [
              Icon(CupertinoIcons.book, size: 16, color: palette.secondaryText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(context.l10n.habitsInsightsEmpty, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 22,
      children: [
        _habits(context),
        if (insights.genres.isNotEmpty) _genres(context),
        _hours(context),
        _weekdays(context),
        _weeks(context),
        if (insights.topSeries.isNotEmpty) _series(context),
      ],
    );
  }

  Widget _habits(BuildContext context) {
    final b = insights.longestBinge;
    return HabitSection(
      title: context.l10n.habitsReadingHabits,
      icon: CupertinoIcons.sparkles,
      child: TileGrid(children: [
        StatTile(
          title: context.l10n.habitsLongestBinge,
          value: b == null ? '—' : context.l10n.habitsChapterCount(b.chapters),
          icon: CupertinoIcons.flame_fill,
          color: HabitColors.orange,
          detail: b == null ? null : bingeDetail(b),
        ),
        StatTile(
          title: context.l10n.habitsAverageSession,
          value: insights.averageSession == null ? '—' : durationText((insights.averageSession! * 1000).round()),
          icon: CupertinoIcons.timer,
          color: HabitColors.blue,
          detail: context.l10n.habitsSessionCount(insights.sessionCount),
        ),
      ]),
    );
  }

  Widget _genres(BuildContext context) {
    final palette = context.palette;
    return HabitSection(
      title: context.l10n.habitsFavouriteGenres,
      icon: CupertinoIcons.smiley,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            _spoken(
              context.l10n.habitsFavouriteGenres,
              insights.genres.map((g) => '${g.name}, ${_genreLabel(g)}').join('; '),
              HBarChart(
                color: palette.primary,
                entries: [
                  for (final g in insights.genres)
                    (
                      name: g.name,
                      value: insights.genresByTime ? g.time / 60000 : g.chapters.toDouble(),
                      label: _genreLabel(g),
                    ),
                ],
              ),
            ),
            Text(
              insights.genresByTime ? context.l10n.habitsByTimeRead : context.l10n.habitsByChaptersRead,
              style: IosType.caption.copyWith(color: palette.secondaryText),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hours(BuildContext context) {
    final palette = context.palette;
    final busiest = insights.busiestHour?.value;
    return HabitSection(
      title: context.l10n.habitsBusiestHours,
      icon: CupertinoIcons.clock,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (busiest != null)
              Text(context.l10n.habitsMostOftenAround(HabitDates.hour(busiest)), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            _spoken(
              context.l10n.habitsChaptersByHour,
              spokenBuckets(insights.hours, HabitDates.hour),
              BarsChart(
                values: [for (final b in insights.hours) b.chapters.toDouble()],
                color: palette.primary,
                highlight: busiest,
                radius: 3,
                labels: [for (var h = 0; h < 24; h++) h % 6 == 0 ? HabitDates.hour(h) : ''],
                labelEvery: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _weekdays(BuildContext context) {
    final palette = context.palette;
    final busiest = insights.busiestWeekday?.value;
    return HabitSection(
      title: context.l10n.habitsBusiestDays,
      icon: CupertinoIcons.calendar,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (busiest != null)
              Text(context.l10n.habitsYourReadingDays(const ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'][(busiest - 1) % 7]), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            _spoken(
              context.l10n.habitsChaptersByWeekday,
              spokenBuckets(insights.weekdays, HabitDates.weekdayName),
              BarsChart(
                values: [for (final b in insights.weekdays) b.chapters.toDouble()],
                color: palette.primary,
                highlight: insights.weekdays.indexWhere((b) => b.value == busiest) < 0 ? null : insights.weekdays.indexWhere((b) => b.value == busiest),
                labels: [for (final b in insights.weekdays) HabitDates.weekdayShort(b.value)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _weeks(BuildContext context) {
    final palette = context.palette;
    final trend = insights.weeklyTrend;
    return HabitSection(
      title: context.l10n.habitsChaptersPerWeek,
      icon: CupertinoIcons.graph_square,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (trend != null)
              Row(
                children: [
                  Icon(trend >= 0 ? CupertinoIcons.arrow_up_right : CupertinoIcons.arrow_down_right, size: 14, color: trend >= 0 ? HabitColors.green : HabitColors.orange),
                  const SizedBox(width: 6),
                  Text(
                    trendText(trend),
                    style: IosType.subheadline.semibold.copyWith(color: trend >= 0 ? HabitColors.green : HabitColors.orange),
                  ),
                ],
              ),
            _spoken(
              context.l10n.habitsChaptersPerWeekLast(ReadingInsights.weeksShown),
              spokenWeeks(insights),
              AreaLineChart(
                values: [for (final w in insights.weeks) w.chapters.toDouble()],
                color: palette.primary,
                labels: [for (final w in insights.weeks) HabitDates.monthDay(w.start)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _series(BuildContext context) {
    final palette = context.palette;
    return HabitSection(
      title: context.l10n.habitsMostRead,
      icon: CupertinoIcons.star,
      child: HabitCard(
        child: Column(
          spacing: 12,
          children: [
            for (var i = 0; i < insights.topSeries.length; i++)
              Row(
                children: [
                  SizedBox(
                    width: 18,
                    child: Text('${i + 1}', style: IosType.subheadline.bold.tabular.copyWith(color: i == 0 ? palette.primary : palette.secondaryText)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(insights.topSeries[i].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(context.l10n.habitsChapterCount(insights.topSeries[i].chapters), style: IosType.subheadline.semibold.tabular.copyWith(color: palette.onSurface)),
                      if (insights.topSeries[i].time >= 60000)
                        Text(durationText(insights.topSeries[i].time), style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// A chart as one VoiceOver element with a label and a spoken value (iOS `.accessibilityElement(children:
  /// .ignore)`, `.accessibilityLabel`, `.accessibilityValue`).
  static Widget _spoken(String label, String value, Widget chart) =>
      Semantics(container: true, label: label, value: value, excludeSemantics: true, child: chart);

  String _genreLabel(InsightGenre g) => insights.genresByTime ? durationText(g.time) : currentL10n().habitsChapterCount(g.chapters);

  /// Only the buckets with reading, busiest first: "22:00, 14 chapters; 21:00, 9 chapters" (at most five).
  static String spokenBuckets(List<InsightBucket> buckets, String Function(int) name) {
    // Ties keep the chart's order (a stable sort, as Swift's).
    final read = [for (final (i, b) in buckets.indexed) if (b.chapters > 0) (i, b)]
      ..sort((a, b) => a.$2.chapters != b.$2.chapters ? b.$2.chapters.compareTo(a.$2.chapters) : a.$1.compareTo(b.$1));
    final l10n = currentL10n();
    return read.take(5).map((e) => l10n.habitsSpokenBucket(name(e.$2.value), l10n.habitsChapterCount(e.$2.chapters))).join('; ');
  }

  /// "40 chapters in total, 6 this week", then the trend when there is one.
  static String spokenWeeks(ReadingInsights insights) {
    final total = insights.weeks.fold<int>(0, (a, w) => a + w.chapters);
    final thisWeek = insights.weeks.isEmpty ? 0 : insights.weeks.last.chapters;
    final l10n = currentL10n();
    var text = l10n.habitsSpokenWeeks(l10n.habitsChapterCount(total), thisWeek);
    final trend = insights.weeklyTrend;
    if (trend != null) text += '. ${trendText(trend)}';
    return text;
  }

  static String trendText(double trend) {
    final percent = (trend.abs() * 100).round();
    return trend >= 0 ? currentL10n().habitsTrendUp(percent) : currentL10n().habitsTrendDown(percent);
  }

  static String bingeDetail(InsightSession s) {
    final day = HabitDates.monthDay(s.start);
    return s.duration >= 60 ? currentL10n().habitsBingeDetail(durationText((s.duration * 1000).round()), day) : day;
  }
}

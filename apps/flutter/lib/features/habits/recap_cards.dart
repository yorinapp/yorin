/// The cards of a recap page, top to bottom (iOS `RecapCards`, `RecapHeroCard`).
library;

import 'dart:async';
import 'dart:isolate';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/off_main_read.dart';
import '../../data/db/providers.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../data/db/yorin_database.dart';
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'habit_open.dart';
import 'habit_widgets.dart';
import 'recap_models.dart';
import 'recap_share.dart';

/// The tables a recap reads.
const recapTables = {'history', 'chapters', 'mangas'};

/// The whole history indexed for recaps. Top-level, so it runs on a background isolate ([readOffMainIsolate]).
RecapLibrary readRecapLibrary(YorinDatabase db) {
  final stats = StatsRepository(db);
  return RecapLibrary(entries: stats.readingSessions(), series: stats.recapSeries());
}

/// The Recaps list: the indexed history and this week's and month's recaps so far.
class RecapsOverview {
  const RecapsOverview({required this.library, required this.current});

  final RecapLibrary library;

  /// This week and this month so far, in [RecapKind] order.
  final List<Recap> current;
}

RecapsOverview _readOverview(YorinDatabase db, DateTime now) {
  final library = readRecapLibrary(db);
  return RecapsOverview(
    library: library,
    current: [for (final k in RecapKind.values) library.recap(RecapPeriod(k, containing: now), now: now)],
  );
}

/// One period's recap, read and worked out in one go (top-level, for the background isolate).
Recap readRecap(YorinDatabase db, ({RecapPeriod period, DateTime now}) a) => readRecapLibrary(db).recap(a.period, now: a.now);

/// Works out [period]'s recap off the UI thread: the history is read (and indexed) on a background isolate, or the
/// recap is worked out there from [library] when the caller has it. A long history took over 100 ms on the UI
/// thread, as the page slid in.
Future<Recap> loadRecap(YorinDatabase db, RecapPeriod period, {RecapLibrary? library, DateTime? now}) async {
  final at = now ?? DateTime.now();
  final path = databaseFilePath(db);
  if (library != null) {
    if (path == null) return library.recap(period, now: at);
    try {
      return await Isolate.run(() => library.recap(period, now: at), debugName: 'recap');
    } catch (_) {
      return library.recap(period, now: at);
    }
  }
  return readOffMainIsolate(db, path, (period: period, now: at), readRecap);
}

/// Calls [onChange] once after a burst of changes to [recapTables] (a library update writes many times); the
/// returned function stops it.
void Function() onRecapTablesChanged(YorinDatabase db, void Function() onChange) {
  Timer? pending;
  final sub = db.changes.where((t) => t.any(recapTables.contains)).listen((_) {
    pending?.cancel();
    pending = Timer(const Duration(milliseconds: 400), onChange);
  });
  return () {
    pending?.cancel();
    unawaited(sub.cancel());
  };
}

/// The Recaps list's data, read off the UI thread, and again after the history changes.
final recapsOverviewProvider = FutureProvider.autoDispose<RecapsOverview>((ref) {
  final db = ref.watch(databaseProvider);
  ref.onDispose(onRecapTablesChanged(db, ref.invalidateSelf));
  return readOffMainIsolate(db, databaseFilePath(db), DateTime.now(), _readOverview);
});

/// The hero card: period, headline, and the three big numbers with their change.
class RecapHeroCard extends StatelessWidget {
  const RecapHeroCard({super.key, required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const white = Color(0xFFFFFFFF);
    final kind = recap.period.kind;
    final headline = recap.headlines.isEmpty ? null : recap.headlines.first;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.primary, Color.lerp(palette.primary, const Color(0xFF000000), 0.45)!],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: -14,
              right: -24,
              child: Icon(headline == null ? CupertinoIcons.sparkles : headlineIcon(headline.icon), size: 110, color: white.withValues(alpha: 0.08)),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: DefaultTextStyle(
                style: const TextStyle(color: white, decoration: TextDecoration.none),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 14,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        Text(kind == RecapKind.week ? context.l10n.habitsWeekRecapEyebrow : context.l10n.habitsMonthRecapEyebrow,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: white.withValues(alpha: 0.85))),
                        if (recap.isInProgress)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: ShapeDecoration(color: white.withValues(alpha: 0.22), shape: const StadiumBorder()),
                            child: Text(context.l10n.habitsInProgress, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(recap.period.title(), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: white.withValues(alpha: 0.85))),
                        if (headline != null)
                          Row(
                            children: [
                              Icon(headlineIcon(headline.icon), size: 20, color: white),
                              const SizedBox(width: 6),
                              Expanded(child: Text(headline.text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
                            ],
                          ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        _figure('${recap.totals.chapters}', context.l10n.habitsUnitChapters(recap.totals.chapters), recap.badge(recap.chaptersChange)),
                        _figure(durationText(recap.totals.time), context.l10n.habitsUnitRead, recap.badge(recap.timeChange)),
                        _figure('${recap.totals.series}', context.l10n.habitsUnitSeries(recap.totals.series), recap.badge(recap.seriesChange)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _figure(String value, String unit, double? change) {
    const white = Color(0xFFFFFFFF);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, maxLines: 1, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
          ),
          Text(unit, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: white.withValues(alpha: 0.8))),
          if (change != null)
            Semantics(
              label: spokenChange(change, recap.period.kind.noun),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: ShapeDecoration(color: white.withValues(alpha: 0.18), shape: const StadiumBorder()),
                child: Text(changeText(change), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }
}

class RecapSections extends ConsumerWidget {
  const RecapSections({super.key, required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 22,
      children: [
        RecapHeroCard(recap: recap),
        if (recap.headlines.length > 1) _highlights(context),
        if (recap.topSeries.isNotEmpty) _topSeries(context, ref),
        _activity(context),
        _timeOfDay(context),
        if (recap.genres.isNotEmpty) _genres(context),
        if (recap.newSeries.isNotEmpty || recap.finished.isNotEmpty) _newAndFinished(context, ref),
        _comparison(context),
      ],
    );
  }

  Widget _highlights(BuildContext context) {
    final palette = context.palette;
    return HabitSection(
      title: context.l10n.habitsHighlights,
      icon: CupertinoIcons.sparkles,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            for (final h in recap.headlines.skip(1))
              Row(
                children: [
                  Icon(headlineIcon(h.icon), size: 16, color: palette.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(h.text, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _topSeries(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return HabitSection(
      title: context.l10n.habitsTopSeries,
      icon: CupertinoIcons.star,
      child: HabitCard(
        padding: 0,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              for (var rank = 0; rank < recap.topSeries.length; rank++)
                () {
                  final series = recap.topSeries[rank];
                  final manga = recap.manga[series.mangaId];
                  final width = rank == 0 ? 112.0 : 92.0;
                  return PressableCard(
                    onTap: () => manga == null ? null : openSeries(context, manga),
                    semanticLabel: context.l10n.habitsTopSeriesRowLabel(rank + 1, series.title, context.l10n.habitsChapterCount(series.chapters)),
                    child: SizedBox(
                      width: width,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Stack(
                            children: [
                              CoverImage(url: manga?.thumbnailUrl, headers: manga == null ? const {} : habitSourceHeaders(ref, manga.source), radius: 10),
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: rank == 0 ? palette.primary : const Color(0x8C000000),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '${rank + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: rank == 0 ? palette.onPrimary : const Color(0xFFFFFFFF),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(series.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
                          Text(context.l10n.habitsChapterCount(series.chapters), style: IosType.caption2.tabular.copyWith(color: palette.secondaryText)),
                        ],
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _activity(BuildContext context) {
    final palette = context.palette;
    final busiest = recap.busiestDay;
    final isWeek = recap.period.kind == RecapKind.week;
    final dates = [for (final d in recap.days) d.date];
    final highlight = busiest == null ? null : recap.days.indexOf(busiest);
    return HabitSection(
      title: context.l10n.habitsDayByDay,
      icon: CupertinoIcons.calendar,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            BarsChart(
              values: [for (final d in recap.days) d.chapters.toDouble()],
              color: palette.primary,
              highlight: highlight,
              height: 130,
              radius: isWeek ? 5 : 2,
              labels: isWeek ? weekdayInitials(dates) : dayNumberLabels(dates),
              labelEvery: isWeek ? 1 : 7,
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                _fact(
                  context,
                  context.l10n.habitsBusiestDay,
                  busiest == null ? '—' : HabitDates.weekdayMonthDay(busiest.date),
                  busiest == null ? null : context.l10n.habitsChapterCount(busiest.chapters),
                  CupertinoIcons.rosette,
                  HabitColors.yellow,
                ),
                _fact(
                  context,
                  context.l10n.habitsLongestStreak,
                  context.l10n.habitsDayCount(recap.longestStreak),
                  context.l10n.habitsDaysRead(recap.days.where((d) => d.chapters > 0).length, recap.days.length),
                  CupertinoIcons.flame_fill,
                  HabitColors.orange,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fact(BuildContext context, String title, String value, String? detail, IconData icon, Color color) {
    final palette = context.palette;
    return Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(icon, size: 15, color: color),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: IosType.caption.copyWith(color: palette.secondaryText)),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                if (detail != null) Text(detail, style: IosType.caption2.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _timeOfDay(BuildContext context) {
    final palette = context.palette;
    final busiest = recap.busiestSlot?.part;
    final most = recap.slots.fold<int>(1, (a, s) => s.chapters > a ? s.chapters : a);
    const icons = {
      TimeOfDayPart.morning: CupertinoIcons.sunrise_fill,
      TimeOfDayPart.afternoon: CupertinoIcons.sun_max_fill,
      TimeOfDayPart.evening: CupertinoIcons.sunset_fill,
      TimeOfDayPart.night: CupertinoIcons.moon_stars_fill,
    };
    return HabitSection(
      title: context.l10n.habitsTimeOfDayTitle,
      icon: CupertinoIcons.clock,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            if (busiest != null)
              Text(context.l10n.habitsMostlyIn(busiest.name), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            for (final slot in recap.slots)
              Semantics(
                label: slot.part.title,
                value: context.l10n.habitsChapterCount(slot.chapters),
                excludeSemantics: true,
                child: Row(
                  spacing: 10,
                  children: [
                    SizedBox(width: 22, child: Icon(icons[slot.part], size: 16, color: slot.part == busiest ? palette.primary : palette.secondaryText)),
                    SizedBox(width: 84, child: Text(slot.part.title, style: IosType.subheadline.copyWith(color: palette.onSurface))),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) => Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: (box.maxWidth * slot.chapters / most).clamp(4.0, box.maxWidth),
                            height: 10,
                            decoration: ShapeDecoration(
                              color: slot.part == busiest ? palette.primary : palette.primary.withValues(alpha: 0.35),
                              shape: const StadiumBorder(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 24,
                      child: Text('${slot.chapters}', textAlign: TextAlign.right, style: IosType.caption.semibold.tabular.copyWith(color: palette.secondaryText)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _genres(BuildContext context) => HabitSection(
        title: context.l10n.habitsTopGenres,
        icon: CupertinoIcons.smiley,
        child: HabitCard(
          child: HBarChart(
            color: context.palette.primary,
            entries: [
              for (final g in recap.genres)
                (
                  name: g.name,
                  value: recap.genresByTime ? g.time / 60000 : g.chapters.toDouble(),
                  label: recap.genresByTime ? durationText(g.time) : context.l10n.habitsChapterCount(g.chapters),
                ),
            ],
          ),
        ),
      );

  Widget _newAndFinished(BuildContext context, WidgetRef ref) {
    return HabitSection(
      title: context.l10n.habitsNewAndFinished,
      icon: CupertinoIcons.checkmark_seal,
      child: HabitCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            if (recap.newSeries.isNotEmpty)
              _seriesList(
                context,
                ref,
                context.l10n.habitsStartedNewSeries(recap.newSeries.length),
                CupertinoIcons.sparkles,
                HabitColors.blue,
                [for (final s in recap.newSeries) (id: s.mangaId, title: s.title, detail: context.l10n.habitsChapterCount(s.chapters))],
              ),
            if (recap.finished.isNotEmpty)
              _seriesList(
                context,
                ref,
                context.l10n.habitsCaughtUpOnSeries(recap.finished.length),
                CupertinoIcons.checkmark_circle_fill,
                HabitColors.green,
                [for (final f in recap.finished) (id: f.mangaId, title: f.title, detail: f.completed ? context.l10n.habitsCompleted : context.l10n.habitsCaughtUp)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _seriesList(
    BuildContext context,
    WidgetRef ref,
    String title,
    IconData icon,
    Color color,
    List<({int id, String title, String detail})> items,
  ) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Row(children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(title, style: IosType.subheadline.semibold.copyWith(color: color)),
        ]),
        for (final item in items.take(8))
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              final m = recap.manga[item.id];
              if (m != null) openSeries(context, m);
            },
            child: Row(
              spacing: 10,
              children: [
                SizedBox(
                  width: 30,
                  child: CoverImage(
                    url: recap.manga[item.id]?.thumbnailUrl,
                    headers: recap.manga[item.id] == null ? const {} : habitSourceHeaders(ref, recap.manga[item.id]!.source),
                    radius: 4,
                  ),
                ),
                Expanded(child: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface))),
                Text(item.detail, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
        if (items.length > 8) Text(context.l10n.habitsAndMore(items.length - 8), style: IosType.caption.copyWith(color: palette.secondaryText)),
      ],
    );
  }

  Widget _comparison(BuildContext context) {
    final palette = context.palette;
    final noun = recap.period.kind.noun;
    Widget row(String title, String value, String previous, double? change) => Semantics(
          label: title,
          value: '${context.l10n.habitsComparisonValue(noun, value, previous)}${change == null ? '' : ', ${spokenChange(change, noun)}'}',
          excludeSemantics: true,
          child: Row(
            spacing: 10,
            children: [
              Expanded(child: Text(title, style: IosType.subheadline.copyWith(color: palette.onSurface))),
              Text(previous, style: IosType.subheadline.tabular.copyWith(color: palette.secondaryText)),
              Icon(CupertinoIcons.arrow_right, size: 11, color: palette.secondaryText),
              Text(value, style: IosType.subheadline.semibold.tabular.copyWith(color: palette.onSurface)),
              SizedBox(
                width: 52,
                child: Text(
                  change == null ? context.l10n.habitsNew : changeText(change),
                  textAlign: TextAlign.right,
                  style: IosType.caption.bold.tabular.copyWith(color: change == null ? HabitColors.blue : changeColor(context, change)),
                ),
              ),
            ],
          ),
        );
    Widget divider() => Container(height: 0.5, color: palette.separator);
    return HabitSection(
      title: recap.isInProgress ? context.l10n.habitsSoFarVsLast(noun) : context.l10n.habitsVsLast(noun),
      icon: CupertinoIcons.arrow_right_arrow_left,
      child: HabitCard(
        child: Column(
          spacing: 10,
          children: [
            row(context.l10n.habitsChapters, '${recap.totals.chapters}', '${recap.previous.chapters}', recap.chaptersChange),
            divider(),
            row(context.l10n.habitsTimeRead, durationText(recap.totals.time), durationText(recap.previous.time), recap.timeChange),
            divider(),
            row(context.l10n.habitsSeries, '${recap.totals.series}', '${recap.previous.series}', recap.seriesChange),
          ],
        ),
      ),
    );
  }
}

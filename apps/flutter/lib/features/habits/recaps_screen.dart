/// Reading recaps (iOS `RecapsView`): this week and month so far at the top, then every past week or month with
/// reading, grouped by month (weeks) or year (months). Each opens its full recap.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'habit_settings.dart';
import 'habit_widgets.dart';
import 'habits_navigation.dart';
import 'recap_cards.dart';
import 'recap_models.dart';

class _KindNotifier extends Notifier<RecapKind> {
  @override
  RecapKind build() {
    final store = ref.watch(settingsStoreProvider).value;
    return store?.get(HabitKeys.recapsKind) == 'month' ? RecapKind.month : RecapKind.week;
  }

  void set(RecapKind kind) {
    state = kind;
    ref.read(settingsStoreProvider).value?.set(HabitKeys.recapsKind, kind.name);
  }
}

final _kindProvider = NotifierProvider<_KindNotifier, RecapKind>(_KindNotifier.new);

/// Past periods of [kind], newest first, grouped by month (weeks, by the month their Thursday falls in) or by
/// year (months).
List<({String title, List<RecapPeriod> periods})> recapGroups(RecapLibrary library, RecapKind kind, DateTime now) {
  final groups = <({String title, List<RecapPeriod> periods})>[];
  for (final period in library.periods(kind).where((p) => p.hasEnded(now))) {
    final title = kind == RecapKind.week
        ? HabitDates.monthYear(HabitDates.addDays(period.start, 3))
        : '${period.start.year}';
    if (groups.isNotEmpty && groups.last.title == title) {
      groups.last.periods.add(period);
    } else {
      groups.add((title: title, periods: [period]));
    }
  }
  return groups;
}

class RecapsScreen extends ConsumerWidget {
  const RecapsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(recapsOverviewProvider).value;
    final kind = ref.watch(_kindProvider);
    final palette = context.palette;
    // The history is read off the UI thread: the title alone until it is there (a moment, during the slide).
    if (overview == null) return LargeTitlePage(title: context.l10n.habitsRecaps, slivers: const []);
    final library = overview.library;
    if (library.isEmpty) {
      return LargeTitlePage(
        title: context.l10n.habitsRecaps,
        slivers: [
          SliverToBoxAdapter(
            child: HabitEmpty(
              icon: CupertinoIcons.sparkles,
              title: context.l10n.habitsNoRecapsYet,
              message: context.l10n.habitsNoRecapsMessage,
            ),
          ),
        ],
      );
    }
    final now = DateTime.now();
    final current = overview.current;
    final groups = recapGroups(library, kind, now);
    return LargeTitlePage(
      title: context.l10n.habitsRecaps,
      slivers: [
        HabitScroll(children: [
          HabitSection(
            title: context.l10n.habitsInProgress,
            icon: CupertinoIcons.hourglass,
            child: LayoutBuilder(builder: (context, box) {
              final tiles = [
                for (final r in current)
                  PressableCard(
                    onTap: () => openRecap(context, r.period, library: library, recap: r),
                    semanticLabel: context.l10n.habitsThisSoFar(r.period.kind.noun, _summary(r.totals)),
                    child: _CurrentTile(recap: r),
                  ),
              ];
              if (box.maxWidth < 360) return Column(spacing: 12, children: tiles);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [for (final t in tiles) Expanded(child: t)],
              );
            }),
          ),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<RecapKind>(
              groupValue: kind,
              children: {RecapKind.week: Text(context.l10n.habitsWeeks), RecapKind.month: Text(context.l10n.habitsMonths)},
              onValueChanged: (v) {
                if (v != null) ref.read(_kindProvider.notifier).set(v);
              },
            ),
          ),
          if (groups.isEmpty)
            HabitCard(
              child: Text(context.l10n.habitsPastRecapsAppear(kind.noun),
                  style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ),
          for (final group in groups)
            HabitSection(
              title: group.title,
              child: HabitCard(
                padding: 0,
                child: Column(
                  children: [
                    for (var i = 0; i < group.periods.length; i++) ...[
                      if (i > 0) Padding(padding: const EdgeInsets.only(left: 16), child: Container(height: 0.5, color: palette.separator)),
                      _HistoryRow(
                        period: group.periods[i],
                        library: library,
                        most: group.periods.fold<int>(1, (a, p) => library.totalsFor(p).chapters > a ? library.totalsFor(p).chapters : a),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ]),
      ],
    );
  }
}

/// "42 chapters · 3h 10m · 5 series".
String _summary(RecapTotals totals) => [
      currentL10n().habitsChapterCount(totals.chapters),
      if (totals.time >= 60000) durationText(totals.time),
      currentL10n().habitsSeriesCount(totals.series),
    ].join(' · ');

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.period, required this.library, required this.most});

  final RecapPeriod period;
  final RecapLibrary library;
  final int most;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final totals = library.totalsFor(period);
    final previous = library.totalsFor(period.previous());
    final change = Recap.change(totals.chapters, previous.chapters);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openRecap(context, period, library: library),
      child: Semantics(
        value: change == null ? null : spokenChange(change, period.kind.noun),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(period.relativeTitle(), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    Text(_summary(totals), maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.tabular.copyWith(color: palette.secondaryText)),
                    LayoutBuilder(
                      builder: (context, box) => Container(
                        width: (box.maxWidth * totals.chapters / most).clamp(6.0, box.maxWidth),
                        height: 5,
                        decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.75), shape: const StadiumBorder()),
                      ),
                    ),
                  ],
                ),
              ),
              if (change != null)
                Text(changeText(change), style: IosType.caption.semibold.tabular.copyWith(color: changeColor(context, change))),
              Icon(CupertinoIcons.chevron_right, size: 13, color: palette.secondaryText),
            ],
          ),
        ),
      ),
    );
  }
}

/// This week or month so far: chapters, time, the change on last time, and a bar per day.
class _CurrentTile extends StatelessWidget {
  const _CurrentTile({required this.recap});

  final Recap recap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final change = recap.badge(recap.chaptersChange);
    return HabitCard(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(child: Text(context.l10n.habitsRecapThis(recap.period.kind.noun), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
              Icon(CupertinoIcons.chevron_right, size: 13, color: palette.secondaryText),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 4,
            children: [
              Text('${recap.totals.chapters}', style: IosType.title2.bold.tabular.copyWith(color: palette.onSurface, fontSize: 28)),
              Text(context.l10n.habitsUnitChapters(recap.totals.chapters), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
            ],
          ),
          Row(
            spacing: 6,
            children: [
              Text(durationText(recap.totals.time), style: IosType.caption.medium.tabular.copyWith(color: palette.secondaryText)),
              if (change != null) Text(changeText(change), style: IosType.caption.medium.tabular.copyWith(color: changeColor(context, change))),
            ],
          ),
          DayBars(chapters: [for (final d in recap.days) d.chapters], tint: palette.primary, height: 34),
        ],
      ),
    );
  }
}

/// One day's finished chapters, grouped by series, with the time each was finished and the day's reading time
/// (iOS `DayChaptersView`): the "today" sheet, and a page from the heatmap and Siri.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../design/theme.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../l10n/l10n.dart';
import 'habit_dates.dart';
import 'habit_logic.dart';
import 'habit_open.dart';
import 'habit_widgets.dart';
import '../../design/widgets/bottom_inset.dart';

class FinishGroup {
  FinishGroup({required this.mangaId, required this.title, required this.chapters});
  final int mangaId;
  final String title;
  final List<ChapterFinish> chapters;
}

/// Series in the order they were first read that day, chapters in reading order.
List<FinishGroup> groupFinishes(List<ChapterFinish> finishes) {
  final groups = <FinishGroup>[];
  final index = <int, int>{};
  for (final f in [...finishes]..sort((a, b) => a.finishedAt.compareTo(b.finishedAt))) {
    final at = index[f.mangaId];
    if (at != null) {
      groups[at].chapters.add(f);
    } else {
      index[f.mangaId] = groups.length;
      groups.add(FinishGroup(mangaId: f.mangaId, title: f.mangaTitle, chapters: [f]));
    }
  }
  return groups;
}

String finishChapterTitle(ChapterFinish f) {
  final name = f.chapterName;
  if (name != null && name.isNotEmpty) return name;
  final n = f.chapterNumber;
  if (n != null && n >= 0) return currentL10n().habitsChapterNumber(chapterNumberText(n));
  return currentL10n().habitsChapter;
}

String dayTitle(DateTime day, {DateTime? now}) {
  final today = HabitDates.startOfDay(now ?? DateTime.now());
  if (HabitDates.sameDay(day, today)) return currentL10n().habitsToday;
  if (HabitDates.sameDay(day, HabitDates.addDays(today, -1))) return currentL10n().habitsYesterday;
  return HabitDates.weekdayMonthDay(day);
}

class _DayData {
  const _DayData(this.groups, this.time);
  final List<FinishGroup> groups;
  final Millis time;
}

final _dayProvider = StreamProvider.family<_DayData, DateTime>((ref, day) {
  final stats = ref.watch(statsRepositoryProvider);
  return ref.watch(databaseProvider).watch({'chapter_finishes', 'reading_days'}, () {
    final (start, end) = ReadingDay.range(day);
    final key = ReadingDay.key(day);
    return _DayData(groupFinishes(stats.chapterFinishes(start, end)), stats.readingTimes(since: key)[key] ?? 0);
  });
});

/// The body: summary row, then a section per series.
class DayChaptersBody extends ConsumerWidget {
  const DayChaptersBody({super.key, required this.day, this.inSheet = false});

  final DateTime day;
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final data = ref.watch(_dayProvider(HabitDates.startOfDay(day)));
    return data.when(
      loading: () => const Center(child: CupertinoActivityIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (d) {
        if (d.groups.isEmpty) {
          return SingleChildScrollView(
            child: HabitEmpty(
              icon: CupertinoIcons.book,
              title: context.l10n.habitsNoChaptersFinished,
              message: context.l10n.habitsNoChaptersFinishedMessage,
            ),
          );
        }
        final total = d.groups.fold<int>(0, (a, g) => a + g.chapters.length);
        return ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 24).plusBottomInset(context),
          children: [
            GroupedSection(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.book, size: 16, color: palette.onSurface),
                    const SizedBox(width: 6),
                    Text(context.l10n.habitsChapterCount(total), style: IosType.subheadline.semibold.tabular.copyWith(color: palette.onSurface)),
                    const Spacer(),
                    Icon(CupertinoIcons.clock, size: 16, color: palette.secondaryText),
                    const SizedBox(width: 6),
                    Text(durationText(d.time), style: IosType.subheadline.semibold.tabular.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            ]),
            for (final g in d.groups)
              GroupedSection(
                header: g.title,
                children: [
                  for (final f in g.chapters)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (inSheet) Navigator.of(context).pop();
                        openSeriesById(context, ref, g.mangaId);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(finishChapterTitle(f), maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                            ),
                            Text(HabitDates.time(HabitDates.fromMillis(f.finishedAt)), style: IosType.subheadline.tabular.copyWith(color: palette.secondaryText)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

class DayChaptersScreen extends StatelessWidget {
  const DayChaptersScreen({super.key, required this.day, this.inSheet = false});

  final DateTime day;
  final bool inSheet;

  @override
  Widget build(BuildContext context) => InlineTitlePage(
        title: dayTitle(day),
        trailing: inSheet
            ? CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonDone))
            : null,
        child: DayChaptersBody(day: day, inSheet: inSheet),
      );
}

/// J2K's Stats, redesigned (iOS `StatsView`): headline tiles, reading progress, and the library by status, source,
/// category and tracker, then the recaps entry, the habit cards and the reading insights.
library;

import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../data/downloads/download_providers.dart';
import '../../data/downloads/downloaded_library.dart';
import '../../data/tracking/tracker_id.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../recents/recent_row.dart' show BooksVerticalIcon;
import '../../l10n/l10n.dart';
import '../tracking/tracking_widgets.dart';
import 'habit_dates.dart';
import 'habit_stats_cards.dart';
import 'habit_widgets.dart';
import 'habits_navigation.dart';
import 'insights_cards.dart';
import 'reading_insights.dart';

class StatSlice {
  const StatSlice(this.name, this.count);
  final String name;
  final int count;
}

/// The numbers behind the stats page, worked out from the library.
class LibraryStatsSummary {
  LibraryStatsSummary({
    this.series = 0,
    this.chapters = 0,
    this.read = 0,
    this.unread = 0,
    this.completedSeries = 0,
    this.inProgressSeries = 0,
    this.notStartedSeries = 0,
    this.byStatus = const [],
    this.bySource = const [],
    this.byCategory = const [],
  });

  factory LibraryStatsSummary.from({
    required List<LibraryManga> library,
    required Map<int, String> sourceNames,
    required List<CategoryRecord> categories,
  }) {
    var chapters = 0, read = 0, unread = 0, completed = 0, inProgress = 0, notStarted = 0;
    final status = <int, int>{}, source = <int, int>{}, perCategory = <String, int>{};
    final names = {for (final c in categories) if (c.id != null) c.id!: c.name};
    for (final item in library) {
      chapters += item.totalChapters;
      read += item.read;
      unread += item.unread;
      if (item.totalChapters > 0 && item.read >= item.totalChapters) {
        completed++;
      } else if (item.read > 0) {
        inProgress++;
      } else {
        notStarted++;
      }
      status[item.manga.status] = (status[item.manga.status] ?? 0) + 1;
      source[item.manga.source] = (source[item.manga.source] ?? 0) + 1;
      final ids = item.categoryIds.where(names.containsKey).toList();
      for (final name in ids.isEmpty ? [currentL10n().habitsDefaultCategory] : [for (final id in ids) names[id]!]) {
        perCategory[name] = (perCategory[name] ?? 0) + 1;
      }
    }
    return LibraryStatsSummary(
      series: library.length,
      chapters: chapters,
      read: read,
      unread: unread,
      completedSeries: completed,
      inProgressSeries: inProgress,
      notStartedSeries: notStarted,
      byStatus: _slices([
        for (final e in status.entries) (e.key >= 0 && e.key < statusNames.length ? statusNames[e.key] : currentL10n().habitsStatusOther, e.value),
      ]),
      bySource: _slices([for (final e in source.entries) (sourceNames[e.key] ?? currentL10n().habitsSourceNumber('${e.key}'), e.value)]),
      byCategory: _slices([for (final e in perCategory.entries) (e.key, e.value)]),
    );
  }

  static List<String> get statusNames {
    final l10n = currentL10n();
    return [
      l10n.habitsStatusUnknown,
      l10n.habitsStatusOngoing,
      l10n.habitsStatusCompleted,
      l10n.habitsStatusLicensed,
      l10n.habitsStatusPublishingFinished,
      l10n.habitsStatusCancelled,
      l10n.habitsStatusOnHiatus,
    ];
  }

  final int series, chapters, read, unread, completedSeries, inProgressSeries, notStartedSeries;
  final List<StatSlice> byStatus, bySource, byCategory;

  double get readFraction => chapters > 0 ? read / chapters : 0;

  /// Largest first, ties by name, so charts are stable.
  static List<StatSlice> _slices(List<(String, int)> pairs) => [for (final p in pairs) StatSlice(p.$1, p.$2)]
    ..sort((a, b) => a.count != b.count ? b.count.compareTo(a.count) : a.name.compareTo(b.name));
}

class StatsData {
  const StatsData({required this.summary, required this.stats, required this.insights});
  final LibraryStatsSummary summary;
  final LibraryStats stats;
  final ReadingInsights insights;
}

/// The stats page's data, live with the library and the history.
final statsDataProvider = Provider<StatsData?>((ref) {
  final library = ref.watch(libraryProvider).value;
  final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
  // History and reading changes re-run the stats queries.
  ref.watch(recentHistoryProvider);
  ref.watch(finishTick);
  if (library == null) return null;
  final repo = ref.watch(mangaRepositoryProvider);
  final stats = ref.watch(statsRepositoryProvider);
  final names = {
    for (final id in {for (final l in library) l.manga.source}) id: repo.sourceName(id) ?? currentL10n().habitsSourceNumber('$id'),
  };
  return StatsData(
    summary: LibraryStatsSummary.from(library: library, sourceNames: names, categories: categories),
    stats: stats.libraryStats(),
    insights: ReadingInsights.from(stats.readingSessions(), now: DateTime.now()),
  );
});

/// Bumps when chapters are finished, so the stats refresh with them.
final finishTick = StreamProvider<int>((ref) {
  var n = 0;
  return ref.watch(databaseProvider).watch({'chapter_finishes', 'reading_days', 'history', 'manga_sync'}, () => n++);
});

/// The downloaded size on disk, or null while scanning.
final downloadedSizeProvider = FutureProvider<int?>((ref) async {
  try {
    final Directory root = await ref.watch(downloadsRootProvider.future);
    if (!await root.exists()) return 0;
    final all = await DownloadedLibrary.scan(root);
    return all.fold<int>(0, (a, b) => a + b.size);
  } catch (_) {
    return null;
  }
});

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(statsDataProvider);
    final palette = context.palette;
    final size = ref.watch(downloadedSizeProvider).value;
    // iOS draws the whole page with zero values under `.redacted(reason: .placeholder)` until the library loads;
    // "No stats yet" shows only once it has.
    final loaded = data != null;
    final s = data?.summary ?? LibraryStatsSummary();
    if (loaded && s.series == 0) {
      return LargeTitlePage(
        title: context.l10n.habitsStatistics,
        slivers: [
          SliverToBoxAdapter(
            child: HabitEmpty(
              icon: CupertinoIcons.chart_bar,
              title: context.l10n.habitsNoStatsYet,
              message: context.l10n.habitsNoStatsMessage,
            ),
          ),
        ],
      );
    }
    final stats = data?.stats ?? const LibraryStats();
    final insights = data?.insights ?? ReadingInsights();
    return LargeTitlePage(
      title: context.l10n.habitsStatistics,
      slivers: [
        Redacted(
          active: !loaded,
          child: HabitScroll(children: [
          TileGrid(children: [
            StatTile(
              title: context.l10n.habitsInLibrary,
              value: '${s.series}',
              icon: CupertinoIcons.collections_solid,
              color: HabitColors.red,
              // iOS books.vertical.fill.
              // About 15 pt tall and 17.5 wide on the simulator.
              glyph: const Center(child: BooksVerticalIcon(size: 15, color: Color(0xFFFFFFFF))),
            ),
            StatTile(
              title: context.l10n.habitsChaptersRead,
              value: '${s.read}',
              icon: CupertinoIcons.checkmark_circle_fill,
              color: HabitColors.green,
              detail: context.l10n.habitsOfCount(s.chapters),
            ),
            StatTile(title: context.l10n.habitsReadingTime, value: durationText(stats.readDuration), icon: CupertinoIcons.clock_fill, color: HabitColors.blue),
            StatTile(
              title: context.l10n.habitsUnread,
              value: '${s.unread}',
              icon: CupertinoIcons.book_fill,
              color: HabitColors.orange,
              // iOS book.closed.fill.
              glyph: const Center(child: BookClosedIcon(size: 14, color: Color(0xFFFFFFFF), background: HabitColors.orange)),
            ),
            StatTile(
              title: context.l10n.habitsTracked,
              value: '${stats.trackedManga}',
              icon: CupertinoIcons.arrow_2_circlepath,
              color: HabitColors.purple,
              detail: stats.meanScore == null ? null : context.l10n.habitsMeanScore((stats.meanScore! / 10).toStringAsFixed(1)),
            ),
            StatTile(
              title: context.l10n.habitsDownloaded,
              value: size == null ? '—' : sizeText(size),
              icon: CupertinoIcons.arrow_down_circle_fill,
              color: HabitColors.teal,
            ),
          ]),
          _progressCard(context, s),
          if (s.byStatus.isNotEmpty) _statusCard(context, s),
          if (s.bySource.isNotEmpty) _barCard(context, context.l10n.habitsBySource, CupertinoIcons.compass, s.bySource, palette.primary),
          if (s.byCategory.length > 1) _barCard(context, context.l10n.habitsByCategory, CupertinoIcons.folder, s.byCategory, palette.primary),
          if (stats.trackerCounts.isNotEmpty) _trackersCard(context, stats),
          if (!insights.isEmpty) const RecapsEntryCard(),
          const HabitStatsCards(),
          ReadingInsightsCards(insights: insights),
        ]),
        ),
      ],
    );
  }

  Widget _progressCard(BuildContext context, LibraryStatsSummary s) {
    final palette = context.palette;
    return HabitSection(
      title: context.l10n.habitsReadingProgress,
      icon: CupertinoIcons.chart_pie,
      child: HabitCard(
        child: Row(
          children: [
            RingChart(
              fraction: s.readFraction,
              color: palette.primary,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  redactable(
                    context,
                    Text('${(s.readFraction * 100).round()}%', style: IosType.title3.bold.tabular.copyWith(color: palette.onSurface)),
                  ),
                  redactable(context, Text(context.l10n.habitsUnitRead, style: IosType.caption2.copyWith(color: palette.secondaryText))),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                spacing: 10,
                children: [
                  LegendRow(title: context.l10n.habitsFinished, count: s.completedSeries, color: HabitColors.green),
                  LegendRow(title: context.l10n.habitsReading, count: s.inProgressSeries, color: palette.primary),
                  LegendRow(title: context.l10n.habitsNotStarted, count: s.notStartedSeries, color: palette.secondaryText),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusCard(BuildContext context, LibraryStatsSummary s) {
    final colors = [for (var i = 0; i < s.byStatus.length; i++) HabitColors.chart[i % HabitColors.chart.length]];
    return HabitSection(
      title: context.l10n.habitsByStatus,
      icon: CupertinoIcons.flag,
      child: HabitCard(
        child: Column(
          children: [
            RingChart(
              segments: [for (final e in s.byStatus) e.count.toDouble()],
              colors: colors,
              color: context.palette.primary,
              stroke: 36,
              size: 170,
            ),
            const SizedBox(height: 14),
            Column(
              spacing: 8,
              children: [for (var i = 0; i < s.byStatus.length; i++) LegendRow(title: s.byStatus[i].name, count: s.byStatus[i].count, color: colors[i])],
            ),
          ],
        ),
      ),
    );
  }

  Widget _barCard(BuildContext context, String title, IconData icon, List<StatSlice> slices, Color color) => HabitSection(
        title: title,
        icon: icon,
        child: HabitCard(
          child: HBarChart(
            color: color,
            rowHeight: 34,
            entries: [for (final s in slices.take(8)) (name: s.name, value: s.count.toDouble(), label: '${s.count}')],
          ),
        ),
      );

  Widget _trackersCard(BuildContext context, LibraryStats stats) {
    final palette = context.palette;
    final entries = stats.trackerCounts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    return HabitSection(
      title: context.l10n.habitsByTracker,
      icon: CupertinoIcons.arrow_2_circlepath,
      child: HabitCard(
        child: Column(
          spacing: 12,
          children: [
            for (final e in entries)
              Row(
                children: [
                  if (TrackerId.fromId(e.key) != null) ...[TrackerLogo(tracker: TrackerId.fromId(e.key)!, size: 30), const SizedBox(width: 12)],
                  Expanded(
                    child: Text(TrackerId.fromId(e.key)?.title ?? context.l10n.habitsTrackerNumber('${e.key}'), style: IosType.body.copyWith(color: palette.onSurface)),
                  ),
                  Text(context.l10n.habitsSeriesCount(e.value), style: IosType.subheadline.tabular.copyWith(color: palette.secondaryText)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The stats page's way into the recaps, above the reading insights (iOS `RecapsEntryCard`).
class RecapsEntryCard extends StatelessWidget {
  const RecapsEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableCard(
      onTap: () => openRecaps(context),
      semanticLabel: context.l10n.habitsReadingRecaps,
      child: HabitCard(
        padding: 12,
        radius: 18,
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(11)),
              child: Icon(CupertinoIcons.sparkles, color: palette.onPrimary, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.habitsReadingRecaps, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  Text(context.l10n.habitsReadingRecapsSubtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 13, color: palette.secondaryText),
          ],
        ),
      ),
    );
  }
}

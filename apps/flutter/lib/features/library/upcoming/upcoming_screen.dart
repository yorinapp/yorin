/// The week ahead (iOS `UpcomingView`): library series likely to get a chapter on each of the next seven days, from
/// their release rhythm. Reached from the library update menu.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../data/db/records.dart';
import '../../../data/db/repositories/manga_repository.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/ios_type.dart';
import '../../recents/recent_row.dart' show openRecentManga;
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_page.dart';
import '../library_cells.dart' show sourceHeaders;
import '../library_providers.dart' show libraryDisplayTitlesProvider;
import 'release_rhythm.dart';
import '../../../design/widgets/yorin_page_route.dart';

/// The chapters of these library series by manga id (the database's; captures and tests pass their own).
final upcomingChaptersProvider = Provider<Map<int, List<ChapterRecord>> Function(List<int> mangaIds)>(
  (ref) => (ids) => ref.read(chapterRepositoryProvider).chaptersOfMany(ids),
);

/// Pushes [UpcomingScreen] (iOS `Route.upcoming`).
void openUpcoming(BuildContext context) =>
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const UpcomingScreen()));

class UpcomingScreen extends ConsumerStatefulWidget {
  const UpcomingScreen({super.key, this.now});

  /// The current time in milliseconds, for tests and captures; the clock when null.
  final int? now;

  @override
  ConsumerState<UpcomingScreen> createState() => _UpcomingScreenState();
}

class _UpcomingScreenState extends ConsumerState<UpcomingScreen> {
  List<UpcomingDay>? _days;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    final items = ref.read(libraryProvider).value ?? await ref.read(libraryProvider.future) ?? const <LibraryManga>[];
    final chapters = ref.read(upcomingChaptersProvider)([for (final i in items) i.id]);
    final now = widget.now ?? DateTime.now().millisecondsSinceEpoch;
    final days = UpcomingLogic.days(items, chapters, now: now);
    if (mounted) setState(() => _days = days);
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final palette = context.palette;
    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.libraryUpcoming,
      largeTitle: true,
      children: days == null
          ? [const Padding(padding: EdgeInsets.only(top: 24), child: Center(child: CupertinoActivityIndicator()))]
          : [
              for (final day in days)
                SettingsGroup(
                  hasLeading: false,
                  header: _title(l10n, day.date, widget.now),
                  children: [
                    if (day.entries.isEmpty)
                      SettingsRowBody(
                        minHeight: SettingsMetrics.rowHeight,
                        child: Text(l10n.libraryUpcomingNothing, style: IosType.body.copyWith(color: palette.secondaryText)),
                      ),
                    for (final entry in day.entries) _UpcomingRow(entry: entry),
                  ],
                ),
              SettingsFooter(l10n.libraryUpcomingFooter),
            ],
    );
  }

  static String _title(L10n l10n, DateTime date, int? nowMillis) {
    final now = nowMillis == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(nowMillis);
    final today = ReleaseRhythmLogic.startOfDay(now);
    if (date == today) return l10n.libraryUpcomingToday;
    if (date == ReleaseRhythmLogic.addDays(today, 1)) return l10n.libraryUpcomingTomorrow;
    // `date.formatted(.dateTime.weekday(.wide).day().month())` in English: "Friday, Dec 18".
    const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
    return l10n.libraryUpcomingDay(
      ReleaseRhythm.weekdayName(ReleaseRhythmLogic.weekdayOf(date), l10n: l10n),
      l10n.libraryMonthShort(months[date.month - 1]),
      date.day,
    );
  }
}

class _UpcomingRow extends ConsumerWidget {
  const _UpcomingRow({required this.entry});
  final UpcomingEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final manga = entry.item.manga;
    final title = ref.watch(libraryDisplayTitlesProvider)[entry.item.id] ?? manga.title;
    final summary = entry.rhythm.summaryIn(context.l10n);
    return Semantics(
      label: [title, ?summary, ReleaseRhythmLogic.confidenceTitle(entry.confidence, l10n: context.l10n)].join(', '),
      excludeSemantics: true,
      child: SettingsRowBody(
        minHeight: SettingsMetrics.rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 8),
        onTap: () => openRecentManga(context, manga),
        child: Row(
          children: [
            SizedBox(width: 40, child: CoverImage(url: manga.thumbnailUrl, headers: sourceHeaders(ref, manga.source))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                  ),
                  if (summary != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConfidenceChip(confidence: entry.confidence),
            const SettingsChevron(),
          ],
        ),
      ),
    );
  }
}

/// How sure a guess is, as a small tinted capsule (iOS `ConfidenceChip`).
class ConfidenceChip extends StatelessWidget {
  const ConfidenceChip({super.key, required this.confidence});
  final double confidence;

  @override
  Widget build(BuildContext context) {
    final color = (confidence >= 0.8
            ? CupertinoColors.systemGreen
            : confidence >= 0.6
                ? CupertinoColors.systemTeal
                : CupertinoColors.systemOrange)
        .resolveFrom(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: ShapeDecoration(color: color.withValues(alpha: 0.14), shape: const StadiumBorder()),
      child: Text(ReleaseRhythmLogic.confidenceTitle(confidence, l10n: context.l10n), style: IosType.caption2.semibold.copyWith(color: color)),
    );
  }
}

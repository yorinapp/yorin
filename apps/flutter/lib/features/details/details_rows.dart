/// The series page's optional lines and banners: the release rhythm ("Usually updates on Tuesdays", iOS
/// `ReleaseRhythmRow`), the reading stats line with its sheet (iOS `SeriesStatsRow`, `SeriesStatsSheet`), and
/// "Continue from page 23 · iPhone · 5 min ago" above the read button (iOS `ContinueFromDeviceBanner`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/account/cloud_row.dart' show CloudKeys;
import '../../data/account/continue_on.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart' show SeriesReadingRecord;
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../data/db/yorin_database.dart';
import '../../l10n/l10n.dart';
import '../account/account_controller.dart';
import '../account/sync/folder_sync_controller.dart';
import '../account/continue_on/continue_on_center.dart';
import 'details_database.dart';
import '../habits/habit_dates.dart';
import '../habits/habit_logic.dart';
import '../library/upcoming/release_rhythm.dart';
import '../settings/settings_format.dart' show formattedDate;
import '../../design/widgets/page_sheet.dart';

// Release rhythm ------------------------------------------------------------------------------------------------------

/// The details page's release rhythm line, under the header. Finished series and ones with too few chapters show
/// nothing.
class ReleaseRhythmRow extends StatelessWidget {
  const ReleaseRhythmRow({super.key, required this.manga, required this.chapters});
  final MangaRecord manga;
  final List<ChapterRecord> chapters;

  /// What the row says, or null when it shows nothing.
  static ReleaseRhythm? rhythmFor(MangaRecord manga, List<ChapterRecord> chapters, {DateTime? now}) {
    if (UpcomingLogic.isFinished(manga)) return null;
    // The page rebuilds often (downloads, scrolling state) with the same chapter list: a long series' dates are
    // worked through once per list (and hour), not on every build.
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final hour = at ~/ Duration.millisecondsPerHour;
    final known = _rhythms[chapters];
    if (known != null && known.$1 == hour && now == null) return known.$2;
    final rhythm = ReleaseRhythmLogic.infer(chapters, now: at);
    if (now == null) _rhythms[chapters] = (hour, rhythm);
    return rhythm;
  }

  static final _rhythms = Expando<(int, ReleaseRhythm)>('releaseRhythm');

  /// The SF Symbol iOS draws (`ReleaseRhythm.systemImage`).
  static String symbol(ReleaseRhythm rhythm) => switch (rhythm) {
        WeeklyRhythm() || EveryNDaysRhythm() => 'calendar.badge.clock',
        IrregularRhythm() => 'waveform.path.ecg',
        HiatusRhythm() => 'pause.circle',
        UnknownRhythm() => 'questionmark.circle',
      };

  /// Drawn where the host can't render the symbol (Android, tests).
  static IconData icon(ReleaseRhythm rhythm) => switch (rhythm) {
        WeeklyRhythm() || EveryNDaysRhythm() => CupertinoIcons.calendar_badge_plus,
        IrregularRhythm() => CupertinoIcons.waveform_path_ecg,
        HiatusRhythm() => CupertinoIcons.pause_circle,
        UnknownRhythm() => CupertinoIcons.question_circle,
      };

  @override
  Widget build(BuildContext context) {
    final rhythm = rhythmFor(manga, chapters);
    final summary = rhythm?.summaryIn(context.l10n);
    if (rhythm == null || summary == null) return const SizedBox.shrink();
    return _FootnoteLine(symbol: symbol(rhythm), icon: icon(rhythm), text: summary);
  }
}

/// A footnote `Label` under the header, 20 points in from the section's edge (iOS `.listRowInsets(EdgeInsets())` with
/// `.padding(.horizontal, 20)`, the header itself sitting at that edge), 6 above the next row. Each is a list row of
/// its own on iOS, at least [minRowHeight] tall (`defaultMinListRowHeight`), the label (with its 6 below) centred
/// in it. The icon is the SF Symbol at the footnote's size.
class _FootnoteLine extends StatelessWidget {
  const _FootnoteLine({required this.symbol, required this.icon, required this.text, this.trailing});
  final String symbol;
  final IconData icon;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.secondaryText;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: FootnoteRows.minRowHeight),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(FootnoteRows.inset, 0, FootnoteRows.inset, 6),
          child: Row(
            children: [
              SfSymbol(symbol, size: IosType.footnote.fontSize!, color: color, fallback: icon),
              const SizedBox(width: 6),
              Flexible(child: Text(text, style: IosType.footnote.copyWith(color: color))),
              if (trailing != null) ...[const SizedBox(width: 6), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

/// The header section's row metrics.
abstract final class FootnoteRows {
  /// The details list's `.environment(\.defaultMinListRowHeight, 40)`.
  static const minRowHeight = 40.0;

  /// The rows' `.padding(.horizontal, 20)`, from the section's edge (where the header starts).
  static const inset = 20.0;
}

// Series stats --------------------------------------------------------------------------------------------------------

/// "3h 20m read · 2.5 chapters a day", shown once the series has been read; tapping it opens the full stats.
/// A series' reading record, keyed by its chapter counts so a read or a new chapter reads it again.
final _seriesRecordProvider =
    Provider.autoDispose.family<SeriesReadingRecord?, ({int id, int count, int unread})>((ref, key) {
  try {
    return ref.read(statsRepositoryProvider).seriesReadingRecord(key.id);
  } catch (_) {
    return null;
  }
});

class SeriesStatsRow extends ConsumerWidget {
  const SeriesStatsRow({super.key, required this.manga, required this.chapters});
  final MangaRecord manga;

  /// The chapters the page shows (excluded scanlators already left out).
  final List<ChapterRecord> chapters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = manga.id;
    if (id == null) return const SizedBox.shrink();
    // Reloads when chapters are read or arrive (iOS `reloadKey`): the query runs again only when the counts change,
    // not on every build of the page.
    final unread = chapters.where((c) => !c.read).length;
    final record = ref.watch(_seriesRecordProvider((id: id, count: chapters.length, unread: unread)));
    final SeriesReadingStats? stats = record == null ? null : SeriesReadingStats(record: record, unread: unread);
    if (stats == null || !stats.hasHistory) return const SizedBox.shrink();
    final shown = stats;
    return Semantics(
      button: true,
      hint: context.l10n.detailsStatsHint,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showSeriesStatsSheet(context, title: manga.title, stats: shown),
        child: _FootnoteLine(
          symbol: 'chart.bar.xaxis',
          icon: CupertinoIcons.chart_bar,
          text: shown.summary,
          trailing: ExcludeSemantics(
            child: Icon(CupertinoIcons.chevron_right, size: 10, weight: 600, color: context.palette.secondaryText),
          ),
        ),
      ),
    );
  }
}

Future<void> showSeriesStatsSheet(BuildContext context, {required String title, required SeriesReadingStats stats}) =>
    Navigator.of(context, rootNavigator: true).push(
      pageSheetRoute<void>((_) => SeriesStatsSheet(title: title, stats: stats)),
    );

/// Everything about how the series was read.
class SeriesStatsSheet extends StatelessWidget {
  const SeriesStatsSheet({super.key, required this.title, required this.stats});
  final String title;
  final SeriesReadingStats stats;

  static String _relative(L10n l10n, DateTime date, DateTime now) {
    final days = HabitDates.daysBetween(HabitDates.startOfDay(date), HabitDates.startOfDay(now));
    if (days <= 0) return l10n.detailsRelativeToday;
    if (days == 1) return l10n.detailsRelativeYesterday;
    if (days < 7) return l10n.detailsRelativeDaysAgo(days);
    if (days < 14) return l10n.detailsRelativeLastWeek;
    if (days < 31) return l10n.detailsRelativeWeeksAgo(days ~/ 7);
    if (days < 62) return l10n.detailsRelativeLastMonth;
    if (days < 365) return l10n.detailsRelativeMonthsAgo(days ~/ 30);
    return days < 730 ? l10n.detailsRelativeLastYear : l10n.detailsRelativeYearsAgo(days ~/ 365);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final now = DateTime.now();
    final l10n = context.l10n;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
          child: Row(
            children: [
              Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
              Text(value, style: IosType.body.copyWith(color: palette.secondaryText)),
            ],
          ),
        );
    Widget section(List<Widget> rows, {String? footer}) {
      final divided = <Widget>[];
      for (var i = 0; i < rows.length; i++) {
        if (i > 0) {
          divided.add(Padding(padding: const EdgeInsets.only(left: Spacing.l), child: Container(height: 0.5, color: palette.separator)));
        }
        divided.add(rows[i]);
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: ShapeDecoration(color: card, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: divided),
            ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.l, 6, Spacing.l, 0),
                child: Text(footer, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ),
          ],
        ),
      );
    }

    final days = stats.daysToFinish;
    final around = days != null && days > 0 ? now.add(Duration(days: days)) : null;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        middle: Text(title),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(top: Spacing.l),
          children: [
            section([
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 11),
                child: Text(stats.paceText, style: IosType.headline.copyWith(color: palette.onSurface)),
              ),
              if (around != null) row(l10n.detailsStatsAround, formattedDate(around, '')),
            ], footer: l10n.detailsStatsPaceFooter),
            section([
              row(l10n.detailsStatsTimeRead, seriesDurationText(stats.timeRead.toInt())),
              row(l10n.detailsStatsChaptersFinished, '${stats.chaptersFinished}'),
              row(l10n.detailsStatsChaptersADay, stats.chaptersPerDay == null ? '–' : SeriesReadingStats.rateText(stats.chaptersPerDay!)),
              row(l10n.detailsStatsDaysRead, '${stats.readingDays}'),
              row(l10n.detailsStatsUnread, '${stats.unread}'),
            ]),
            if (stats.started != null || stats.lastRead != null)
              section([
                if (stats.started case final started?) row(l10n.detailsStatsStarted, formattedDate(started, '')),
                if (stats.lastRead case final last?) row(l10n.detailsStatsLastRead, _relative(l10n, last, now)),
              ]),
          ],
        ),
      ),
    );
  }
}

// Continue from another device ----------------------------------------------------------------------------------------

/// Another device's reading position, as the page offers it (iOS `ContinueHint`).
/// A manga's most recent reading position (iOS `ReadingPositionInfo`): the chapter whose page last changed, on any
/// device.
class ReadingPositionInfo {
  const ReadingPositionInfo({
    required this.chapterId,
    required this.chapterName,
    required this.page,
    required this.read,
    required this.updatedAt,
    this.deviceId,
    this.deviceName,
  });

  final int chapterId;
  final String chapterName;

  /// Zero-based, as `chapters.last_page_read`.
  final int page;
  final bool read;

  /// When the position was set, in milliseconds.
  final int updatedAt;

  /// The other device that set it; null when it was this device or the device is unknown.
  final String? deviceId;
  final String? deviceName;

  /// iOS `AppDatabase.latestReadingPosition(mangaID:)`: the chapter with the newest `lastPage` change stamp, and the
  /// device `sync_position_devices` says set that same change.
  static ReadingPositionInfo? latest(YorinDatabase db, int mangaId) => db.read((raw) {
        final rows = raw.select('''
          SELECT c._id, c.name, c.last_page_read, c.read, s.updated_at,
              d.device_id, d.device_name, d.updated_at AS device_at
          FROM chapters c
          JOIN mangas m ON m._id = c.manga_id
          JOIN sync_changes s ON s.entity = 'chapter' AND s.field = 'lastPage'
              AND s.key = m.source || char(10) || m.url || char(10) || c.url
          LEFT JOIN sync_position_devices d ON d.key = s.key
          WHERE c.manga_id = ?
          ORDER BY s.updated_at DESC
          LIMIT 1
        ''', [mangaId]);
        if (rows.isEmpty) return null;
        final row = rows.first;
        final stamp = row['updated_at'] as int;
        final deviceId = row['device_id'] as String?;
        // `SyncPositionSchema.device(entry:stamp:local: nil)`: another device's only when its entry is for this change.
        final fromDevice = stamp > 0 && deviceId != null && deviceId.isNotEmpty && row['device_at'] == stamp;
        return ReadingPositionInfo(
          chapterId: row['_id'] as int,
          chapterName: row['name'] as String,
          page: row['last_page_read'] as int,
          read: (row['read'] as int) != 0,
          updatedAt: stamp,
          deviceId: fromDevice ? deviceId : null,
          deviceName: fromDevice ? row['device_name'] as String : null,
        );
      });
}

class ContinueHint {
  const ContinueHint({
    required this.chapterId,
    required this.chapterName,
    required this.page,
    required this.deviceName,
    required this.updatedAt,
    this.resumePage,
  });

  final int chapterId;
  final String chapterName;

  /// One-based, as shown.
  final int page;
  final String deviceName;

  /// Milliseconds.
  final int updatedAt;

  /// The page to open at (zero-based), from the other device's now-playing record.
  final int? resumePage;

  String text(DateTime now, {L10n? l10n}) =>
      (l10n ?? currentL10n()).detailsContinueFromPage(page, deviceName, ago(updatedAt, now, l10n: l10n));

  /// "just now", "5 min ago", "3 h ago", "yesterday", "2 days ago", then the date.
  static String ago(int time, DateTime now, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final date = DateTime.fromMillisecondsSinceEpoch(time);
    final seconds = now.difference(date).inSeconds.clamp(0, 1 << 40);
    if (seconds < 60) return s.detailsAgoJustNow;
    if (seconds < 3600) return s.detailsAgoMinutes(seconds ~/ 60);
    if (seconds < 86400) return s.detailsAgoHours(seconds ~/ 3600);
    if (seconds < 7 * 86400) {
      final days = seconds ~/ 86400;
      return days == 1 ? s.detailsRelativeYesterday : s.detailsRelativeDaysAgo(days);
    }
    return formattedDate(date, '');
  }

  /// iOS `ReadingPositionSync.hint(for:installID:)`: the latest position, when another device set it, in a chapter
  /// not finished, past its first page.
  static ContinueHint? fromPosition(ReadingPositionInfo? position, {required String installId}) {
    final deviceId = position?.deviceId;
    if (position == null || deviceId == null || deviceId == installId || position.read || position.page <= 0) return null;
    final name = position.deviceName ?? '';
    return ContinueHint(
      chapterId: position.chapterId,
      chapterName: position.chapterName,
      page: position.page + 1,
      deviceName: name.isEmpty ? currentL10n().detailsAnotherDevice : name,
      updatedAt: position.updatedAt,
    );
  }

  /// iOS: the newest of the folder sync's position and what an account device is reading now.
  static ContinueHint? newest(ContinueHint? synced, ContinueHint? live) =>
      live != null && live.updatedAt > (synced?.updatedAt ?? 0) ? live : synced;

  /// The account's now-playing [record] for a manga as a hint, when its chapter is among [chapters] (iOS
  /// `nowPlayingHint`).
  static ContinueHint? fromRecord(NowPlayingRecord? record, List<ChapterRecord> chapters, {required int clockOffset}) {
    if (record == null || record.kind != NowPlayingKind.manga || record.position <= 0 || !record.unitKey.startsWith('ch:')) {
      return null;
    }
    final url = record.unitKey.substring(3);
    ChapterRecord? chapter;
    for (final c in chapters) {
      if (c.url == url) chapter = c;
    }
    final id = chapter?.id;
    if (chapter == null || id == null) return null;
    final label = record.unitLabel;
    return ContinueHint(
      chapterId: id,
      chapterName: label == null || label.isEmpty ? chapter.name : label,
      page: record.position + 1,
      deviceName: record.deviceName,
      updatedAt: record.at - clockOffset,
      resumePage: record.position,
    );
  }
}

/// Above the read button: "Continue from page 23 · iPhone · 5 min ago" when the latest reading position of this manga
/// came from another device (folder sync), or another device of the Yorin account is reading it now, whichever is
/// newer. Tapping opens the reader there.
class ContinueFromDeviceBanner extends ConsumerStatefulWidget {
  const ContinueFromDeviceBanner({super.key, required this.manga, required this.chapters, required this.open});
  final MangaRecord manga;
  final List<ChapterRecord> chapters;

  /// Opens the reader at the chapter, at the zero-based page when there is one.
  final void Function(ChapterRecord chapter, int? page) open;

  @override
  ConsumerState<ContinueFromDeviceBanner> createState() => _ContinueFromDeviceBannerState();
}

class _ContinueFromDeviceBannerState extends ConsumerState<ContinueFromDeviceBanner> {
  ContinueHint? _hint;
  int _lookup = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // The "5 min ago" moves on (iOS `TimelineView(.periodic(by: 60))`).
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _hint != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static int _positionKey(List<ChapterRecord> chapters) =>
      Object.hashAll([for (final c in chapters) Object.hash(c.id, c.read, c.lastPageRead)]);

  @override
  void didUpdateWidget(ContinueFromDeviceBanner old) {
    super.didUpdateWidget(old);
    if (_positionKey(old.chapters) != _positionKey(widget.chapters)) unawaited(_load());
  }

  Future<void> _load() async {
    final lookup = ++_lookup;
    ContinueHint? fresh;
    final id = widget.manga.id;
    try {
      final db = await ref.read(appDatabaseProvider.future);
      final position = id == null ? null : ReadingPositionInfo.latest(db, id);
      fresh = ContinueHint.fromPosition(position, installId: ref.read(accountControllerProvider).deviceId);
    } catch (_) {
      fresh = null;
    }
    try {
      final record = await ref.read(continueOnCenterProvider.notifier).hintRecord(CloudKeys.manga(widget.manga.source, widget.manga.url));
      fresh = ContinueHint.newest(
        fresh,
        ContinueHint.fromRecord(record, widget.chapters, clockOffset: ref.read(accountControllerProvider).clockOffset),
      );
    } catch (_) {}
    if (!mounted || lookup != _lookup) return;
    if (fresh?.chapterId != _hint?.chapterId || fresh?.page != _hint?.page || fresh?.updatedAt != _hint?.updatedAt) {
      setState(() => _hint = fresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Looks again when the account's records change or a folder sync finishes (iOS `.task(id:)` on
    // `app.sync.lastSync` and `continueOn.revision`).
    ref.listen(continueOnCenterProvider.select((s) => s.revision), (_, _) => unawaited(_load()));
    ref.listen(folderSyncControllerProvider.select((s) => s.lastSync), (_, _) => unawaited(_load()));
    final hint = _hint;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: hint == null ? const SizedBox.shrink() : _label(context, hint),
    );
  }

  Widget _label(BuildContext context, ContinueHint hint) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    return Padding(
      key: ValueKey(hint.chapterId),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Semantics(
        button: true,
        hint: context.l10n.detailsOpensReaderHint,
        child: PressableScale(
          onPressed: () {
            ChapterRecord? chapter;
            for (final c in widget.chapters) {
              if (c.id == hint.chapterId) chapter = c;
            }
            if (chapter != null) widget.open(chapter, hint.resumePage);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: ShapeDecoration(
              color: card,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
              shadows: [
                BoxShadow(
                  color: const Color(0xFF000000).withValues(alpha: context.isDark ? 0.35 : 0.1),
                  blurRadius: 16,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(CupertinoIcons.arrow_branch, size: 12, weight: 700, color: palette.readableAccent(card)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(hint.text(DateTime.now(), l10n: context.l10n),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 1),
                      Text(hint.chapterName,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ],
                  ),
                ),
                Icon(CupertinoIcons.chevron_right, size: 12, weight: 600, color: palette.secondaryText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Layout --------------------------------------------------------------------------------------------------------------

/// [child] with [gap] points under it, and nothing at all while it draws nothing: the bottom inset's `VStack(spacing:
/// 10)`, whose empty banners take no room.
class GapBelow extends SingleChildRenderObjectWidget {
  const GapBelow({super.key, this.gap = 10, required Widget super.child});
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGapBelow(gap);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderGapBelow).gap = gap;
}

class _RenderGapBelow extends RenderProxyBox {
  _RenderGapBelow(this._gap);
  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    final height = child.size.height;
    size = constraints.constrain(Size(child.size.width, height > 0 ? height + _gap : 0));
  }
}

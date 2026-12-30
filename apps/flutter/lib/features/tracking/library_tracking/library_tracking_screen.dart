/// "Track your library" (iOS `LibraryTrackingView` and `LibraryTrackingRows.swift`): pick a tracker, then confirm the
/// match found for each library series without an entry there, or pick another. With a media mode on, a scope
/// picker also offers the anime and Movies & TV list imports.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/tracking/tracker_id.dart';
import '../../../data/tracking/tracker_models.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/search_field.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../domain/media/title_similarity.dart';
import '../../library/library_modes.dart' show modeProvider;
import '../../media_tracking/anime_list_import_view.dart' show AnimeListImportSections, LibraryTrackingScope;
import '../../media_tracking/tv_list_import.dart' show TvListImportSections;
import '../../settings/widgets/settings_controls.dart' show SettingsSegmented;
import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_group.dart';
import '../../settings/widgets/settings_page.dart';
import '../tracking_settings_screen.dart';
import '../tracking_widgets.dart';
import 'library_tracking_store.dart';
import '../../../design/widgets/yorin_page_route.dart';

/// Pushes the page (iOS `Route.trackLibrary(tracker)`).
void openLibraryTracking(BuildContext context, {TrackerId? tracker}) => Navigator.of(context)
    .push(YorinPageRoute<void>(builder: (_) => LibraryTrackingScreen(initialTracker: tracker)));

class LibraryTrackingScreen extends ConsumerStatefulWidget {
  const LibraryTrackingScreen({super.key, this.initialTracker});
  final TrackerId? initialTracker;

  @override
  ConsumerState<LibraryTrackingScreen> createState() => _LibraryTrackingScreenState();
}

class _LibraryTrackingScreenState extends ConsumerState<LibraryTrackingScreen> {
  LibraryTrackingScope _scope = LibraryTrackingScope.manga;
  bool _showingTracked = false;

  LibraryTrackingStore get _store => ref.read(libraryTrackingStoreProvider);

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _store.open(requested: widget.initialTracker));
  }

  Future<void> _logIn() async {
    await Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const TrackingSettingsScreen()));
    if (mounted) await _store.open();
  }

  void _pick(LibraryTrackingSeries series) => showTrackerSheet<void>(context, (_) => _MatchPickerSheet(series: series));

  Future<void> _confirmAll() async {
    final store = _store;
    final count = store.strongMatches.length;
    final link = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(store.tracker == null
            ? context.l10n.trackingLinkStrongMatches(count)
            : context.l10n.trackingLinkStrongMatchesTo(count, store.tracker!.title)),
        message: Text(context.l10n.trackingLinkStrongMessage(TitleSimilarity.strongThreshold)),
        actions: [
          CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(true), child: Text(context.l10n.trackingLinkSeriesCount(count))),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (link ?? false) await store.confirmAllStrong();
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(libraryTrackingStoreProvider);
    final media = ref.watch(modeProvider).flags.media;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => SettingsPage(
        title: context.l10n.trackingTrackYourLibrary,
        children: [
          if (media)
            SettingsGroup(
              hasLeading: false,
              children: [
                SettingsRowBody(
                  minHeight: SettingsMetrics.rowHeight,
                  child: SettingsSegmented<LibraryTrackingScope>(
                    value: _scope,
                    options: [for (final s in LibraryTrackingScope.values) (s, s.title)],
                    onChanged: (s) => setState(() => _scope = s),
                  ),
                ),
              ],
            ),
          ...switch (_scope) {
            LibraryTrackingScope.anime => const [AnimeListImportSections()],
            LibraryTrackingScope.tv => const [TvListImportSections()],
            LibraryTrackingScope.manga => _mangaSections(store),
          },
        ],
      ),
    );
  }

  List<Widget> _mangaSections(LibraryTrackingStore store) {
    final palette = context.palette;
    final tracker = store.tracker;
    return [
      if (store.error case final error?)
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsRowBody(
              minHeight: SettingsMetrics.rowHeight,
              onTap: () => store.error = null,
              child: Row(
                children: [
                  const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 15, color: CupertinoColors.systemRed),
                  const SizedBox(width: 8),
                  Expanded(child: Text(error, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed))),
                ],
              ),
            ),
          ],
        ),
      if (tracker == null)
        SettingsGroup(
          hasLeading: false,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 16),
              child: Column(
                children: [
                  Icon(CupertinoIcons.link, size: 34, color: palette.secondaryText),
                  const SizedBox(height: 12),
                  Text(context.l10n.trackingLogInToATracker, style: IosType.headline.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 12),
                  Text(
                    context.l10n.trackingLogInToATrackerMessage,
                    textAlign: TextAlign.center,
                    style: IosType.subheadline.copyWith(color: palette.secondaryText),
                  ),
                  const SizedBox(height: 12),
                  TrackerCapsuleButton(context.l10n.trackingLogIn, _logIn),
                ],
              ),
            ),
          ],
        )
      else ...[
        _header(store, tracker),
        _needsTracker(store, tracker),
        _tracked(store, tracker),
      ],
    ];
  }

  Widget _header(LibraryTrackingStore store, TrackerId tracker) {
    final palette = context.palette;
    final total = store.series.length;
    final tracked = store.trackedSeries.length;
    final summary = [
      context.l10n.trackingSummarySeries(total),
      context.l10n.trackingSummaryTracked(tracked),
      context.l10n.trackingSummaryToCheck(total - tracked),
      if (store.skippedCount > 0) context.l10n.trackingSummarySkipped(store.skippedCount),
    ].join(' · ');
    return SettingsGroup(
      hasLeading: false,
      children: [
        SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          child: _TrackerChooser(
            selected: tracker,
            trackers: store.trackers,
            choose: (next) => store.select(next),
          ),
        ),
        SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                identifier: 'library-tracking-summary',
                child: Text(summary, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
              ),
              const SizedBox(height: 6),
              ?_searchStatus(store, tracker),
            ],
          ),
        ),
      ],
    );
  }

  Widget? _searchStatus(LibraryTrackingStore store, TrackerId tracker) {
    final palette = context.palette;
    final rows = store.untrackedSeries;
    final done = rows.where((r) => store.states[r.id] is MatchedRow || store.states[r.id] is FailedRow).length;
    Widget progress(int value, int total, String label, String action, VoidCallback onTap) => Row(
          children: [
            Expanded(child: _ProgressBar(value: total == 0 ? 0 : value / total)),
            const SizedBox(width: 8),
            Text(label, style: IosType.caption.tabular.copyWith(color: palette.secondaryText)),
            const SizedBox(width: 8),
            _LinkButton(action, onTap),
          ],
        );
    if (store.bulkProgress case (final bulkDone, final bulkTotal)) {
      return progress(bulkDone, bulkTotal, context.l10n.trackingLinkingProgress(bulkDone, bulkTotal), context.l10n.trackingImportStop, store.cancelBulk);
    }
    if (store.isSearching) {
      return progress(done, rows.length, context.l10n.trackingSearchingProgress(tracker.title, done, rows.length), context.l10n.trackingPause, store.stopSearching);
    }
    if (done < rows.length) {
      return GestureDetector(
        onTap: store.startSearching,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.play_fill, size: 11, color: palette.primary),
            const SizedBox(width: 4),
            Text(context.l10n.trackingResumeSearching, style: IosType.caption.copyWith(color: palette.primary)),
          ],
        ),
      );
    }
    return null;
  }

  Widget _needsTracker(LibraryTrackingStore store, TrackerId tracker) {
    final palette = context.palette;
    final rows = store.untrackedSeries;
    final strong = store.strongMatches.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroup(
          hasLeading: false,
          header: context.l10n.trackingNeedsTracker(rows.length),
          children: [
            if (strong > 0)
              SettingsRowBody(
                minHeight: SettingsMetrics.rowHeight,
                onTap: store.bulkProgress != null ? null : _confirmAll,
                child: Semantics(
                  identifier: 'library-tracking-confirm-all',
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.checkmark_circle_fill, size: 18, color: palette.primary),
                      const SizedBox(width: 10),
                      Text(context.l10n.trackingConfirmAllStrong(strong), style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                    ],
                  ),
                ),
              ),
            if (rows.isEmpty)
              SettingsRowBody(
                minHeight: SettingsMetrics.rowHeight,
                child: Row(
                  children: [
                    Icon(CupertinoIcons.checkmark_seal, size: 18, color: palette.secondaryText),
                    const SizedBox(width: 10),
                    Expanded(child: Text(context.l10n.trackingEverySeriesTracked(tracker.title), style: IosType.body.copyWith(color: palette.secondaryText))),
                  ],
                ),
              ),
            for (final series in rows)
              _NeedsTrackerRow(
                series: series,
                state: store.states[series.id] ?? const QueuedRow(),
                isSkipped: store.skipped.contains(series.id),
                isBusy: store.busy.contains(series.id),
                confirm: (media) => store.confirm(media, series.id),
                otherResults: () => _pick(series),
                skip: () => store.setSkipped(!store.skipped.contains(series.id), series.id),
                retry: store.startSearching,
              ),
          ],
        ),
        if (store.skippedCount > 0 || store.showSkipped)
          Padding(
            padding: const EdgeInsets.fromLTRB(SettingsMetrics.margin + SettingsMetrics.inset, 0, SettingsMetrics.margin + SettingsMetrics.inset, 8),
            child: Row(
              children: [
                Expanded(child: Text(context.l10n.trackingShowSkipped(store.skippedCount), style: IosType.footnote.copyWith(color: palette.secondaryText))),
                CupertinoSwitch(value: store.showSkipped, onChanged: (v) => store.showSkipped = v),
              ],
            ),
          ),
      ],
    );
  }

  Widget _tracked(LibraryTrackingStore store, TrackerId tracker) {
    final palette = context.palette;
    final rows = store.trackedSeries;
    return SettingsGroup(
      hasLeading: false,
      children: [
        SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          onTap: () => setState(() => _showingTracked = !_showingTracked),
          child: Row(
            children: [
              Expanded(
                child: Text(context.l10n.trackingAlreadyTracked(rows.length), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
              ),
              AnimatedRotation(
                turns: _showingTracked ? 0.25 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(CupertinoIcons.chevron_forward, size: 15, color: palette.primary),
              ),
            ],
          ),
        ),
        if (_showingTracked)
          for (final series in rows)
            _TrackedRow(
              series: series,
              tracker: tracker,
              isBusy: store.busy.contains(series.id),
              change: () => _pick(series),
              unlink: () => store.unlink(series.id),
            ),
      ],
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value});
  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: context.palette.onSurface.withValues(alpha: 0.12))),
              FractionallySizedBox(widthFactor: value.clamp(0, 1), child: ColoredBox(color: context.palette.primary)),
            ],
          ),
        ),
      );
}

class _LinkButton extends StatelessWidget {
  const _LinkButton(this.label, this.onTap, {this.color});
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(label, style: IosType.caption.semibold.copyWith(color: color ?? context.palette.primary)),
        ),
      );
}

/// The logged-in trackers as logo chips; the selected one is filled.
class _TrackerChooser extends StatelessWidget {
  const _TrackerChooser({required this.selected, required this.trackers, required this.choose});
  final TrackerId selected;
  final List<TrackerId> trackers;
  final ValueChanged<TrackerId> choose;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final tracker in trackers.isEmpty ? [selected] : trackers) ...[
            Semantics(
              button: true,
              selected: tracker == selected,
              child: GestureDetector(
                onTap: () => choose(tracker),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                  decoration: ShapeDecoration(
                    color: tracker == selected ? palette.primary.withValues(alpha: 0.18) : palette.onSurface.withValues(alpha: 0.06),
                    shape: StadiumBorder(side: BorderSide(color: tracker == selected ? palette.primary : const Color(0x00000000))),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TrackerLogo(tracker: tracker, size: 22),
                      const SizedBox(width: 6),
                      Text(tracker.title, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// A library series without an entry on the tracker: our cover and title, then the best match found (or the
/// search's state), with Confirm, Other results and Skip.
class _NeedsTrackerRow extends StatelessWidget {
  const _NeedsTrackerRow({
    required this.series,
    required this.state,
    required this.isSkipped,
    required this.isBusy,
    required this.confirm,
    required this.otherResults,
    required this.skip,
    required this.retry,
  });

  final LibraryTrackingSeries series;
  final RowState state;
  final bool isSkipped;
  final bool isBusy;
  final ValueChanged<TrackerMedia> confirm;
  final VoidCallback otherResults;
  final VoidCallback skip;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final secondary = IosType.caption.copyWith(color: palette.secondaryText);
    final content = <Widget>[
      ...switch (state) {
        QueuedRow() => [Text(context.l10n.trackingWaitingToSearch, style: secondary), _actions(context, null)],
        SearchingRow() => [
            Row(children: [const CupertinoActivityIndicator(radius: 7), const SizedBox(width: 6), Text(context.l10n.trackingSearching, style: secondary)]),
          ],
        MatchedRow(:final match) => [
            if (match.best case final best?) _MatchCard(match: best) else Text(context.l10n.trackingNoMatchFound, style: secondary),
            _actions(context, match.best),
          ],
        FailedRow(:final message) => [
            Row(
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle, size: 13, color: CupertinoColors.systemOrange),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: CupertinoColors.systemOrange)),
                ),
              ],
            ),
            Row(children: [_LinkButton(context.l10n.trackingTryAgain, retry), const Spacer(), _LinkButton(context.l10n.trackingSearchEllipsis, otherResults)]),
          ],
      },
    ];
    return Opacity(
      opacity: isSkipped ? 0.6 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(width: 36, child: CoverImage(url: series.cover, radius: 4)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(series.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                ),
                if (isSkipped) Text(context.l10n.trackingSkipped, style: IosType.caption2.semibold.copyWith(color: palette.secondaryText)),
              ],
            ),
            for (final c in content) ...[const SizedBox(height: 10), c],
          ],
        ),
      ),
    );
  }

  Widget _actions(BuildContext context, ScoredMedia? best) {
    final palette = context.palette;
    return Row(
      children: [
        if (best != null) ...[
          GestureDetector(
            onTap: isBusy ? null : () => confirm(best.media),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: ShapeDecoration(color: palette.primary.withValues(alpha: isBusy ? 0.4 : 1), shape: const StadiumBorder()),
              child: isBusy
                  ? const CupertinoActivityIndicator(radius: 7, color: Color(0xFFFFFFFF))
                  : Text(context.l10n.trackingConfirm, style: IosType.caption.semibold.copyWith(color: palette.onPrimary)),
            ),
          ),
          const SizedBox(width: 14),
        ],
        _LinkButton(best == null ? context.l10n.trackingSearchEllipsis : context.l10n.trackingOtherResults, otherResults),
        const Spacer(),
        _LinkButton(isSkipped ? context.l10n.trackingUnskip : context.l10n.trackingSkip, skip, color: palette.secondaryText),
      ],
    );
  }
}

/// A tracker entry: cover, title, year · format · status · chapters, and the match score.
class _MatchCard extends StatelessWidget {
  const _MatchCard({required this.match});
  final ScoredMedia match;

  static String details(TrackerMedia media, [L10n? l10n]) => [
        if (media.year != null) '${media.year}',
        ?media.format,
        ?media.status,
        if (media.chapters != null) (l10n ?? currentL10n()).trackingChaptersShort(media.chapters!),
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: ShapeDecoration(
        color: palette.onSurface.withValues(alpha: 0.05),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 44, child: CoverImage(url: match.media.cover, radius: 4)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(match.media.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                const SizedBox(height: 3),
                Text(details(match.media, context.l10n), maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          _ScoreChip(score: match.score),
        ],
      ),
    );
  }
}

/// The match score as a "92 %" chip: green when strong, orange when close, grey otherwise.
class _ScoreChip extends StatelessWidget {
  const _ScoreChip({required this.score});
  final int score;

  @override
  Widget build(BuildContext context) {
    final color = score >= TitleSimilarity.strongThreshold
        ? CupertinoColors.systemGreen.resolveFrom(context)
        : score >= 70
            ? CupertinoColors.systemOrange.resolveFrom(context)
            : context.palette.secondaryText;
    return Semantics(
      label: context.l10n.trackingPercentMatch(score),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: ShapeDecoration(color: color.withValues(alpha: 0.15), shape: const StadiumBorder()),
        child: Text('$score %', style: IosType.caption.bold.tabular.copyWith(color: color)),
      ),
    );
  }
}

/// A series already linked on the tracker; tap to change the entry, long press to unlink.
class _TrackedRow extends StatelessWidget {
  const _TrackedRow({required this.series, required this.tracker, required this.isBusy, required this.change, required this.unlink});
  final LibraryTrackingSeries series;
  final TrackerId tracker;
  final bool isBusy;
  final VoidCallback change;
  final VoidCallback unlink;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return YorinContextMenu(
      cornerRadius: 0,
      iconTint: palette.primary,
      entries: () => [
        YorinMenuAction(label: context.l10n.trackingChangeEntry, icon: CupertinoIcons.arrow_2_circlepath, symbol: 'arrow.triangle.2.circlepath', onTap: change),
        YorinMenuAction(label: context.l10n.trackingUnlink, icon: CupertinoIcons.link, symbol: 'link.badge.minus', destructive: true, onTap: unlink),
      ],
      child: SettingsRowBody(
        minHeight: SettingsMetrics.rowHeight,
        onTap: change,
        padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 8),
        child: Row(
          children: [
            SizedBox(width: 32, child: CoverImage(url: series.cover, radius: 4)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(series.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(CupertinoIcons.link, size: 11, color: palette.secondaryText),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          series.tracks[tracker]?.title ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.caption.copyWith(color: palette.secondaryText),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (isBusy) const CupertinoActivityIndicator(radius: 7),
          ],
        ),
      ),
    );
  }
}

/// "Other results": the top results for a series and a search field, to pick its entry by hand.
class _MatchPickerSheet extends ConsumerStatefulWidget {
  const _MatchPickerSheet({required this.series});
  final LibraryTrackingSeries series;

  @override
  ConsumerState<_MatchPickerSheet> createState() => _MatchPickerSheetState();
}

class _MatchPickerSheetState extends ConsumerState<_MatchPickerSheet> {
  late final _query = TextEditingController(text: widget.series.title);
  List<ScoredMedia> _results = const [];
  bool _loading = false;
  String? _error;

  LibraryTrackingStore get _store => ref.read(libraryTrackingStoreProvider);

  @override
  void initState() {
    super.initState();
    final cached = _store.match(widget.series.id);
    if (cached != null && cached.results.isNotEmpty) {
      _results = cached.results;
    } else {
      Future.microtask(_search);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _query.text.trim();
    if (text.isEmpty) return;
    setState(() => _loading = true);
    try {
      final match = await _store.manualSearch(text, widget.series);
      if (mounted) {
        setState(() {
          _results = match.results;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is TrackerException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final store = _store;
    final tracker = store.tracker;
    final linked = tracker == null ? null : widget.series.tracks[tracker];
    Widget? overlay;
    if (_loading) {
      overlay = const CupertinoActivityIndicator();
    } else if (_error != null) {
      overlay = Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: IosType.body.copyWith(color: palette.secondaryText)));
    } else if (_results.isEmpty) {
      overlay = Text(context.l10n.trackingNoResults, style: IosType.body.copyWith(color: palette.secondaryText));
    }
    return Column(
      children: [
        TrackerSheetBar(
          title: context.l10n.trackingOtherResults,
          leading: TrackerTextButton(context.l10n.commonCancel, () => Navigator.of(context).pop()),
        ),
        SearchFieldRow(controller: _query, placeholder: context.l10n.trackingSearchPlaceholder, onSubmitted: (_) => _search()),
        Expanded(
          child: Stack(
            children: [
              ListView(
                children: [
                  if (linked != null)
                    SettingsGroup(
                      hasLeading: false,
                      header: context.l10n.trackingLinked,
                      children: [
                        SettingsRowBody(
                          minHeight: SettingsMetrics.rowHeight,
                          child: Row(
                            children: [
                              Icon(CupertinoIcons.link, size: 17, color: palette.primary),
                              const SizedBox(width: 10),
                              Expanded(child: Text(linked.title, style: IosType.body.copyWith(color: palette.onSurface))),
                            ],
                          ),
                        ),
                        SettingsRowBody(
                          minHeight: SettingsMetrics.rowHeight,
                          onTap: () {
                            store.unlink(widget.series.id);
                            Navigator.of(context).pop();
                          },
                          child: Text(context.l10n.trackingUnlink, style: IosType.body.copyWith(color: CupertinoColors.systemRed)),
                        ),
                      ],
                    ),
                  SettingsGroup(
                    hasLeading: false,
                    header: widget.series.title,
                    children: [
                      for (final result in _results)
                        SettingsRowBody(
                          minHeight: SettingsMetrics.rowHeight,
                          padding: const EdgeInsets.symmetric(horizontal: SettingsMetrics.inset, vertical: 6),
                          onTap: () {
                            store.confirm(result.media, widget.series.id);
                            Navigator.of(context).pop();
                          },
                          child: _MatchCard(match: result),
                        ),
                    ],
                  ),
                ],
              ),
              if (overlay != null) Center(child: overlay),
            ],
          ),
        ),
      ],
    );
  }
}

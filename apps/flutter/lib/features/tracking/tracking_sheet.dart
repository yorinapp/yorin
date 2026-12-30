/// J2K's tracking sheet for one title (iOS `TrackingSheet`): each tracker's entry (status, chapters, score, dates),
/// or a button to find and link it. Manga and novels share it.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/tracking/track_storage.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracker_models.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../data/tracking/tracking_options.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/compact_date_picker.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../l10n/l10n.dart';
import 'tracker_search_sheet.dart';
import 'tracking_settings_screen.dart' show TrackingSettingsScreen;
import 'tracking_widgets.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_page_route.dart';

/// Opens the tracking sheet for a title. [sourceUrl] is the title's url on its source, which links the server
/// trackers (Komga, Kavita, Suwayomi) without a search. For a book, Hardcover is listed first.
Future<void> showTrackingSheet(
  BuildContext context, {
  required int ownerId,
  required String title,
  TrackKind kind = TrackKind.manga,
  String? sourceUrl,
  bool bookFirst = false,
}) =>
    showTrackerSheet<void>(
      context,
      (sheet) => TrackingSheet(ownerId: ownerId, title: title, kind: kind, sourceUrl: sourceUrl, bookFirst: bookFirst),
      // `TrackingSheet(manga:).presentationDetents([.medium, .large]).formSheetSizing()`.
      detents: true,
    );

/// The trackers the manga sheet lists (iOS `TrackerID.mangaTrackers.filter(\.isAvailable)`): AniList, MyAnimeList,
/// Kitsu and MangaUpdates. No server or coming-soon tracker, so no "Link to" rows.
final List<TrackerId> mangaSheetTrackers = [for (final t in TrackerId.mangaTrackers) if (t.offersLogin) t];

class TrackingSheet extends ConsumerStatefulWidget {
  const TrackingSheet({
    super.key,
    required this.ownerId,
    required this.title,
    this.kind = TrackKind.manga,
    this.sourceUrl,
    this.bookFirst = false,
  });

  final int ownerId;
  final String title;
  final TrackKind kind;
  final String? sourceUrl;
  final bool bookFirst;

  @override
  ConsumerState<TrackingSheet> createState() => _TrackingSheetState();
}

class _TrackingSheetState extends ConsumerState<TrackingSheet> {
  List<TrackRecord> _tracks = const [];
  String? _error;
  double? _behindProgress;
  int _behindCount = 0;
  String? _syncedMessage;
  bool _working = false;

  TrackingManager get _manager => ref.read(trackingManagerProvider.notifier);
  bool get _isManga => widget.kind == TrackKind.manga;

  @override
  void initState() {
    super.initState();
    unawaited(_reload(refresh: true));
  }

  List<TrackRecord> _load() => _manager.storage(widget.kind).tracksOf(widget.ownerId);

  Future<void> _reload({bool refresh = false}) async {
    if (!mounted) return;
    setState(() => _tracks = _load());
    // J2K refreshes linked entries from the tracker when the sheet opens.
    if (!refresh || !_isManga || _tracks.isEmpty) return;
    final report = await _manager.refresh(widget.ownerId, force: true);
    if (!mounted) return;
    setState(() {
      _tracks = _load();
      if (report != null && report.failed.isNotEmpty && _error == null) {
        _error = context.l10n.trackingCouldntRefreshFrom((report.failed.map((t) => t.title).toList()..sort()).join(', '));
      }
    });
    _checkReadBehind();
  }

  /// Aidoku's history sync: marks chapters read up to the trackers' progress, by the Ask / Always / Never option. The
  /// sheet is opened on purpose, so a dismissed prompt shows again.
  void _checkReadBehind() {
    if (!_isManga) return;
    final mode = ref.read(readSyncModeProvider);
    final decision = TrackerReadDecision.decide(
      mode: mode,
      chapters: _chapters(),
      tracks: _tracks,
      interactive: true,
    );
    switch (decision) {
      case ReadNothing():
        setState(() => _behindProgress = null);
      case ReadMark():
        _syncRead();
      case ReadAsk(:final progress, :final count):
        setState(() {
          _behindProgress = progress;
          _behindCount = count;
        });
    }
  }

  List<ChapterRecord> _chapters() => ref.read(chapterRepositoryProvider).chaptersOf(widget.ownerId);

  void _syncRead() {
    final progress = _behindProgress ?? _tracks.fold<double>(0, (m, t) => t.lastChapterRead > m ? t.lastChapterRead : m);
    final count = _manager.syncReadFromTrackers(widget.ownerId);
    if (count > 0) Haptics.play(HapticEvent.success);
    setState(() {
      _behindProgress = null;
      if (count > 0) _syncedMessage = context.l10n.trackingMarkedUpTo(count, chapterLabel(progress));
    });
  }

  /// Runs [action] and shows its error; answers whether it worked.
  Future<bool> _guard(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() => _error = null);
      return true;
    } on TrackerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
    return false;
  }

  // iOS `bind`: a success or failure haptic, then the entries again.
  Future<void> _bind(TrackerMedia media) async {
    final ok = await _guard(() async {
      setState(() => _working = true);
      try {
        await _manager.bind(media, widget.ownerId, kind: widget.kind);
      } finally {
        if (mounted) setState(() => _working = false);
      }
    });
    Haptics.play(ok ? HapticEvent.success : HapticEvent.failure);
    await _reload();
  }

  Future<void> _link(TrackerId tracker) async {
    final url = widget.sourceUrl;
    if (url == null) return;
    await _guard(() async {
      setState(() => _working = true);
      try {
        final notOnServer = context.l10n.trackingTitleNotOnServer(tracker.title);
        final track = await _manager.bindEnhanced(tracker, url, widget.ownerId);
        if (track == null) throw TrackerException.api(notOnServer, tracker: tracker);
      } finally {
        if (mounted) setState(() => _working = false);
      }
    });
    await _reload();
  }

  Future<void> _add(TrackerId tracker) async {
    final media = await showTrackerSearch(context, tracker: tracker, initialQuery: widget.title, novel: !_isManga);
    if (media != null) await _bind(media);
  }

  /// Saves a changed entry at once, as iOS does for every stepper tap and picker change. Only a failure plays a
  /// haptic: a tap per save would be noisy.
  void _save(TrackRecord updated) {
    setState(() => _tracks = [for (final t in _tracks) t.syncId == updated.syncId ? updated : t]);
    unawaited(() async {
      final ok = await _guard(() => _manager.update(updated, kind: widget.kind));
      if (!ok) Haptics.play(HapticEvent.failure);
      if (mounted) setState(() => _tracks = _load());
    }());
  }

  Future<void> _remove(TrackRecord track, {required bool fromTracker}) async {
    await _guard(() => _manager.remove(track, fromTracker: fromTracker, kind: widget.kind));
    await _reload();
  }

  List<TrackerId> _visibleTrackers(TrackingState state) {
    // iOS `TrackingSheet`: a manga lists `TrackerID.mangaTrackers.filter(\.isAvailable)` (AniList, MyAnimeList, Kitsu,
    // MangaUpdates; `offersLogin` here), each saying "Log in from Settings → Tracking" until signed in.
    if (_isManga) return mangaSheetTrackers;
    final base = _isManga
        ? TrackerId.mangaTrackers
        : (widget.bookFirst
            ? [TrackerId.hardcover, TrackerId.aniList, TrackerId.myAnimeList]
            : [TrackerId.aniList, TrackerId.myAnimeList, TrackerId.hardcover]);
    // iOS `NovelTrackingSheet`: once any of the three is logged in (or expired), every one has its section, the others
    // saying "Log in from Settings → Tracking"; with none, the log-in section.
    if (widget.kind == TrackKind.novel) {
      // A novel site (Novel Updates, NovelList) is listed only when logged in or linked: it is logged in under
      // Settings › Tracking › Novel sites.
      final listed = [
        ...base,
        for (final site in TrackerId.novelSiteTrackers)
          if (state.isLoggedIn(site) || _tracks.any((x) => x.syncId == site.id)) site,
      ];
      return listed.any((t) => state.isLoggedIn(t) || state.expired.contains(t)) ? listed : const [];
    }
    final url = widget.sourceUrl;
    return [
      for (final t in base)
        if (_tracks.any((x) => x.syncId == t.id) ||
            state.expired.contains(t) ||
            (state.isLoggedIn(t) && (!t.isEnhanced || (url != null && ref.read(trackingManagerProvider.notifier).client(t).acceptsUrl(url)))))
          t,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackingManagerProvider);
    // A refresh or read sync elsewhere changed entries.
    ref.listen(trackingManagerProvider.select((s) => s.revision), (_, _) {
      if (mounted) setState(() => _tracks = _load());
    });
    final palette = context.palette;
    final trackers = _visibleTrackers(state);
    return Column(
      children: [
        TrackerSheetBar(
          title: context.l10n.trackingTitle,
          // The manga sheet has only its inline title; the novel sheet has a Done button (`NovelTrackingSheet`).
          trailing: _working
              ? const CupertinoActivityIndicator()
              : (_isManga ? null : TrackerTextButton(context.l10n.commonDone, () => Navigator.of(context).pop(), bold: true)),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xxl).plusBottomInset(context),
            children: [
              _syncSection(),
              if (trackers.isEmpty && widget.kind == TrackKind.novel)
                _novelLogInSection(palette)
              else if (trackers.isEmpty)
                GroupedSection(children: [
                  Padding(
                    padding: const EdgeInsets.all(Spacing.l),
                    child: Text(
                      context.l10n.trackingLogInToLink,
                      style: IosType.body.copyWith(color: palette.secondaryText),
                    ),
                  ),
                ]),
              for (final tracker in trackers) _trackerSection(tracker, state),
              if (_error != null) TrackerErrorLine(_error!),
            ],
          ),
        ),
      ],
    );
  }

  /// iOS `NovelTrackingSheet.logInSection`: the three logos overlapping, what to do, a link to the tracking settings,
  /// and which tracker holds what.
  Widget _novelLogInSection(Palette palette) {
    final trackers = widget.bookFirst
        ? const [TrackerId.hardcover, TrackerId.aniList, TrackerId.myAnimeList]
        : const [TrackerId.aniList, TrackerId.myAnimeList, TrackerId.hardcover];
    return GroupedSection(
      footer: context.l10n.trackingNovelFooter,
      children: [
        Semantics(
          container: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 14),
            child: Row(children: [
              SizedBox(
                width: 28 + (trackers.length - 1) * 22,
                height: 28,
                child: Stack(children: [
                  for (final (i, t) in trackers.indexed) Positioned(left: i * 22.0, child: TrackerLogo(tracker: t, size: 28)),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.l10n.trackingNovelLogIn,
                  style: IosType.subheadline.copyWith(color: palette.onSurface),
                ),
              ),
            ]),
          ),
        ),
        TrackerRow(
          title: context.l10n.trackingOpenSettings,
          color: palette.primary,
          leading: Icon(CupertinoIcons.gear, size: 20, color: palette.primary),
          chevron: true,
          onTap: () => Navigator.of(context).push(
            YorinPageRoute<void>(builder: (_) => const TrackingSettingsScreen(showsLibraryTracking: false)),
          ),
        ),
      ],
    );
  }

  Widget _syncSection() {
    final progress = _behindProgress;
    if (progress != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GroupedSection(children: [
            TrackerRow(
              title: context.l10n.trackingMarkUpToAsRead(chapterLabel(progress)),
              color: context.palette.primary,
              leading: Icon(CupertinoIcons.check_mark_circled, size: 20, color: context.palette.primary),
              onTap: _syncRead,
            ),
          ]),
          TrackerFooter(context.l10n.trackingTrackerAhead(_behindCount)),
        ],
      );
    }
    final message = _syncedMessage;
    if (message != null) {
      return GroupedSection(children: [
        // `Label(…, systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)`: the icon is grey too.
        TrackerRow(
          title: message,
          color: context.palette.secondaryText,
          leading: Icon(CupertinoIcons.check_mark_circled_solid, size: 20, color: context.palette.secondaryText),
        ),
      ]);
    }
    return const SizedBox.shrink();
  }

  Widget _trackerSection(TrackerId tracker, TrackingState state) {
    final palette = context.palette;
    TrackRecord? track;
    for (final t in _tracks) {
      if (t.syncId == tracker.id) track = t;
    }
    final children = <Widget>[];
    if (state.expired.contains(tracker)) {
      children.add(TrackerRow(
        title: context.l10n.trackingLoginExpired,
        color: CupertinoColors.systemOrange,
        leading: const SfSymbol('key.slash', size: 17, color: CupertinoColors.systemOrange, fallback: CupertinoIcons.exclamationmark_circle),
      ));
    } else if (!state.isLoggedIn(tracker)) {
      children.add(TrackerRow(title: context.l10n.trackingLogInFromSettings, color: palette.secondaryText));
    } else if (track != null) {
      children.addAll(_editor(tracker, track));
    } else if (tracker.isEnhanced) {
      children.add(TrackerRow(
        title: context.l10n.trackingLinkTo(tracker.title),
        color: palette.primary,
        leading: Icon(CupertinoIcons.add, size: 20, color: palette.primary),
        onTap: () => _link(tracker),
      ));
    } else {
      children.add(TrackerRow(
        title: context.l10n.trackingAddTracking,
        color: palette.primary,
        leading: Icon(CupertinoIcons.add, size: 20, color: palette.primary),
        onTap: () => _add(tracker),
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TrackerSectionHeader(tracker),
        GroupedSection(children: children),
      ],
    );
  }

  List<Widget> _editor(TrackerId tracker, TrackRecord track) {
    final palette = context.palette;
    final client = _manager.client(tracker);
    final scores = client.scoreChoices;
    final total = track.totalChapters;
    final maxChapter = total > 0 ? total.toDouble() : 100000.0;
    return [
      TrackerRow(
        title: track.title.isEmpty ? tracker.title : track.title,
        color: palette.primary,
        trailing: Icon(CupertinoIcons.arrow_up_right_square, size: 18, color: palette.primary),
        onTap: track.trackingUrl.isEmpty ? null : () => launchUrl(Uri.parse(track.trackingUrl), mode: LaunchMode.externalApplication),
      ),
      if (!tracker.isEnhanced) ...[
        // A menu `Picker`: the value with the accent's up and down chevrons, the choices in a menu from the row.
        TrackerMenuRow(
          title: context.l10n.trackingStatus,
          titles: [for (final s in tracker.statuses) s.title],
          selected: tracker.statuses.indexWhere((s) => s.value == track.status),
          value: tracker.statusTitle(track.status),
          onPicked: (i) => _save(track.copyWith(status: tracker.statuses[i].value)),
        ),
      ] else
        TrackerRow(title: context.l10n.trackingStatus, value: tracker.statusTitle(track.status)),
      TrackerRow(
        title: total > 0
            ? context.l10n.trackingChaptersOfTotal(track.lastChapterRead.toInt(), total)
            : context.l10n.trackingChapters(track.lastChapterRead.toInt()),
        trailing: _Stepper(
          onMinus: track.lastChapterRead > 0 ? () => _save(track.copyWith(lastChapterRead: (track.lastChapterRead - 1).clamp(0, maxChapter))) : null,
          onPlus: track.lastChapterRead < maxChapter ? () => _save(track.copyWith(lastChapterRead: (track.lastChapterRead + 1).clamp(0, maxChapter))) : null,
        ),
      ),
      // Score and both dates are always listed, as iOS `TrackEditor`; Novel Updates has no score.
      if (tracker == TrackerId.novelUpdates)
        const SizedBox.shrink()
      else if (scores.isEmpty)
        TrackerRow(title: context.l10n.trackingScore)
      else
        TrackerMenuRow(
          title: context.l10n.trackingScore,
          titles: scores,
          selected: client.scoreIndex(track.score).clamp(0, scores.length - 1),
          onPicked: (i) => _save(track.copyWith(score: client.scoreForIndex(i))),
        ),
      _dateRow(context.l10n.trackingStarted, context.l10n.trackingSetStartedDate, track.startDate, (millis) => _save(track.copyWith(startDate: millis))),
      _dateRow(context.l10n.trackingFinished, context.l10n.trackingSetFinishedDate, track.finishDate, (millis) => _save(track.copyWith(finishDate: millis))),
      TrackerRow(
        title: context.l10n.commonRemove,
        color: CupertinoColors.systemRed,
        onTap: () async {
          final choice = await showCupertinoModalPopup<int>(
            context: context,
            // `.confirmationDialog("Remove tracking?")` with the default title visibility: no title on iPhone.
            builder: (sheet) => CupertinoActionSheet(
              actions: [
                CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(0), child: Text(context.l10n.trackingRemoveHereOnly)),
                if (!tracker.isEnhanced)
                  CupertinoActionSheetAction(
                    isDestructiveAction: true,
                    onPressed: () => Navigator.of(sheet).pop(1),
                    child: Text(context.l10n.trackingAlsoRemoveFrom(tracker.title)),
                  ),
              ],
              cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(), child: Text(context.l10n.commonCancel)),
            ),
          );
          if (choice != null) await _remove(track, fromTracker: choice == 1);
        },
      ),
    ];
  }

  Widget _dateRow(String title, String setTitle, Millis millis, void Function(Millis) onChange) {
    final palette = context.palette;
    if (millis > 0) {
      // A compact `DatePicker`: the date in a grey pill that opens the calendar.
      return TrackerRow(
        title: title,
        trailing: CompactDatePicker(
          label: title,
          date: DateTime.fromMillisecondsSinceEpoch(millis),
          onChanged: (date) => onChange(date.millisecondsSinceEpoch),
        ),
      );
    }
    return TrackerRow(
      title: setTitle,
      color: palette.primary,
      onTap: () => onChange(nowMillis()),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.onMinus, required this.onPlus});
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget button(IconData icon, String label, VoidCallback? onPressed) => Semantics(
          label: label,
          button: true,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 32),
            onPressed: onPressed,
            child: Icon(icon, size: 20, color: onPressed == null ? palette.secondaryText.withValues(alpha: 0.4) : palette.primary),
          ),
        );
    return DecoratedBox(
      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(CupertinoIcons.minus, context.l10n.trackingFewerChapters, onMinus),
          Container(width: 0.5, height: 18, color: palette.separator),
          button(CupertinoIcons.add, context.l10n.trackingMoreChapters, onPlus),
        ],
      ),
    );
  }
}

/// The media tracking sheet, as the manga one: a section per tracker of the title's kind ([TrackerScope]: anime on
/// AniList, MyAnimeList and Kitsu; movies and shows on Trakt and Simkl) with its entry (status, progress, score,
/// dates) or a button to find and link it. With none of them logged in it says which to log in to and links to the
/// tracking settings. Port of `MediaTrackingSheet.swift`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/compact_date_picker.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/yorin_menu.dart';
import '../settings/widgets/settings_group.dart';
import 'media_track_rules.dart';
import 'media_tracking_manager.dart';
import 'media_tracking_providers.dart';
import 'media_tracking_settings.dart';
import 'tracker_logins.dart';
import 'tracker_models.dart';
import 'tracker_scope.dart';
import 'tracker_widgets.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../l10n/l10n.dart';

/// Opens the tracking sheet for a media.
Future<void> showMediaTrackingSheet(
  BuildContext context, {
  required int mediaId,
  required String title,
  required MediaKind kind,
}) =>
    // `.sheet` with `.presentationDetents([.medium, .large])` (`MediaDetailView.swift:294-299`): floating at medium,
    // its toolbar 16 points below the sheet's top.
    showDetentSheet<void>(
      context,
      builder: (context) => MediaTrackingSheet(mediaId: mediaId, title: title, kind: kind),
    );

class MediaTrackingSheet extends ConsumerStatefulWidget {
  const MediaTrackingSheet({super.key, required this.mediaId, required this.title, required this.kind});

  final int mediaId;
  final String title;
  final MediaKind kind;

  @override
  ConsumerState<MediaTrackingSheet> createState() => _MediaTrackingSheetState();
}

class _MediaTrackingSheetState extends ConsumerState<MediaTrackingSheet> {
  String? _error;

  @override
  void initState() {
    super.initState();
    Future(() async {
      final manager = await ref.read(mediaTrackingProvider.future);
      await manager.pull(widget.mediaId, interactive: true, force: true);
    });
  }

  Future<void> _search(MediaTracker tracker) async {
    final picked = await showPageSheet<TrackerMedia>(
      context,
      (_) => MediaTrackSearchPage(tracker: tracker, initialQuery: widget.title, mediaId: widget.mediaId),
    );
    if (picked == null || !mounted) return;
    try {
      await ref.read(mediaTrackingManagerProvider)?.bind(picked, mediaId: widget.mediaId);
      if (mounted) setState(() => _error = null);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _remove(MediaTrackRecord track, {required bool fromTracker}) async {
    try {
      await ref.read(mediaTrackingManagerProvider)?.remove(track, fromTracker: fromTracker);
      if (mounted) setState(() => _error = null);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final manager = ref.watch(mediaTrackingManagerProvider);
    ref.watch(mediaTrackingRevisionProvider);
    final logins = ref.watch(trackerLoginsProvider);
    final scope = TrackerScope.trackers(widget.kind);
    final anyLoggedIn = manager != null && scope.any((t) => manager.service.isLoggedIn(t) || logins.isExpired(t));
    final tracks = ref.watch(mediaTracksProvider(widget.mediaId));
    // `.navigationTitle("Tracking")` inline, no toolbar buttons (`MediaTrackingSheet.swift:58-59`).
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        middle: Text(context.l10n.mediaTracking),
      ),
      child: SafeArea(
        top: false,
        child: manager == null
            ? const LoadingView()
            : ListView(
                padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xl).plusBottomInset(context),
                children: [
                  if (anyLoggedIn)
                    for (final tracker in scope)
                      _TrackerSection(
                        tracker: tracker,
                        manager: manager,
                        logins: logins,
                        mediaId: widget.mediaId,
                        kind: widget.kind,
                        track: tracks.where((t) => t.trackerId == tracker.id).firstOrNull,
                        onAdd: () => _search(tracker),
                        onRemove: _remove,
                      )
                  else
                    _LogInSection(kind: widget.kind, scope: scope),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.xl, vertical: Spacing.s),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            CupertinoIcons.exclamationmark_triangle,
                            size: 14,
                            color: CupertinoColors.systemRed,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(_error!, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// No tracker of the kind logged in: "Log in to Trakt / Simkl to track this title".
class _LogInSection extends StatelessWidget {
  const _LogInSection({required this.kind, required this.scope});

  final MediaKind kind;
  final List<MediaTracker> scope;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SettingsGroup(
      hasLeading: false,
      footer: TrackerScope.tracksWithLine(kind),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.m),
          child: Row(
            children: [
              SizedBox(
                width: 28.0 + 22 * (scope.length - 1),
                height: 28,
                child: Stack(
                  children: [
                    for (var i = 0; i < scope.length; i++)
                      Positioned(
                        left: i * 22.0,
                        child: TrackerLogo(tracker: scope[i], size: 28),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: Spacing.m),
              Expanded(
                child: Text(
                  TrackerScope.logInLine(kind),
                  style: IosType.subheadline.copyWith(color: palette.onSurface),
                ),
              ),
            ],
          ),
        ),
        SettingsRow(
          title: context.l10n.mediaOpenTrackingSettings,
          icon: CupertinoIcons.gear,
          onTap: () => openMediaTrackingSettings(context),
        ),
      ],
    );
  }
}

class _TrackerSection extends StatelessWidget {
  const _TrackerSection({
    required this.tracker,
    required this.manager,
    required this.logins,
    required this.mediaId,
    required this.kind,
    required this.track,
    required this.onAdd,
    required this.onRemove,
  });

  final MediaTracker tracker;
  final MediaTrackingManager manager;
  final TrackerLogins logins;
  final int mediaId;
  final MediaKind kind;
  final MediaTrackRecord? track;
  final VoidCallback onAdd;
  final Future<void> Function(MediaTrackRecord track, {required bool fromTracker}) onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final Widget content;
    final track = this.track;
    if (logins.isExpired(tracker) && !tracker.isTv) {
      content = _note(
        context,
        CupertinoIcons.lock_slash,
        context.l10n.mediaLoginExpiredLogInAgain,
        CupertinoColors.systemOrange,
      );
    } else if (!manager.service.isLoggedIn(tracker)) {
      content = Padding(
        padding: const EdgeInsets.all(Spacing.l),
        child: Text(context.l10n.mediaLogInFromSettings, style: IosType.body.copyWith(color: palette.secondaryText)),
      );
    } else if (track != null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SyncRow(manager: manager, mediaId: mediaId, track: track),
          MediaTrackEditor(
            tracker: tracker,
            track: track,
            kind: kind,
            manager: manager,
            onRemove: (fromTracker) => onRemove(track, fromTracker: fromTracker),
          ),
        ],
      );
    } else {
      content = CupertinoButton(
        padding: const EdgeInsets.all(Spacing.l),
        alignment: Alignment.centerLeft,
        onPressed: onAdd,
        child: Row(
          children: [
            Icon(CupertinoIcons.add, size: 18, color: palette.primary),
            const SizedBox(width: 8),
            Text(context.l10n.mediaAddTracking, style: IosType.body.copyWith(color: palette.primary)),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.l, 6),
            child: Semantics(
              header: true,
              child: Row(
                children: [
                  TrackerLogo(tracker: tracker, size: 22),
                  const SizedBox(width: 8),
                  Text(tracker.title, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: DecoratedBox(
              decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(10)),
              child: ClipRRect(borderRadius: BorderRadius.circular(10), child: content),
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, IconData icon, String text, Color color) => Padding(
    padding: const EdgeInsets.all(Spacing.l),
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: IosType.subheadline.copyWith(color: color)),
        ),
      ],
    ),
  );
}

class _SyncRow extends ConsumerWidget {
  const _SyncRow({required this.manager, required this.mediaId, required this.track});

  final MediaTrackingManager manager;
  final int mediaId;
  final MediaTrackRecord track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(mediaTrackSyncStateProvider((mediaId: mediaId, trackerId: track.trackerId)));
    return switch (state) {
      SyncedState() => const SizedBox.shrink(),
      SyncingState() => Padding(
        padding: const EdgeInsets.all(Spacing.l),
        child: Row(
          children: [
            const CupertinoActivityIndicator(radius: 8),
            const SizedBox(width: 8),
            Text(context.l10n.mediaSyncingEllipsis, style: IosType.body.copyWith(color: palette.secondaryText)),
          ],
        ),
      ),
      QueuedState() => CupertinoButton(
        padding: const EdgeInsets.all(Spacing.l),
        alignment: Alignment.centerLeft,
        onPressed: () => manager.retry(mediaId, track.trackerId),
        child: Row(
          children: [
            const Icon(CupertinoIcons.clock, size: 16, color: CupertinoColors.systemOrange),
            const SizedBox(width: 8),
            Text(context.l10n.mediaWaitingToSyncRetry, style: IosType.body.copyWith(color: CupertinoColors.systemOrange)),
          ],
        ),
      ),
      FailedState(:final message, :final needsLogin) => Padding(
        padding: const EdgeInsets.all(Spacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 14, color: CupertinoColors.systemRed),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(message, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed)),
                ),
              ],
            ),
            if (!needsLogin)
              CupertinoButton(
                padding: const EdgeInsets.only(top: 6),
                minimumSize: Size.zero,
                onPressed: () => manager.retry(mediaId, track.trackerId),
                child: Text(context.l10n.commonRetry, style: IosType.body.copyWith(color: palette.primary)),
              ),
          ],
        ),
      ),
    };
  }
}

/// One entry: title (opens the tracker), status, progress (episodes; a season and episode for TV; Watched / Not
/// watched for a movie), score, start and finish dates (not for Trakt and Simkl, which keep none).
class MediaTrackEditor extends StatelessWidget {
  const MediaTrackEditor({
    super.key,
    required this.tracker,
    required this.track,
    required this.kind,
    required this.manager,
    required this.onRemove,
  });

  final MediaTracker tracker;
  final MediaTrackRecord track;
  final MediaKind kind;
  final MediaTrackingManager manager;
  final void Function(bool fromTracker) onRemove;

  void _save(MediaTrackRecord updated) => manager.update(updated);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final scores = manager.scoreChoices(tracker);
    final scoreIndex = manager.scoreIndex(MediaTrackRules.scaleUnits(track.score, tracker), tracker);
    final isTv = tracker.isTv;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(
          context,
          title: track.title.isEmpty ? tracker.title : track.title,
          trailing: Icon(CupertinoIcons.arrow_up_right_square, size: 18, color: palette.primary),
          onTap: () {
            final url = Uri.tryParse(track.remoteUrl);
            if (url != null && track.remoteUrl.isNotEmpty) launchUrl(url, mode: LaunchMode.externalApplication);
          },
          semanticsHint: context.l10n.mediaOpensEntryOn(tracker.title),
        ),
        // Status and Score are menu `Picker`s: the value with the accent's chevrons, the choices in a menu.
        _menuRow(
          context,
          title: context.l10n.mediaStatus,
          titles: [for (final s in AnimeStatus.ordered) s.title(tracker, context.l10n)],
          selected: AnimeStatus.ordered.indexOf(track.animeStatus),
          onPicked: (index) => _save(track.edit(status: AnimeStatus.ordered[index].value)),
        ),
        ..._progressRows(context),
        _menuRow(
          context,
          title: context.l10n.mediaScore,
          titles: scores,
          selected: scoreIndex.clamp(0, scores.length - 1),
          onPicked: (index) =>
              _save(track.edit(score: MediaTrackRules.storedUnits(manager.scoreForIndex(index, tracker), tracker))),
        ),
        if (!isTv) ...[
          _dateRow(context, context.l10n.mediaStarted, context.l10n.mediaSetStartedDate, track.startDate, (millis) => _save(track.edit(startDate: millis))),
          _dateRow(context, context.l10n.mediaFinished, context.l10n.mediaSetFinishedDate, track.finishDate, (millis) => _save(track.edit(finishDate: millis))),
        ],
        _row(
          context,
          title: context.l10n.commonRemove,
          destructive: true,
          chevron: false,
          onTap: () async {
            // `.confirmationDialog("Remove tracking?")`: no title on iPhone.
            final choice = await showActionSheet(
              context,
              actions: [(context.l10n.mediaRemoveHereOnly, false), (context.l10n.mediaAlsoRemoveFrom(tracker.title), true)],
            );
            if (choice != null) onRemove(choice == 1);
          },
        ),
      ],
    );
  }

  List<Widget> _progressRows(BuildContext context) {
    final palette = context.palette;
    switch (kind) {
      case MediaKind.movie:
        final watched = track.lastEpisodeSeen >= 1;
        return [
          _row(
            context,
            title: context.l10n.mediaWatched,
            trailing: CupertinoSwitch(
              value: watched,
              activeTrackColor: palette.primary,
              onChanged: (value) =>
                  _save(TvTrackRules.movieToggled(track, watched: value, now: DateTime.now().millisecondsSinceEpoch)),
            ),
            semanticsHint: watched ? context.l10n.mediaWatched : context.l10n.mediaNotWatched,
          ),
        ];
      case MediaKind.tv:
        final code = track.progress;
        return [
          _stepperRow(
            context,
            title: context.l10n.mediaEpisodeCode(TvEpisodeCode.label(code) ?? '–'),
            onMinus: () => _save(track.edit(lastEpisodeSeen: TvTrackRules.stepped(code, -1).toDouble())),
            onPlus: () => _save(track.edit(lastEpisodeSeen: TvTrackRules.stepped(code, 1).toDouble())),
          ),
        ];
      case MediaKind.anime:
      case MediaKind.other:
        final max = track.totalEpisodes > 0 ? track.totalEpisodes : 10000;
        return [
          _stepperRow(
            context,
            title: track.totalEpisodes > 0
                ? context.l10n.mediaEpisodesProgressTotal(track.progress, track.totalEpisodes)
                : context.l10n.mediaEpisodesProgress(track.progress),
            onMinus: track.progress <= 0
                ? null
                : () => _save(track.edit(lastEpisodeSeen: (track.progress - 1).toDouble())),
            onPlus: track.progress >= max
                ? null
                : () => _save(track.edit(lastEpisodeSeen: (track.progress + 1).toDouble())),
          ),
        ];
    }
  }

  Widget _menuRow(
    BuildContext context, {
    required String title,
    required List<String> titles,
    required int selected,
    required ValueChanged<int> onPicked,
  }) => Builder(
    builder: (row) => _row(
      row,
      title: title,
      chevron: false,
      trailing: Flexible(child: MenuPickerValue(selected >= 0 && selected < titles.length ? titles[selected] : '')),
      onTap: () async {
        final picked = await showYorinPicker<int>(
          row,
          options: [for (var i = 0; i < titles.length; i++) i],
          titleOf: (i) => titles[i],
          current: selected,
          alignEnd: true,
        );
        if (picked != null && picked != selected) onPicked(picked);
      },
    ),
  );

  Widget _stepperRow(
    BuildContext context, {
    required String title,
    required VoidCallback? onMinus,
    required VoidCallback? onPlus,
  }) {
    final palette = context.palette;
    return _row(
      context,
      title: title,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StepButton(icon: CupertinoIcons.minus, label: context.l10n.mediaDecrement, onPressed: onMinus),
          Container(width: 0.5, height: 20, color: palette.separator),
          _StepButton(icon: CupertinoIcons.plus, label: context.l10n.mediaIncrement, onPressed: onPlus),
        ],
      ),
    );
  }

  Widget _dateRow(BuildContext context, String title, String setTitle, Millis millis, ValueChanged<Millis> onChanged) {
    final palette = context.palette;
    if (millis > 0) {
      // A compact `DatePicker`: the date in a grey pill that opens the calendar.
      return _row(
        context,
        title: title,
        chevron: false,
        trailing: CompactDatePicker(
          label: title,
          date: DateTime.fromMillisecondsSinceEpoch(millis),
          onChanged: (date) => onChanged(date.millisecondsSinceEpoch),
        ),
      );
    }
    return _row(
      context,
      title: setTitle,
      titleColor: palette.primary,
      chevron: false,
      onTap: () => onChanged(DateTime.now().millisecondsSinceEpoch),
    );
  }

  Widget _row(
    BuildContext context, {
    required String title,
    String? detail,
    Widget? trailing,
    VoidCallback? onTap,
    bool destructive = false,
    bool chevron = true,
    Color? titleColor,
    String? semanticsHint,
  }) {
    final palette = context.palette;
    final color = destructive ? CupertinoColors.systemRed : (titleColor ?? palette.onSurface);
    final row = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.separator, width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: IosType.body.copyWith(color: color), maxLines: 2),
          ),
          if (detail != null) Text(detail, style: IosType.body.copyWith(color: palette.secondaryText)),
          ?trailing,
          if (detail != null && onTap != null && chevron) ...[
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_up_chevron_down, size: 13, color: palette.secondaryText),
          ],
        ],
      ),
    );
    return Semantics(
      hint: semanticsHint,
      button: onTap != null,
      child: onTap == null ? row : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: row),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    minimumSize: const Size(44, 32),
    onPressed: onPressed,
    child: Semantics(
      label: label,
      child: Icon(icon, size: 16, color: onPressed == null ? context.palette.secondaryText : context.palette.primary),
    ),
  );
}

/// Searches a tracker to link the title. Trakt and Simkl first look the title up by its IMDb id, and show only
/// results of the title's kind. Pops the picked [TrackerMedia].
class MediaTrackSearchPage extends ConsumerStatefulWidget {
  const MediaTrackSearchPage({super.key, required this.tracker, required this.initialQuery, required this.mediaId});

  final MediaTracker tracker;
  final String initialQuery;
  final int mediaId;

  @override
  ConsumerState<MediaTrackSearchPage> createState() => _MediaTrackSearchPageState();
}

class _MediaTrackSearchPageState extends ConsumerState<MediaTrackSearchPage> {
  late final TextEditingController _query = TextEditingController(text: widget.initialQuery);
  List<TrackerMedia> _results = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future(() => _run(lookUp: true));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _run({required bool lookUp}) async {
    setState(() => _loading = true);
    try {
      final manager = await ref.read(mediaTrackingProvider.future);
      final results = await manager.search(
        _query.text,
        tracker: widget.tracker,
        mediaId: widget.mediaId,
        lookUp: lookUp,
      );
      if (!mounted) return;
      setState(() {
        _results = results;
        _error = results.isEmpty ? context.l10n.mediaNoResults : null;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background,
        middle: Text(context.l10n.mediaSearchTracker(widget.tracker.title)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.primary)),
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            SearchFieldRow(controller: _query, placeholder: context.l10n.mediaSearch, onSubmitted: (_) => _run(lookUp: false)),
            Expanded(
              child: _loading
                  ? const LoadingView()
                  : _results.isEmpty
                  ? Center(
                      child: Text(_error ?? '', style: IosType.body.copyWith(color: palette.secondaryText)),
                    )
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, i) =>
                          _ResultRow(media: _results[i], onTap: () => Navigator.of(context).pop(_results[i])),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.media, required this.onTap});

  final TrackerMedia media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final subtitle = [
      media.format,
      media.status,
      media.year?.toString(),
      media.chapters == null ? null : '${media.chapters} episodes',
    ].whereType<String>().join(' · ');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 52, child: CoverImage(url: media.cover, radius: 4)),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(media.title, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

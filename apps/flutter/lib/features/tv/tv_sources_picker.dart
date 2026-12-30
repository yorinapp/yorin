/// The source picker on TV (Android `TvSourcesPicker.kt`): a full-height panel on the right listing every stream,
/// add-on by add-on (name, qualities), in the order the phone sheet ranks them, each row with its detail line, big
/// enough to read from the couch; trailers and outside links follow, then the providers still searching or failed.
///
/// It lists a Movies & TV title's streams (the add-on and plugin lookup); other titles keep the phone picker.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../domain/media/media.dart' hide StreamProvider;
import '../../l10n/l10n.dart';
import '../../design/theme.dart';
import '../media_providers/core/torbox.dart';
import '../media_providers/core/torrent_models.dart';
import '../media_providers/providers.dart';
import '../media_providers/torrent/torrent_settings.dart';
import '../media_providers/ui/torrent_settings_screen.dart';
import '../media_sources/play_quick_start.dart';
import '../media_sources/stream_filters.dart' show StreamGroupState;
import 'tv_search_page.dart' show TvChip;
import '../media_providers/core/pick_facts.dart';
import '../media_sources/media_source_picker.dart' show StremioListConfig;
import '../media_sources/stream_lookup.dart';
import 'tv_widgets.dart';

/// Opens the panel. [onPick] gets the picked stream first, then the others for failover; the panel closes first.
Future<void> showTvSourcesPicker(
  BuildContext context, {
  required StremioListConfig config,
  required ValueChanged<List<MediaStream>> onPick,
  void Function(String addon, String entryUrl)? onRememberAddon,
  bool supportsMkv = true,
  PlayQuickStart? quickStart,
}) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: config.title,
      barrierColor: const Color(0xB3000000),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialog, _, _) => TvShortcuts(
        child: TvSourcesPanel(
          config: config,
          supportsMkv: supportsMkv,
          quickStart: tvQuickStart(dialog, quickStart),
          onRememberAddon: onRememberAddon,
          onPick: (streams) {
            Navigator.of(dialog).pop();
            onPick(streams);
          },
        ),
      ),
    );

class TvStreamList extends ConsumerStatefulWidget {
  const TvStreamList({
    super.key,
    required this.config,
    required this.onPick,
    this.onRememberAddon,
    this.supportsMkv = true,
    this.lookup,
    this.quickStart,
  });

  final StremioListConfig config;
  final ValueChanged<List<MediaStream>> onPick;
  final void Function(String addon, String entryUrl)? onRememberAddon;
  final bool supportsMkv;

  /// A lookup made ahead (a test's); the panel makes the shared one for the config's key otherwise.
  final StreamLookup? lookup;

  /// "Continue with [source]" and "Play best match" above the list (Settings > "When I press Play" > Always ask). Its
  /// callbacks must close the panel first.
  final PlayQuickStart? quickStart;

  @override
  ConsumerState<TvStreamList> createState() => _TvStreamListState();
}

class _TvStreamListState extends ConsumerState<TvStreamList> {
  StreamLookup? _lookup;
  final _expanded = StreamGroupState();
  final _first = FocusNode(debugLabel: 'TvSources first');
  var _selection = PickerSelection();
  var _availability = TorrentAvailability.off;
  var _torBoxCached = <String>{};
  var _askedTorrents = -1;
  String? _starting;
  int? _freeBytes;

  /// Focus goes to the first stream once: later answers must not pull it back while the viewer moves.
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  /// What torrent streaming allows and the room left, asked alongside the lookup (neither holds it up).
  Future<void> _probe() async {
    try {
      final availability = await ref.read(torrentStreamingProvider).availability();
      if (mounted) setState(() => _availability = availability);
      final free = await ref.read(freeSpaceProbeProvider).freeBytes();
      if (mounted) setState(() => _freeBytes = free);
    } on Object {
      // No engine here: torrents stay hidden.
    }
  }

  Future<void> _open() async {
    unawaited(_probe());
    final made = widget.lookup ?? await StreamLookup.shared(key: widget.config.lookupKey, jobs: widget.config.jobs);
    if (!mounted) return;
    made.originId = widget.config.originId;
    made.addListener(_changed);
    made.start();
    setState(() => _lookup = made);
    _changed();
  }

  /// TorBox is asked about the torrents found so far, again whenever more arrive.
  void _changed() {
    if (!mounted) return;
    setState(() {});
    final torrents = _lookup?.result.torrents ?? const <StremioTorrent>[];
    if (torrents.isEmpty || torrents.length == _askedTorrents) return;
    _askedTorrents = torrents.length;
    unawaited(() async {
      try {
        final service = await ref.read(torBoxServiceProvider.future);
        final cached = await service.cached(torrents);
        if (mounted) setState(() => _torBoxCached = cached);
      } on Object {
        // No TorBox key: nothing is cached.
      }
    }());
  }

  @override
  void dispose() {
    _first.dispose();
    _lookup?.removeListener(_changed);
    super.dispose();
  }

  bool _playable(StremioPick pick) {
    final container = switch (pick) {
      WebPick(:final item) => item.stream.container,
      TorBoxPick(:final torrent) || TorrentPick(:final torrent) => torrent.container,
    };
    return container != StreamContainer.mkv || widget.supportsMkv;
  }

  String? _tooBigLine(StremioTorrent torrent) {
    final size = TorrentSpace.sizeOf(torrent);
    final free = _freeBytes;
    if (size == null || free == null || TorrentSpace.fits(size, free: free)) return null;
    return TorrentSpace.tooBigLine(size: size, free: free);
  }

  void _choose(StremioPick pick, String addon, List<MediaStream> all) {
    switch (pick) {
      case WebPick(:final item):
        HapticFeedback.lightImpact();
        final entry = widget.config.entryUrl;
        if (entry != null) widget.onRememberAddon?.call(addon, entry);
        widget.onPick([item.stream, ...all.where((s) => s != item.stream)]);
      case TorBoxPick(:final torrent):
        unawaited(_pickTorBox(torrent, all));
      case TorrentPick(:final torrent):
        unawaited(_start(torrent));
    }
  }

  /// A torrent TorBox has cached: the player resolves TorBox's link when it opens, the web streams behind it.
  Future<void> _pickTorBox(StremioTorrent torrent, List<MediaStream> all) async {
    HapticFeedback.lightImpact();
    final service = await ref.read(torBoxServiceProvider.future);
    final offer = service.offer(torrent, episode: widget.config.torrentEpisode);
    widget.onPick([offer, ...all]);
  }

  /// A torrent the viewer picked: the first time the one-time explanation shows, then it starts and plays on its own.
  Future<void> _start(StremioTorrent torrent) async {
    HapticFeedback.lightImpact();
    final streaming = ref.read(torrentStreamingProvider);
    final problem = await streaming.spaceProblem(torrent);
    if (!mounted) return;
    if (problem != null) {
      await _alert(context.l10n.mediaCouldNotStartTorrent, problem);
      return;
    }
    if (!ref.read(torrentSettingsProvider).acknowledged) {
      final accepted = await _explain();
      if (!accepted || !mounted) return;
      await ref.read(torrentSettingsProvider.notifier).setAcknowledged(true);
    }
    setState(() => _starting = torrent.key);
    try {
      final stream = await streaming.start(torrent, episode: widget.config.torrentEpisode);
      if (mounted) widget.onPick([stream]);
    } catch (e) {
      final availability = await streaming.availability();
      if (mounted) {
        setState(() {
          _availability = availability;
          _starting = null;
        });
        await _alert(context.l10n.mediaCouldNotStartTorrent, lookupErrorText(e));
      }
    } finally {
      if (mounted && _starting != null) setState(() => _starting = null);
    }
  }

  /// The one-time torrent explanation as a centred card: Cancel and Play are focusable buttons.
  Future<bool> _explain() async {
    final accepted = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.l10n.commonCancel,
      barrierColor: const Color(0xB3000000),
      pageBuilder: (dialog, _, _) => TvShortcuts(
        child: Center(
          child: SizedBox(
            width: TvLayout.of(context).px(1100),
            height: TvLayout.of(context).px(760),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(TvLayout.of(context).px(28)),
              child: ColoredBox(
                color: context.palette.background,
                child: FocusScope(
                  autofocus: true,
                  child: TorrentExplanation(onAccept: () => Navigator.of(dialog).pop(true), onCancel: () => Navigator.of(dialog).pop(false)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return accepted ?? false;
  }

  Future<void> _alert(String title, String message) => showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: title,
        barrierColor: const Color(0xB3000000),
        pageBuilder: (dialog, _, _) => TvShortcuts(
          child: TvPanelShell(
            title: title,
            child: TvStreamMessage(message: message, onClose: () => Navigator.of(dialog).pop()),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final layout = TvLayout.of(context);
    final lookup = _lookup;
    final rows = <Widget>[];
    var firstTaken = false;
    // The first stream row (or link) takes [_first]; the rows still searching never do.
    Widget row(Widget Function(FocusNode? node) build, {bool takesFocus = true}) {
      final node = takesFocus && !firstTaken ? _first : null;
      if (node != null) firstTaken = true;
      return build(node);
    }

    if (widget.quickStart case final quick?) {
      rows.addAll(tvQuickStartRows(context, quick, () {
        final node = !firstTaken ? _first : null;
        if (node != null) firstTaken = true;
        return node;
      }));
    }

    if (lookup != null) {
      final result = lookup.result;
      final all = result.streams;
      final torrentState = TorrentPickerState(
        result,
        availability: _availability,
        torBoxCached: _torBoxCached,
        engineAvailable: ref.read(torrentStreamingProvider).isAvailable,
      );
      final originName = lookup.rows.where((r) => r.id == widget.config.originId).firstOrNull?.name;
      final groups = StreamLookup.pinned(
        StremioStreamGroups.groups(playable: result.playable, torrents: torrentState.torrents, torbox: torrentState.torbox),
        originName,
        (g) => g.name,
      );
      final facts = <StremioPick, StreamFacts>{};
      StreamFacts factsOf(StremioPick pick) => facts[pick] ??= PickFacts.of(pick, anime: widget.config.showsKind);
      final picks = [
        for (final group in groups)
          for (final pick in group.picks) (addon: group.name, pick: pick),
      ];
      final facets = StreamPicker.facets([for (final p in picks) factsOf(p.pick)]);
      if (!facets.isEmpty) rows.add(_TvFilterChips(facets: facets, selection: _selection, onChanged: (s) => setState(() => _selection = s)));
      final best = StreamPicker.bestMatch<({String addon, StremioPick pick})>(
        picks.where((p) => !p.pick.isTorrent && _playable(p.pick)).toList(),
        (p) => factsOf(p.pick),
        _selection,
      );
      if (best != null) {
        rows.add(TvPickHeading(l10n.mediaBestMatchFrom(best.addon), accent: true));
        rows.add(row((node) => _pickRow(best.pick, best.addon, all, node)));
      }
      for (final group in groups) {
        final open = _expanded.isExpanded(group.name);
        final visible = StreamPicker.visible<StremioPick>(
          group.picks,
          facts: factsOf,
          selection: _selection,
          expanded: open,
        );
        if (visible.rows.isEmpty) continue;
        rows.add(TvPickHeading(group.name));
        rows.add(TvPickCaption('${group.qualities} · ${l10n.tvStreamCount(visible.matching)}'));
        for (final pick in visible.rows) {
          rows.add(row((node) => _pickRow(pick, group.name, all, node)));
        }
        if (visible.canExpand) {
          rows.add(row((node) => TvPickRow(
                title: open ? l10n.mediaShowFewer : l10n.mediaShowAllCount(visible.matching),
                focusNode: node,
                accent: true,
                onSelect: () => setState(() => _expanded.toggle(group.name)),
              )));
        }
      }
      final links = [...result.trailers, ...result.externalLinks];
      if (links.isNotEmpty) {
        rows.add(TvPickHeading(l10n.mediaTrailersAndLinks, accent: true));
        for (final link in links) {
          rows.add(row((node) => TvPickRow(
                title: link.title,
                subtitle: link.addonName,
                focusNode: node,
                icon: CupertinoIcons.arrow_up_right_square,
                onSelect: () {
                  final uri = Uri.tryParse(link.url);
                  if (uri != null) unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
                },
              )));
        }
      }
      final waiting = lookup.orderedRows.where((r) => r.state.isSearching).toList();
      final failed = lookup.failures;
      for (final r in [...waiting, ...failed.where((f) => !waiting.contains(f))]) {
        rows.add(row((node) => TvPickRow(
              title: r.name,
              subtitle: r.state.isSearching ? l10n.browseSearching : '${r.state.phase == LookupPhase.timedOut ? l10n.mediaTimedOut : l10n.mediaFailed} · ${l10n.commonRetry}',
              focusNode: node,
              icon: CupertinoIcons.arrow_up_right_square,
              onSelect: () {
                if (!r.state.isSearching) lookup.retry(r.id);
              },
            ), takesFocus: false));
      }
      if (lookup.isFinished && groups.isEmpty && links.isEmpty) {
        rows.add(TvPickMessage(lookup.rows.isEmpty ? l10n.mediaNoStreamsAddHint : l10n.mediaNoStreams));
      }
      if (torrentState.hiddenLine case final hidden?) rows.add(TvPickCaption(hidden));
    } else {
      rows.add(TvPickMessage(l10n.mediaLoading));
    }
    if (!_focused && firstTaken) {
      _focused = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _first.requestFocus();
      });
    }

    return Stack(
      children: [
        SingleChildScrollView(
          clipBehavior: Clip.none,
          padding: EdgeInsets.only(bottom: layout.px(TvMetrics.safeVertical)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: layout.px(8), children: rows),
        ),
        if (_starting != null)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xCC000000),
              child: Center(child: Text(l10n.mediaStartingTorrent, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.text))),
            ),
          ),
      ],
    );
  }

  /// A stream's row: quality with a TB or P2P mark, the detail line, and the room it needs when a torrent is too big.
  Widget _pickRow(StremioPick pick, String addon, List<MediaStream> all, FocusNode? node) {
    final l10n = context.l10n;
    String? line;
    var mark = '';
    final big = pick is TorrentPick ? _tooBigLine(pick.torrent) : null;
    switch (pick) {
      case WebPick(:final item):
        line = item.detailLine;
      case TorBoxPick(:final torrent):
        mark = '  ${TorBoxStreams.debridCode} ⚡';
        line = '${TorBoxStreams.label(torrent.addonName)} · ${torrent.detailLine}';
      case TorrentPick(:final torrent):
        mark = '  P2P';
        line = torrent.detailLine;
    }
    return TvPickRow(
      title: '${pick.quality ?? l10n.mediaQualityAuto}$mark',
      subtitle: [?line, ?big].isEmpty ? null : [?line, ?big].join('\n'),
      focusNode: node,
      enabled: _playable(pick) && big == null,
      onSelect: () => _choose(pick, addon, all),
    );
  }
}

/// The filter chips (quality, version, type, language) as a row the D-pad walks, then Clear.
class _TvFilterChips extends StatelessWidget {
  const _TvFilterChips({required this.facets, required this.selection, required this.onChanged});

  final PickerFacets facets;
  final PickerSelection selection;
  final ValueChanged<PickerSelection> onChanged;

  static Set<T> _toggle<T>(Set<T> set, T value) => set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return FocusTraversalGroup(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.symmetric(vertical: layout.px(8)),
        child: Row(
          spacing: layout.px(12),
          children: [
            for (final v in facets.qualities)
              TvChip(label: v.title, selected: selection.qualities.contains(v), onSelect: () => onChanged(selection.copyWith(qualities: _toggle(selection.qualities, v)))),
            for (final v in facets.versions)
              TvChip(label: v.title, selected: selection.versions.contains(v), onSelect: () => onChanged(selection.copyWith(versions: _toggle(selection.versions, v)))),
            for (final v in facets.kinds)
              TvChip(label: v.title, selected: selection.kinds.contains(v), onSelect: () => onChanged(selection.copyWith(kinds: _toggle(selection.kinds, v)))),
            for (final v in facets.languages)
              TvChip(label: v, selected: selection.languages.contains(v), onSelect: () => onChanged(selection.copyWith(languages: _toggle(selection.languages, v)))),
            if (!selection.isEmpty) TvChip(label: context.l10n.mediaClear, onSelect: () => onChanged(PickerSelection())),
          ],
        ),
      ),
    );
  }
}

/// A message with one OK button, in the panel's frame.
class TvStreamMessage extends StatelessWidget {
  const TvStreamMessage({super.key, required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: layout.px(16),
      children: [
        TvPickCaption(message),
        TvPickRow(title: context.l10n.commonOk, accent: true, icon: CupertinoIcons.checkmark, onSelect: onClose),
      ],
    );
  }
}

/// "Continue with [source]" and "Play best match" (and the note on why Where to watch opened) as the first rows; [node]
/// hands out the focus node of the first one that takes focus.
List<Widget> tvQuickStartRows(BuildContext context, PlayQuickStart quick, FocusNode? Function() node) {
  final l10n = context.l10n;
  return [
    if (quick.note case final note?) TvPickCaption(note),
    if (quick.remembered case final remembered?)
      TvPickRow(
        title: l10n.mediaContinueWith(remembered),
        subtitle: l10n.mediaContinueWithDetail,
        focusNode: node(),
        accent: true,
        icon: CupertinoIcons.arrow_uturn_right_circle_fill,
        onSelect: quick.continueWithRemembered,
      ),
    TvPickRow(
      title: l10n.mediaPlayBestMatch,
      subtitle: l10n.mediaPlayBestMatchDetail,
      focusNode: node(),
      accent: true,
      icon: CupertinoIcons.play_circle_fill,
      onSelect: quick.playBest,
    ),
  ];
}

/// The quick start closing the panel before its action, as the phone sheet does.
PlayQuickStart? tvQuickStart(BuildContext dialog, PlayQuickStart? quick) => quick == null
    ? null
    : PlayQuickStart(
        remembered: quick.remembered,
        note: quick.note,
        continueWithRemembered: () {
          Navigator.of(dialog).pop();
          quick.continueWithRemembered();
        },
        playBest: () {
          Navigator.of(dialog).pop();
          quick.playBest();
        },
      );

/// The panel's frame: a full-height column on the right with [title] over [child], its own focus scope.
class TvPanelShell extends StatelessWidget {
  const TvPanelShell({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return DefaultTextStyle(
      style: TextStyle(color: TvMetrics.text, fontSize: layout.px(TvRailMetrics.body), decoration: TextDecoration.none),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: layout.px(900),
          height: double.infinity,
          color: TvMetrics.surface.withValues(alpha: 0.94),
          padding: EdgeInsets.fromLTRB(layout.px(56), layout.px(TvMetrics.safeVertical), layout.px(TvMetrics.safeHorizontal), 0),
          child: FocusScope(
            child: FocusTraversalGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: layout.px(TvSizes.rowTitle), fontWeight: FontWeight.w600, color: TvMetrics.text),
                  ),
                  SizedBox(height: layout.px(12)),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Movies & TV panel: the add-on and plugin streams under their title.
class TvSourcesPanel extends StatelessWidget {
  const TvSourcesPanel({super.key, required this.config, required this.onPick, this.onRememberAddon, this.supportsMkv = true, this.lookup, this.quickStart});

  final StremioListConfig config;
  final ValueChanged<List<MediaStream>> onPick;
  final void Function(String addon, String entryUrl)? onRememberAddon;
  final bool supportsMkv;
  final StreamLookup? lookup;
  final PlayQuickStart? quickStart;

  @override
  Widget build(BuildContext context) => TvPanelShell(
        title: '${context.l10n.mediaWhereToWatch}: ${config.title}',
        child: TvStreamList(config: config, onPick: onPick, onRememberAddon: onRememberAddon, supportsMkv: supportsMkv, lookup: lookup, quickStart: quickStart),
      );
}

class TvPickHeading extends StatelessWidget {
  const TvPickHeading(this.text, {super.key, this.accent = false});

  final String text;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(top: layout.px(20), left: layout.px(12)),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: layout.px(TvSizes.cardTitle),
          fontWeight: FontWeight.w600,
          color: accent ? TvAccent.of(context) : TvMetrics.text,
        ),
      ),
    );
  }
}

class TvPickCaption extends StatelessWidget {
  const TvPickCaption(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(left: layout.px(12)),
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: layout.px(TvSizes.small), color: TvMetrics.secondaryText)),
    );
  }
}

class TvPickMessage extends StatelessWidget {
  const TvPickMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Padding(
      padding: EdgeInsets.only(top: layout.px(40)),
      child: Text(text, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), color: TvMetrics.secondaryText)),
    );
  }
}

/// A row of the panel: a play mark, the quality and the detail line; white with black text while focused.
class TvPickRow extends StatefulWidget {
  const TvPickRow({
    super.key,
    required this.title,
    required this.onSelect,
    this.subtitle,
    this.focusNode,
    this.enabled = true,
    this.accent = false,
    this.icon = CupertinoIcons.play_fill,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onSelect;
  final FocusNode? focusNode;
  final bool enabled;
  final bool accent;
  final IconData icon;

  @override
  State<TvPickRow> createState() => _TvPickRowState();
}

class _TvPickRowState extends State<TvPickRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final color = _focused ? const Color(0xFF000000) : (widget.accent ? TvAccent.of(context) : TvMetrics.text);
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: [widget.title, ?widget.subtitle].join(', '),
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.enabled ? widget.onSelect() : null)},
        child: Focus(
          focusNode: widget.focusNode,
          canRequestFocus: widget.enabled,
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) {
              final box = context.findRenderObject();
              if (box is RenderBox && box.hasSize) box.showOnScreen(rect: (Offset.zero & box.size).inflate(24), duration: TvMotion.scroll);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.enabled ? widget.onSelect : null,
            child: Opacity(
              opacity: widget.enabled ? 1 : 0.4,
              child: AnimatedContainer(
                duration: TvMotion.focus,
                padding: EdgeInsets.symmetric(horizontal: layout.px(24), vertical: layout.px(16)),
                decoration: BoxDecoration(
                  color: _focused ? const Color(0xF2FFFFFF) : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(layout.px(16)),
                ),
                child: Row(
                  spacing: layout.px(20),
                  children: [
                    Icon(widget.icon, size: layout.px(30), color: color),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: layout.px(TvSizes.cardTitle), fontWeight: FontWeight.w600, color: color)),
                          if (widget.subtitle != null)
                            Text(
                              widget.subtitle!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: layout.px(TvSizes.small), color: color.withValues(alpha: 0.7)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

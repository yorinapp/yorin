/// The source picker for add-on streams (`docs/stream-picker.md`, port of `StremioStreamPicker.swift`): filter chips,
/// the Best match row, then each add-on as a group of its best three streams with "Show all N" (title = quality,
/// subtitle = the add-on's own line), a search field in groups of more than 30. Under the add-ons: "Trailers and
/// links", then the quiet hidden-torrents line.
///
/// It never waits for every provider ([StreamLookup]): each add-on or plugin is a row with a spinner until it answers,
/// its streams appear the moment it does, "Still searching: …" names the ones left, and one that takes too long shows
/// "Timed out" with Retry.
///
/// Torrent streams are listed only with torrent streaming on and its VPN rule met ([TorrentPickerState]): after every
/// web/debrid stream, with a P2P chip; picking one starts it (nothing about torrents is automatic). With a TorBox key,
/// the torrents TorBox has cached are TorBox streams instead ("TB ⚡"); picking one plays TorBox's link.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../domain/media/media.dart' hide PluginStreamOrder, StreamProvider;
import '../media_providers/core/download_sources.dart';
import '../media_providers/core/pick_facts.dart';
import '../media_providers/core/stremio_streams.dart';
import '../media_providers/core/torbox.dart';
import '../media_providers/core/torrent_models.dart';
import '../media_providers/providers.dart';
import '../media_providers/torrent/torrent_settings.dart';
import '../media_providers/torrent/torrent_streaming.dart';
import '../media_providers/ui/provider_widgets.dart';
import '../media_providers/ui/torrent_settings_screen.dart';
import '../sources/sheet_frame.dart';
import 'play_quick_start.dart';
import 'stream_filters.dart';
import 'stream_lookup.dart';
import '../../design/widgets/source_label.dart';
import '../media_show/detail/media_source_switcher.dart' show MediaSourceSwitcher;
import '../../design/widgets/yorin_alert.dart';
import '../../l10n/l10n.dart';

/// What the stream picker is for: Play (the default) or "Download from…".
enum StreamPickerPurpose { play, download }

/// The "TB ⚡" chip on TorBox rows (the desktop's debrid chip).
class TorBoxChip extends StatelessWidget {
  const TorBoxChip({super.key});

  @override
  Widget build(BuildContext context) => _MiniChip('${TorBoxStreams.debridCode} ⚡', const Color(0xFF34C759), label: context.l10n.mediaTorBoxCached);
}

/// The "P2P" chip on torrent rows (the desktop's `tags.source = p2p`).
class TorrentP2PChip extends StatelessWidget {
  const TorrentP2PChip({super.key});

  @override
  Widget build(BuildContext context) => _MiniChip('P2P', const Color(0xFFFF9500), label: context.l10n.mediaPeerToPeerTorrent);
}

class _MiniChip extends StatelessWidget {
  const _MiniChip(this.text, this.color, {required this.label});

  final String text;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: ShapeDecoration(color: color.withValues(alpha: 0.14), shape: const StadiumBorder()),
      child: Text(text, style: IosType.caption2.bold.copyWith(color: color)),
    ),
  );
}

class StremioStreamPicker extends ConsumerStatefulWidget {
  const StremioStreamPicker({
    super.key,
    required this.title,
    this.entryUrl,
    this.originId,
    required this.lookupKey,
    required this.jobs,
    required this.onPick,
    this.showsKind = false,
    this.episode,
    this.purpose = StreamPickerPurpose.play,
    this.quickStart,
    this.onRememberAddon,
    this.supportsMkv = true,
    this.previousTitle,
    this.leading,
  });

  final String title;
  final String? previousTitle;

  /// A sheet's Cancel, in place of the back button.
  final Widget? leading;

  /// The title's library url, to remember the add-on picked for it.
  final String? entryUrl;

  /// The provider (add-on manifest URL) the title was opened from: listed first, whatever order the others answer in.
  final String? originId;

  /// Names what is looked up (title and episode): providers' answers are remembered under it.
  final String lookupKey;

  /// The providers to ask (add-ons, then plugins), see `StreamJobs`.
  final Future<List<StreamProviderJob>> Function() jobs;

  /// Anime: each stream shows its Sub/Dub (read from the release text).
  final bool showsKind;

  /// Season and episode, to find the episode's file in a season pack torrent.
  final SeasonEpisode? episode;
  final StreamPickerPurpose purpose;
  final PlayQuickStart? quickStart;

  /// The picked stream first, then the others for failover.
  final ValueChanged<List<MediaStream>> onPick;

  /// Remembers the add-on picked for [entryUrl] (`StremioHubNotifier.remember`).
  final void Function(String addonName, String entryUrl)? onRememberAddon;

  /// Whether the player's engine plays MKV (media_kit does).
  final bool supportsMkv;

  @override
  ConsumerState<StremioStreamPicker> createState() => _StremioStreamPickerState();
}

class _StremioStreamPickerState extends ConsumerState<StremioStreamPicker> {
  StreamLookup? _lookup;
  var _availability = TorrentAvailability.off;
  var _torBoxCached = <String>{};
  var _askedTorrents = -1;
  String? _starting;
  int? _freeBytes;
  var _selection = PickerSelection();
  final _groupState = StreamGroupState();

  bool get _download => widget.purpose == StreamPickerPurpose.download;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    _lookup?.removeListener(_changed);
    super.dispose();
  }

  Future<void> _open() async {
    final streaming = ref.read(torrentStreamingProvider);
    if (!_download) {
      final availability = await streaming.availability();
      if (mounted) setState(() => _availability = availability);
    }
    final free = await ref.read(freeSpaceProbeProvider).freeBytes();
    if (mounted) setState(() => _freeBytes = free);
    final made = await StreamLookup.shared(key: widget.lookupKey, jobs: widget.jobs);
    if (!mounted) return;
    made.originId = widget.originId;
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
      final service = await ref.read(torBoxServiceProvider.future);
      final cached = await service.cached(torrents);
      if (mounted) setState(() => _torBoxCached = cached);
    }());
  }

  // MARK: Rows

  bool _isPlayable(StremioPick item) {
    if (_download) {
      return switch (item) {
        WebPick(:final item) => DownloadSources.isDownloadable(item.stream),
        TorBoxPick(:final torrent) => torrent.container != StreamContainer.mkv,
        TorrentPick() => false,
      };
    }
    final container = switch (item) {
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

  Widget _pickLabel(StremioPick item) {
    final palette = context.palette;
    final big = item is TorrentPick ? _tooBigLine(item.torrent) : null;
    final tooBig = big != null;
    String? line;
    switch (item) {
      case WebPick(:final item):
        line = item.detailLine;
      case TorBoxPick(:final torrent):
        line = '${TorBoxStreams.label(torrent.addonName)} · ${torrent.detailLine}';
      case TorrentPick(:final torrent):
        line = torrent.detailLine;
    }
    return Opacity(
      opacity: tooBig ? 0.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  item.quality ?? context.l10n.mediaQualityAuto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // `.foregroundStyle(.primary)` inside a List Button: the accent.
                  style: IosType.body.copyWith(color: palette.primary),
                ),
              ),
              const SizedBox(width: 6),
              switch (item) {
                WebPick(:final item) when widget.showsKind && (item.stream.kind == StreamKind.sub || item.stream.kind == StreamKind.dub) =>
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: const StadiumBorder()),
                    child: Text(SubDubChoice.title(item.stream.kind), style: IosType.caption2.bold.copyWith(color: palette.onSurface)),
                  ),
                WebPick() => const SizedBox.shrink(),
                TorBoxPick() => const TorBoxChip(),
                TorrentPick() => const TorrentP2PChip(),
              },
            ],
          ),
          if (line != null)
            Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
          if (big != null)
            Text(big, style: IosType.caption.semibold.copyWith(color: const Color(0xFFFF9500))),
        ],
      ),
    );
  }

  Widget _pickRow(StremioPick item, {required String addon, required List<MediaStream> all}) {
    final enabled = _isPlayable(item);
    return PressableRow(
      onTap: enabled ? () => _choose(item, addon: addon, all: all) : null,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Align(alignment: Alignment.centerLeft, child: _pickLabel(item)),
      ),
    );
  }

  /// The add-on's Section header (iOS `addonLabel` in `header:` with `.textCase(nil)`): in section-header style, lined up
  /// with [GroupedSection]'s own headers, just above its card; the previous card's section gap stays above it.
  Widget _addonHeader(StremioAddonGroup group) {
    final palette = context.palette;
    // The add-on's own icon and kind (iOS `WatchSourceInfo.match(provider:in: infos)`), the one shared source label.
    final source = WatchSourceInfo.match(provider: group.name, sources: MediaSourceSwitcher.infos(ref));
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [WatchSourceKind.spoken(name: group.name, kind: source?.kind), group.qualities].where((t) => t.isNotEmpty).join(', '),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.l * 2, 0, Spacing.l * 2, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: SourceLabel(
                            name: group.name,
                            kind: source?.kind,
                            iconUrl: source?.iconUrl,
                            textStyle: IosType.footnote.copyWith(color: palette.secondaryText),
                          ),
                        ),
                      ),
                      if (group.hasTorrents && !group.hasWeb) ...[const SizedBox(width: 6), const TorrentP2PChip()],
                    ],
                  ),
                  Text(group.qualities, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _streamSections(List<StremioAddonGroup> groups, List<MediaStream> all) {
    final palette = context.palette;
    final lookup = _lookup!;
    // Plugins' streams after the add-ons' ([PluginStreamOrder]): Best match is an add-on's while one has a stream.
    final picks = PluginStreamOrder.pluginsLastBy<({String addon, StremioPick pick})>(
      [
        for (final group in groups)
          for (final pick in group.picks) (addon: group.name, pick: pick),
      ],
      plugins: lookup.pluginNames,
      name: (p) => p.addon,
    );
    final facts = <StremioPick, StreamFacts>{};
    StreamFacts factsOf(StremioPick pick) => facts[pick] ??= PickFacts.of(pick, anime: widget.showsKind);
    final facets = StreamPicker.facets([for (final p in picks) factsOf(p.pick)]);
    final widgets = <Widget>[];
    if (!facets.isEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.m),
          child: StreamFilterBar(facets: facets, selection: _selection, onChanged: (s) => setState(() => _selection = s)),
        ),
      );
    }
    final best = StreamPicker.bestMatch<({String addon, StremioPick pick})>(
      picks.where((p) => !p.pick.isTorrent && _isPlayable(p.pick)).toList(),
      (p) => factsOf(p.pick),
      _selection,
    );
    if (best != null) {
      widgets.add(
        GroupedSection(
          children: [
            PressableRow(
              onTap: () => _choose(best.pick, addon: best.addon, all: all),
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.mediaBestMatchFrom(best.addon),
                      style: IosType.caption.bold.copyWith(color: palette.primary),
                    ),
                    const SizedBox(height: 4),
                    _pickLabel(best.pick),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    for (final group in groups) {
      final expanded = _groupState.isExpanded(group.name);
      final visible = StreamPicker.visible<StremioPick>(
        group.picks,
        facts: factsOf,
        selection: _selection,
        expanded: expanded,
        query: _groupState.query(group.name),
      );
      widgets.add(_addonHeader(group));
      widgets.add(
        GroupedSection(
          children: [
            if (visible.searchable && expanded)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                child: StreamGroupSearch(
                  query: _groupState.query(group.name),
                  onChanged: (q) => setState(() => _groupState.queries[group.name] = q),
                ),
              ),
            for (final item in visible.rows) _pickRow(item, addon: group.name, all: all),
            if (visible.filteredOut)
              Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Text(
                  context.l10n.mediaNoneMatchFilters(group.picks.length),
                  style: IosType.footnote.copyWith(color: palette.secondaryText),
                ),
              ),
            if (visible.canExpand)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StreamGroupToggle(
                    expanded: expanded,
                    count: visible.matching,
                    toggle: () => setState(() => _groupState.toggle(group.name)),
                  ),
                ),
              ),
          ],
        ),
      );
    }
    return widgets;
  }

  /// The providers still searching (a spinner each), the ones that failed or timed out (with Retry), and a quiet line
  /// for the ones that had nothing.
  List<Widget> _providerRows(StreamLookup lookup) {
    final palette = context.palette;
    final failedIds = lookup.failures.map((r) => r.id).toSet();
    final waiting = lookup.orderedRows.where((r) => r.state.isSearching || failedIds.contains(r.id)).toList();
    final widgets = <Widget>[];
    if (waiting.isNotEmpty) {
      widgets.add(
        GroupedSection(
          children: [
            for (final row in waiting)
              PressableRow(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                    ),
                    if (row.state.isSearching)
                      const CupertinoActivityIndicator()
                    else ...[
                      Text(
                        row.state.phase == LookupPhase.timedOut ? context.l10n.mediaTimedOut : context.l10n.mediaFailed,
                        style: IosType.caption.copyWith(color: palette.secondaryText),
                      ),
                      const SizedBox(width: 12),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => lookup.retry(row.id),
                        child: Text(context.l10n.commonRetry, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );
      final lines = [
        ?lookup.pendingLine,
        for (final row in lookup.failures)
          if (row.state.phase == LookupPhase.failed) '${row.name}: ${row.state.why}',
      ];
      if (lines.isNotEmpty) widgets.add(SectionFooter(lines.join('\n')));
    }
    final empty = lookup.rows.where((r) {
      final answer = r.state.answer;
      return answer != null && answer.isEmpty && answer.problems.isEmpty;
    }).toList();
    if (empty.isNotEmpty && lookup.isFinished) {
      widgets.add(SectionFooter(context.l10n.mediaNoStreamsFrom(empty.map((r) => r.name).join(', '))));
    }
    return widgets;
  }

  // MARK: Picking

  void _choose(StremioPick item, {required String addon, required List<MediaStream> all}) {
    switch (item) {
      case WebPick(:final item):
        _pickWeb(item, addon: addon, all: all);
      case TorBoxPick(:final torrent):
        _pickTorBox(torrent, all: all);
      case TorrentPick(:final torrent):
        _start(torrent);
    }
  }

  /// A torrent TorBox has cached: the player resolves TorBox's link when it opens (no explanation: nothing is peer to
  /// peer), with the web streams behind it for failover. The add-on isn't remembered, as for torrents.
  Future<void> _pickTorBox(StremioTorrent torrent, {required List<MediaStream> all}) async {
    HapticFeedback.lightImpact();
    final service = await ref.read(torBoxServiceProvider.future);
    final offer = service.offer(torrent, episode: widget.episode);
    widget.onPick(_download ? [offer] : [offer, ...all]);
  }

  void _pickWeb(StremioPlayable item, {required String addon, required List<MediaStream> all}) {
    HapticFeedback.lightImpact();
    if (_download) {
      // The download chooser remembers its own choice, not the add-on Play uses.
      widget.onPick([item.stream]);
      return;
    }
    final entry = widget.entryUrl;
    if (entry != null) widget.onRememberAddon?.call(addon, entry);
    widget.onPick([item.stream, ...all.where((s) => s != item.stream)]);
  }

  /// A torrent the viewer picked: the first time, the one-time explanation (P2P, your IP address) shows first and
  /// "Play" continues. Then it starts (the gate is checked again) and plays on its own, so failover never swaps it for
  /// another stream. The add-on isn't remembered: autoplay stays on web streams.
  Future<void> _start(StremioTorrent torrent) async {
    HapticFeedback.lightImpact();
    final streaming = ref.read(torrentStreamingProvider);
    // Picked although it doesn't fit: the reason now, nothing starts.
    final problem = await streaming.spaceProblem(torrent);
    if (!mounted) return;
    if (problem != null) {
      await _alert(context.l10n.mediaCouldNotStartTorrent, problem);
      return;
    }
    if (!ref.read(torrentSettingsProvider).acknowledged) {
      final accepted = await showTorrentExplanation(context);
      if (!accepted || !mounted) return;
      await ref.read(torrentSettingsProvider.notifier).setAcknowledged(true);
    }
    setState(() => _starting = torrent.key);
    try {
      final stream = await streaming.start(torrent, episode: widget.episode);
      if (mounted) widget.onPick([stream]);
    } catch (e) {
      final availability = await streaming.availability();
      // As iOS's `defer { startingTorrent = nil }`: the "Starting the torrent…" box goes as the alert comes.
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

  Future<void> _alert(String title, String message) => showCupertinoDialog<void>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(dialog).pop(), child: Text(context.l10n.commonOk))],
    ),
  );

  /// Why "Download from…" has nothing to offer: no stream, only torrents, or only formats that can't be saved.
  DownloadUnavailable? _downloadUnavailable(StremioStreamResult result, TorrentPickerState state) {
    final saveable = result.streams.any(DownloadSources.isDownloadable) ||
        state.torbox.any((t) => t.container != StreamContainer.mkv);
    if (saveable) return null;
    return DownloadSources.unavailable(result.streams, torrents: result.hiddenTorrents);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final lookup = _lookup;
    final children = <Widget>[];
    if (widget.quickStart != null && !_download) children.add(PlayQuickStartSection(quickStart: widget.quickStart!));
    if (lookup != null) {
      final result = lookup.result;
      final torrentState = TorrentPickerState(
        result,
        availability: _availability,
        torBoxCached: _torBoxCached,
        engineAvailable: ref.read(torrentStreamingProvider).isAvailable,
      );
      final originName = lookup.rows.where((r) => r.id == widget.originId).firstOrNull?.name;
      final groups = StreamLookup.pinned(
        StremioStreamGroups.groups(
          playable: result.playable,
          torrents: torrentState.torrents,
          torbox: torrentState.torbox,
        ),
        originName,
        (g) => g.name,
      );
      if (groups.isNotEmpty) children.addAll(_streamSections(groups, result.streams));
      final links = [...result.trailers, ...result.externalLinks];
      if (!_download && links.isNotEmpty) {
        children.add(
          GroupedSection(
            header: context.l10n.mediaTrailersAndLinks,
            children: [
              for (final link in links)
                PressableRow(
                  onTap: () {
                    final uri = Uri.tryParse(link.url);
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                  child: Row(
                    children: [
                      Icon(
                        link.url.contains('youtube.com') ? CupertinoIcons.play_rectangle : CupertinoIcons.arrow_up_right_square,
                        size: 20,
                        color: palette.primary,
                      ),
                      const SizedBox(width: Spacing.m),
                      Expanded(child: Text(link.title, style: IosType.body.copyWith(color: palette.onSurface))),
                    ],
                  ),
                ),
            ],
          ),
        );
      }
      children.addAll(_providerRows(lookup));
      if (_download) {
        final why = lookup.isFinished ? _downloadUnavailable(result, torrentState) : null;
        if (why != null) {
          children.add(EmptyNote(
              icon: CupertinoIcons.arrow_down_circle,
              symbol: 'arrow.down.circle.dotted',
              title: why.title,
              message: why.message,
            ),
          );
        }
      } else if (lookup.isFinished && groups.isEmpty && result.trailers.isEmpty && result.externalLinks.isEmpty) {
        children.add(
          EmptyNote(
            icon: CupertinoIcons.play,
            symbol: 'play.slash',
            title: context.l10n.mediaNoStreams,
            message: lookup.rows.isEmpty
                ? context.l10n.mediaNoStreamsAddHint
                : context.l10n.mediaNoStreamsFromAddons,
          ),
        );
      }
      if (torrentState.hiddenLine case final hidden?) children.add(SectionFooter(hidden));
      if (result.problems.isNotEmpty) children.add(SectionFooter(result.problems.join('\n')));
    }
    return Stack(
      children: [
        AbsorbPointer(
          absorbing: _starting != null,
          child: SettingsPage(title: widget.title, previousTitle: widget.previousTitle, leading: widget.leading, children: children),
        ),
        if (lookup == null) const Center(child: CupertinoActivityIndicator(radius: 14)),
        if (_starting != null)
          Center(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(14)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CupertinoActivityIndicator(),
                  const SizedBox(height: 10),
                  Text(context.l10n.mediaStartingTorrent, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A centred "nothing here" note inside a list.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.icon, this.symbol, required this.title, required this.message});

  /// Drawn where the host can't draw [symbol].
  final IconData icon;

  /// The SF Symbol iOS shows (`ContentUnavailableView`'s systemImage), when CupertinoIcons has no such glyph.
  final String? symbol;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.xxl, vertical: Spacing.xl),
      child: Column(
        children: [
          if (symbol case final name?)
            SfSymbol(name, size: 44, color: palette.secondaryText, fallback: icon)
          else
            Icon(icon, size: 44, color: palette.secondaryText),
          const SizedBox(height: Spacing.m),
          Text(title, textAlign: TextAlign.center, style: IosType.title3.copyWith(color: palette.onSurface, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

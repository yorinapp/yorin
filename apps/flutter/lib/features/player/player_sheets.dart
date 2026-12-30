import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/widgets/glass.dart';
import '../../design/widgets/yorin_menu.dart';

import '../../design/widgets/ios_type.dart';
import '../../domain/media/media.dart';
import '../../player/player_logic.dart';
import '../../player/player_model.dart';
import '../../player/player_settings.dart';
import '../media_providers/core/pick_facts.dart';
import '../media_providers/core/torbox.dart' show TorBoxStreams;
import '../media_providers/core/torrent_models.dart' show TorBoxPick, TorrentPick;
import '../media_sources/stream_filters.dart';
import 'player_episodes.dart';
import 'player_glass.dart';
import 'player_overlays.dart';
import 'player_track_panels.dart';
import 'player_widgets.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../l10n/l10n.dart';

/// A panel's content, the same in the landscape side panel and the portrait sheet (iOS `PlayerSheetContent`): an
/// inline navigation bar with the title and a glass Done button, pinned over the scrolling panel. In the portrait
/// sheet [controller] is the sheet's, so dragging the bar or scrolling past the top resizes the sheet.
class PlayerSheetContent extends StatelessWidget {
  const PlayerSheetContent({super.key, required this.sheet, required this.model, this.controller, this.grabber = false});

  final PlayerSheet sheet;
  final PlayerModel model;
  final ScrollController? controller;

  /// The sheet's drag indicator above the bar.
  final bool grabber;

  @override
  Widget build(BuildContext context) {
    final bar = (grabber ? 13.0 : 6.0) + 44 + 8;
    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverPersistentHeader(pinned: true, delegate: _SheetBarDelegate(sheet: sheet, model: model, grabber: grabber, height: bar)),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24).plusBottomInset(context),
          sliver: SliverToBoxAdapter(child: ListenableBuilder(listenable: model, builder: (context, _) => _content())),
        ),
      ],
    );
  }

  Widget _content() => switch (sheet) {
        PlayerSheet.speed => PlayerSpeedPanel(model: model),
        PlayerSheet.quality => PlayerQualityPanel(model: model),
        PlayerSheet.sources => PlayerSourcesPanel(model: model),
        PlayerSheet.audioSubtitles => PlayerTracksPanel(model: model),
        PlayerSheet.episodes => PlayerEpisodesPanel(model: model),
        PlayerSheet.settings => PlayerSettingsPanel(model: model),
        PlayerSheet.subtitleStyle => PlayerSubtitleStylePanel(model: model),
        PlayerSheet.onlineSubtitles => PlayerOnlineSubtitlesPanel(model: model),
        PlayerSheet.sleepTimer => PlayerSleepTimerPanel(model: model),
      };
}

/// The sheet's grabber and inline bar: the title in the middle (17 pt semibold) and Done on a glass capsule.
class _SheetBarDelegate extends SliverPersistentHeaderDelegate {
  _SheetBarDelegate({required this.sheet, required this.model, required this.grabber, required this.height});

  final PlayerSheet sheet;
  final PlayerModel model;
  final bool grabber;
  final double height;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox(
        height: height,
        child: Column(children: [
          if (grabber)
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 3),
              child: Container(
                width: 36,
                height: 5,
                decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2.5)),
              ),
            )
          else
            const SizedBox(height: 6),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: Stack(alignment: Alignment.center, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 96),
                child: Text(sheet.title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: playerText(IosType.headline)),
              ),
              Positioned(
                right: 16,
                child: PlayerTap(
                  onTap: model.closeSheet,
                  label: context.l10n.commonDone,
                  child: LiquidGlass(
                    fill: const Color(0x52767680),
                    shadow: false,
                    child: SizedBox(
                      height: 44,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Center(child: Text(context.l10n.commonDone, style: playerText(IosType.body, weight: FontWeight.w600))),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      );

  @override
  bool shouldRebuild(_SheetBarDelegate old) => old.sheet != sheet || old.model != model || old.grabber != grabber || old.height != height;
}

/// The landscape panel: dark glass on the right, over the video, 360 points wide and full height.
class PlayerSidePanel extends StatelessWidget {
  const PlayerSidePanel({super.key, required this.sheet, required this.model});

  final PlayerSheet sheet;
  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final animation = PlayerSheetAnimation.of(context);
    final slide = Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut));
    return Stack(fit: StackFit.expand, children: [
      FadeTransition(
        opacity: animation,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: model.closeSheet,
          child: const ColoredBox(color: Color(0x40000000)),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: SlideTransition(
          position: slide,
          child: SizedBox(
            width: 360,
            child: PlayerGlass(
              key: const Key('player.sidepanel'),
              tint: 0.55,
              radius: 0,
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: SafeArea(left: false, bottom: false, child: PlayerSheetContent(sheet: sheet, model: model)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// The open/close progress of the panel shown now, from the player's switcher; complete when there is none.
class PlayerSheetAnimation extends InheritedWidget {
  const PlayerSheetAnimation({super.key, required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlayerSheetAnimation>()?.animation ?? kAlwaysCompleteAnimation;

  @override
  bool updateShouldNotify(PlayerSheetAnimation old) => old.animation != animation;
}

/// The portrait sheet (iOS `.sheet` with `.presentationDetents([.medium, .large])`, a visible drag indicator and an
/// ultra-thin dark material): it opens at half the screen, floating inside the screen's edges, grows to full height
/// when dragged or scrolled up, and closes when dragged down or when the dimmed page above it is tapped.
class PlayerBottomSheet extends StatefulWidget {
  const PlayerBottomSheet({super.key, required this.sheet, required this.model});

  final PlayerSheet sheet;
  final PlayerModel model;

  /// UIKit's medium detent: half the window.
  static const medium = 0.5;

  /// The floating sheet's gap to the screen's sides and bottom at the medium detent.
  static const floatingInset = 8.0;

  @override
  State<PlayerBottomSheet> createState() => _PlayerBottomSheetState();
}

class _PlayerBottomSheetState extends State<PlayerBottomSheet> {
  final DraggableScrollableController _drag = DraggableScrollableController();
  bool _closing = false;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  bool _extentChanged(DraggableScrollableNotification n) {
    if (!_closing && n.extent <= 0.02) {
      _closing = true;
      widget.model.closeSheet();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final animation = PlayerSheetAnimation.of(context);
    final slide = Tween(begin: const Offset(0, 1), end: Offset.zero)
        .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic));
    return LayoutBuilder(builder: (context, box) {
      final height = box.maxHeight;
      final top = MediaQuery.paddingOf(context).top;
      final large = ((height - top - 10) / height).clamp(PlayerBottomSheet.medium, 1.0);
      return Stack(fit: StackFit.expand, children: [
        FadeTransition(
          opacity: animation,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.model.closeSheet,
            child: const ColoredBox(color: Color(0x4D000000)),
          ),
        ),
        SlideTransition(
          position: slide,
          child: NotificationListener<DraggableScrollableNotification>(
            onNotification: _extentChanged,
            child: DraggableScrollableSheet(
              controller: _drag,
              initialChildSize: PlayerBottomSheet.medium,
              minChildSize: 0,
              maxChildSize: large,
              snap: true,
              snapSizes: const [PlayerBottomSheet.medium],
              builder: (context, controller) => ListenableBuilder(
                listenable: _drag,
                builder: (context, child) {
                  final extent = _drag.isAttached ? _drag.size : PlayerBottomSheet.medium;
                  // Floating at the medium detent, edge to edge at the large one.
                  final t = ((extent - PlayerBottomSheet.medium) / (large - PlayerBottomSheet.medium)).clamp(0.0, 1.0);
                  final inset = PlayerBottomSheet.floatingInset * (1 - t);
                  final bottomRadius = 40.0 * (1 - t);
                  return Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, inset, inset),
                    child: _SheetMaterial(
                      radius: BorderRadius.vertical(top: const Radius.circular(40), bottom: Radius.circular(bottomRadius)),
                      child: child!,
                    ),
                  );
                },
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: PlayerSheetContent(key: const Key('player.sheet'), sheet: widget.sheet, model: widget.model, controller: controller, grabber: true),
                ),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}

/// iOS `.ultraThinMaterial` in the dark appearance: a strong blur with a thin grey wash and a hairline rim.
class _SheetMaterial extends StatelessWidget {
  const _SheetMaterial({required this.radius, required this.child});

  final BorderRadius radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedSuperellipseBorder(borderRadius: radius, side: const BorderSide(color: Color(0x1FFFFFFF), width: 0.5));
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: GlassBackdrop(
        solid: const Color(0xFF1C1C1E),
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: DecoratedBox(
          decoration: ShapeDecoration(shape: shape, color: const Color(0x8C1C1C1E)),
          child: child,
        ),
      ),
    );
  }
}

// MARK: Speed

class PlayerSpeedPanel extends StatelessWidget {
  const PlayerSpeedPanel({super.key, required this.model});

  final PlayerModel model;

  static const presets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  /// SwiftUI's adaptive grid column count: as many [minimum]-wide columns, [spacing] apart, as fit in [width].
  static int adaptiveColumns(double width, {required double minimum, required double spacing}) {
    if (!width.isFinite || width <= minimum) return 1;
    return ((width + spacing) / (minimum + spacing)).floor().clamp(1, 1 << 16);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(spacing: 16, children: [
        Text(PlayerGestureMath.rate(model.rate), style: playerText(IosType.largeTitle, tabular: true)),
        // `LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8)`: as many columns of at
        // least 64 pt as fit, stretched to fill the row evenly.
        LayoutBuilder(builder: (context, box) {
          final columns = adaptiveColumns(box.maxWidth, minimum: 64, spacing: 8);
          return Column(spacing: 8, children: [
            for (var start = 0; start < presets.length; start += columns)
              Row(spacing: 8, children: [
                for (var i = start; i < start + columns; i++)
                  Expanded(
                    child: i < presets.length
                        ? PlayerChip(
                            title: PlayerGestureMath.rate(presets[i]),
                            selected: (model.rate - presets[i]).abs() < 0.001,
                            onTap: () => model.setRate(presets[i]),
                          )
                        : const SizedBox.shrink(),
                  ),
              ]),
          ]);
        }),
        Row(spacing: 8, children: [
          Icon(CupertinoIcons.tortoise_fill, size: 18, color: playerWhite.withValues(alpha: 0.7)),
          Expanded(
            child: PlayerSlider(
              value: model.rate,
              min: 0.25,
              max: 3,
              onChanged: (v) => model.setRate((v * 20).round() / 20),
            ),
          ),
          Icon(CupertinoIcons.hare_fill, size: 18, color: playerWhite.withValues(alpha: 0.7)),
        ]),
        Text(context.l10n.mediaLongPressSpeed, style: playerText(IosType.caption, opacity: 0.6)),
      ]),
    );
  }
}

// MARK: Quality

class PlayerQualityPanel extends StatelessWidget {
  const PlayerQualityPanel({super.key, required this.model});

  final PlayerModel model;

  static String bitrate(int bandwidth) =>
      bandwidth >= 1000000 ? '${(bandwidth / 1000000).toStringAsFixed(1)} Mbps' : '${bandwidth ~/ 1000} kbps';

  @override
  Widget build(BuildContext context) {
    final byStream = model.qualityStreams;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(spacing: 8, children: [
        if (model.qualities.isNotEmpty)
          for (final q in model.qualities)
            PlayerChoiceRow(
              title: q.isAuto ? context.l10n.mediaQualityAuto : q.label,
              detail: q.isAuto ? context.l10n.mediaAdaptsToConnection : bitrate(q.bandwidth),
              selected: model.quality == q,
              onTap: () => model.selectQuality(q),
            )
        else if (byStream.length > 1)
          for (final s in byStream)
            PlayerChoiceRow(
              title: s.quality ?? context.l10n.mediaQualityDefault,
              detail: s.label,
              selected: s == model.activeStream,
              onTap: () => model.select(s),
            )
        else
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(context.l10n.mediaSingleQuality, style: playerText(IosType.subheadline, opacity: 0.7)),
          ),
      ]),
    );
  }
}

// MARK: Sources

/// Sub / Dub / Raw, switching at the current position.
class PlayerKindPicker extends StatelessWidget {
  const PlayerKindPicker({super.key, required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final kinds = model.availableKinds;
    if (kinds.length < 2) return const SizedBox.shrink();
    final current = kinds.contains(model.currentKind) ? model.currentKind : kinds.first;
    return KeyedSubtree(
      key: const Key('player.kind'),
      child: SizedBox(
        width: double.infinity,
        child: CupertinoSlidingSegmentedControl<StreamKind>(
          groupValue: current,
          thumbColor: playerWhite.withValues(alpha: 0.28),
          backgroundColor: playerWhite.withValues(alpha: 0.1),
          children: {
            for (final k in kinds)
              k: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(SubDubChoice.title(k), style: playerText(IosType.footnote, weight: FontWeight.w600)),
              ),
          },
          onValueChanged: (kind) {
            if (kind != null) model.switchKind(kind);
          },
        ),
      ),
    );
  }
}

/// The player's Sources: filter chips, the Best match, then each provider collapsed to its best three streams with
/// "Show all N" (a search field past 30).
class PlayerSourcesPanel extends StatefulWidget {
  const PlayerSourcesPanel({super.key, required this.model});

  final PlayerModel model;

  @override
  State<PlayerSourcesPanel> createState() => _PlayerSourcesPanelState();
}

class _PlayerSourcesPanelState extends State<PlayerSourcesPanel> {
  PickerSelection _selection = PickerSelection();
  final Set<String> _expanded = {};
  final Map<String, String> _queries = {};

  PlayerModel get model => widget.model;

  bool _isPlaying(RankedStream r) => r.stream == model.activeStream || r.stream.url == model.activeOfferUrl;

  /// A torrent's facts come from the torrent (P2P, or Debrid for one TorBox has cached), as in the source picker.
  StreamFacts _facts(MediaStream s) {
    final torrent = model.offers?.torrentFor(s.url);
    if (torrent != null) {
      return PickFacts.of(model.isP2P(s) ? TorrentPick(torrent) : TorBoxPick(torrent), anime: true);
    }
    return StreamPicker.facts(s, anime: true);
  }

  String _detail(RankedStream ranked) {
    final stream = ranked.stream;
    final failed = model.triedStreams.contains(stream.url) &&
        stream != model.activeStream &&
        stream.url != model.activeOfferUrl;
    final torrent = model.offers?.torrentFor(stream.url);
    if (torrent != null) {
      // A torrent: its release, size and seeders, as in the source picker; a TorBox one "TB ⚡" first.
      final line = model.isP2P(stream) ? context.l10n.mediaP2PDetail(torrent.detailLine) : TorBoxStreams.detailLine(torrent);
      return failed ? context.l10n.mediaDetailFailed(line) : line;
    }
    final parts = <String?>[
      stream.kind == StreamKind.unknown ? null : SubDubChoice.title(stream.kind),
      stream.quality,
      stream.container.rawValue.toUpperCase(),
    ];
    if (model.triedStreams.contains(stream.url) && stream != model.activeStream) parts.add(context.l10n.mediaFailedLower);
    // iOS plays HLS and MP4 on AVPlayer and only the rest on mpv, so only those say "mpv".
    if (stream == model.activeStream && stream.container != StreamContainer.hls && stream.container != StreamContainer.mp4) {
      parts.add('mpv');
    }
    final lang = stream.audioLang;
    if (lang != null) parts.insert(1, MediaLanguage.displayName(lang));
    return parts.whereType<String>().join(' · ');
  }

  Widget _row(RankedStream ranked) {
    final stream = ranked.stream;
    final title = stream.label ?? Uri.tryParse(stream.url)?.host ?? context.l10n.mediaStreamFallback;
    if (ranked.supported) {
      return PlayerChoiceRow(title: title, detail: _detail(ranked), selected: _isPlaying(ranked), onTap: () => model.select(stream));
    }
    final hand = ExternalPlayer.canHandOver(stream);
    return Opacity(
      opacity: hand ? 0.8 : 0.45,
      child: PlayerChoiceRow(
        title: title,
        detail: hand ? context.l10n.mediaDetailOpenElsewhere(_detail(ranked)) : context.l10n.mediaDetailNeedsHeaders(_detail(ranked)),
        selected: false,
        onTap: () => showPlayerExternalMenu(context, model, stream),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final streams = model.streams;
    final facts = {for (final r in streams) r.stream.url: _facts(r.stream)};
    StreamFacts factsOf(RankedStream r) => facts[r.stream.url] ?? _facts(r.stream);
    final facets = StreamPicker.facets(facts.values.toList());
    final groups = StreamPicker.groups<RankedStream>(streams, (r) => StreamPicker.provider(r.stream.label));
    final best = streams.length > StreamPicker.previewCount
        ? StreamPicker.bestMatch<RankedStream>([for (final r in streams) if (r.supported) r], factsOf, _selection)
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        if (model.availableKinds.length > 1) PlayerKindPicker(model: model),
        // The shared chips (iOS `StreamFilterBar(onDark: true)`): qualities, versions, kinds, languages, then Clear.
        if (!facets.isEmpty)
          StreamFilterBar(facets: facets, selection: _selection, onDark: true, onChanged: (s) => setState(() => _selection = s)),
        if (best != null) ...[
          PlayerSectionHeader(context.l10n.mediaBestMatchProvider(StreamPicker.provider(best.stream.label))),
          _row(best),
        ],
        for (final group in groups) ..._group(group, factsOf, groups.length),
        if (model.searchingMore)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(spacing: 8, children: [
              const CupertinoActivityIndicator(radius: 8, color: playerWhite),
              Text(context.l10n.mediaStillSearchingOther, style: playerText(IosType.footnote, opacity: 0.7)),
            ]),
          )
        else if (streams.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 20), child: Text(context.l10n.mediaNoStreamsYet, style: playerText(IosType.body, opacity: 0.7))),
        if (model.session.sourceSwitch case final sourceSwitch?) ...[
          PlayerSectionHeader(context.l10n.mediaSwitchSourceForShow),
          for (final choice in sourceSwitch.choices)
            PlayerChoiceRow(
              title: choice.name,
              detail: model.switchingSource == choice.key ? context.l10n.mediaSwitching : null,
              selected: choice.key == sourceSwitch.current,
              kind: choice.kind,
              iconUrl: choice.iconUrl,
              onTap: () => _switchSource(choice.key),
            ),
        ],
      ]),
    );
  }

  Future<void> _switchSource(String key) async {
    final sourceSwitch = model.session.sourceSwitch;
    if (sourceSwitch == null || model.switchingSource != null || key == sourceSwitch.current) return;
    model.switchingSource = key;
    model.changed();
    final episode = model.episode;
    final position = model.positionMs;
    try {
      final next = await sourceSwitch.switchTo(key, episode);
      model.session = next;
      model.episodes = List.of(next.episodes);
      // The same season and number (S2·E3 stays S2·E3), else the same number.
      final same = next.episodes.where((e) => e.number == episode.number && e.panelSeason == episode.panelSeason).firstOrNull ??
          next.episodes.where((e) => e.number == episode.number).firstOrNull ??
          next.startEpisode ??
          episode;
      model.switchingSource = null;
      await model.play(same, startMs: position);
    } on Object catch (error) {
      model.switchingSource = null;
      model.flash('$error');
    }
  }

  List<Widget> _group(({String name, List<RankedStream> items}) group, StreamFacts Function(RankedStream) factsOf, int count) {
    final expanded = _expanded.contains(group.name);
    final visible = StreamPicker.visible<RankedStream>(
      group.items,
      facts: factsOf,
      selection: _selection,
      expanded: expanded,
      query: _queries[group.name] ?? '',
    );
    var rows = visible.rows;
    // A collapsed group keeps the playing stream in view.
    if (!expanded) {
      final playing = group.items.where(_isPlaying).firstOrNull;
      if (playing != null && !rows.contains(playing)) rows = [...rows, playing];
    }
    return [
      PlayerSectionHeader(
        count > 1 ? group.name : context.l10n.mediaStreams,
        source: WatchSourceInfo.match(provider: group.name, sources: model.session.knownSources),
      ),
      if (visible.searchable && expanded)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
          child: StreamGroupSearch(
            key: ValueKey('player.sources.search.${group.name}'),
            query: _queries[group.name] ?? '',
            onDark: true,
            onChanged: (v) => setState(() => _queries[group.name] = v),
          ),
        ),
      for (final r in rows) _row(r),
      if (visible.filteredOut)
        Text(context.l10n.mediaNoneMatchFilters(group.items.length), style: playerText(IosType.footnote, opacity: 0.6)),
      if (visible.canExpand)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Center(
            child: StreamGroupToggle(
              expanded: expanded,
              count: visible.matching,
              onDark: true,
              toggle: () => setState(() => expanded ? _expanded.remove(group.name) : _expanded.add(group.name)),
            ),
          ),
        ),
    ];
  }
}

// MARK: Sleep timer

/// Minutes, the end of this episode, or the end of the next few.
class PlayerSleepTimerPanel extends StatelessWidget {
  const PlayerSleepTimerPanel({super.key, required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final timer = model.sleepTimer;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        if (timer != null) ...[
          Center(
            child: StreamBuilder<DateTime>(
              stream: Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now()),
              initialData: DateTime.now(),
              builder: (context, snapshot) => Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                const Icon(CupertinoIcons.moon_zzz_fill, size: 22, color: playerWhite),
                Text(timer.label(snapshot.data ?? DateTime.now()), style: playerText(IosType.title2, weight: FontWeight.w700, tabular: true)),
              ]),
            ),
          ),
          PlayerChoiceRow(title: context.l10n.mediaTurnOff, selected: false, onTap: () => model.setSleepTimer(null)),
        ],
        PlayerSectionHeader(context.l10n.mediaAfter),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final minutes in SleepTimer.minuteChoices)
            SizedBox(
              width: 78,
              child: PlayerChip(
                title: context.l10n.mediaMinutesShort(minutes),
                selected: timer?.matches(SleepMode.minutes, minutes) ?? false,
                onTap: () => model.setSleepTimer(SleepTimer.minutes(minutes)),
              ),
            ),
        ]),
        PlayerSectionHeader(context.l10n.mediaAtTheEndOf),
        PlayerChoiceRow(
          title: context.l10n.mediaThisEpisode,
          selected: timer?.matches(SleepMode.endOfEpisode) ?? false,
          onTap: () => model.setSleepTimer(SleepTimer.endOfEpisode()),
        ),
        for (final count in SleepTimer.episodeChoices)
          PlayerChoiceRow(
            title: context.l10n.mediaEpisodesCount(count),
            detail: context.l10n.mediaThisAndNext(count - 1),
            selected: timer?.matches(SleepMode.episodes, count) ?? false,
            onTap: () => model.setSleepTimer(SleepTimer.episodes(count)),
          ),
      ]),
    );
  }
}

// MARK: Settings

/// The in-player settings: the same switches as Settings > Watching that matter mid-episode.
class PlayerSettingsPanel extends StatelessWidget {
  const PlayerSettingsPanel({super.key, required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final settings = model.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
          PlayerChoiceRow(
            title: context.l10n.mediaSleepTimer,
            detail: model.sleepTimer?.label(DateTime.now()) ?? context.l10n.commonOff,
            selected: false,
            onTap: () => model.openSheet(PlayerSheet.sleepTimer),
          ),
          PlayerSectionHeader(context.l10n.mediaGestures),
          PlayerSegmented<int>(
            values: PlayerSettings.doubleTapSteps,
            selected: settings.doubleTapStep,
            label: (v) => context.l10n.mediaSecondsShort(v),
            onChanged: (v) => settings.doubleTapStep = v,
          ),
          PlayerSwitchRow(title: context.l10n.mediaVolumeBoost, value: settings.volumeBoost, onChanged: (v) => settings.volumeBoost = v),
          PlayerSectionHeader(context.l10n.mediaPlayback),
          PlayerSwitchRow(title: context.l10n.mediaAutoplayNext, value: settings.autoplay, onChanged: (v) => settings.autoplay = v),
          PlayerSwitchRow(title: context.l10n.mediaSkipFillerAutoplay, value: settings.skipFillerOnAutoplay, onChanged: (v) => settings.skipFillerOnAutoplay = v),
          // iOS: `Picker("When an episode opens")` in the `.menu` style, the current choice with up/down chevrons.
          Align(
            alignment: Alignment.centerLeft,
            child: Builder(
              builder: (context) => PlayerTap(
                label: context.l10n.mediaWhenEpisodeOpens,
                onTap: () async {
                  final picked = await showYorinPicker<ResumeBehavior>(
                    context,
                    options: ResumeBehavior.values,
                    titleOf: (v) => v.title,
                    current: settings.resume,
                  );
                  if (picked != null) settings.resume = picked;
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
                    Text(settings.resume.title, style: playerText(IosType.body)),
                    const Icon(CupertinoIcons.chevron_up_chevron_down, size: 13, color: playerWhite),
                  ]),
                ),
              ),
            ),
          ),
          PlayerSectionHeader(context.l10n.mediaSkip),
          _skipRow(context.l10n.mediaIntro, settings.skipIntro, (m) => settings.skipIntro = m),
          _skipRow(context.l10n.mediaOutro, settings.skipOutro, (m) => settings.skipOutro = m),
          _skipRow(context.l10n.mediaRecap, settings.skipRecap, (m) => settings.skipRecap = m),
          PlayerSectionHeader(context.l10n.mediaWatchedAt),
          PlayerSegmented<double>(
            values: PlayerSettings.watchedThresholds,
            selected: PlayerSettings.watchedThresholds.contains(settings.watchedThreshold) ? settings.watchedThreshold : 0.9,
            label: (v) => '${(v * 100).round()}%',
            onChanged: (v) => settings.watchedThreshold = v,
          ),
          if (model.session.incognito)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(spacing: 6, children: [
                Icon(CupertinoIcons.eyeglasses, size: 14, color: playerWhite.withValues(alpha: 0.7)),
                Text(context.l10n.mediaIncognitoNotSaved, style: playerText(IosType.footnote, opacity: 0.7)),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(context.l10n.mediaMoreInSettings, style: playerText(IosType.caption, opacity: 0.55)),
          ),
        ]),
      ),
    );
  }

  Widget _skipRow(String title, SkipMode value, ValueChanged<SkipMode> onChanged) => Row(children: [
        Expanded(child: Text(title, style: playerText(IosType.body))),
        SizedBox(
          width: 210,
          child: PlayerSegmented<SkipMode>(values: SkipMode.values, selected: value, label: (m) => m.title, onChanged: onChanged),
        ),
      ]);
}

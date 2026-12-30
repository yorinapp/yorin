import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/widgets/bottom_inset.dart';
import '../../domain/media/media.dart';
import '../../player/player_logic.dart';

import '../../design/widgets/ios_type.dart';
import '../../design/widgets/source_image.dart';
import '../../player/player_model.dart';
import 'player_episodes.dart';
import 'player_sheets.dart';
import 'player_widgets.dart';
import '../../l10n/l10n.dart';

/// The portrait page under the video (iOS `PlayerWatchPage`): the title, what is playing and from where, the
/// synopsis, the action tiles, the sub/dub picker and the episodes list, opening on the playing episode. It is
/// transparent: the player draws [PlayerAmbientBackdrop] behind the video and this page.
class PlayerWatchPage extends StatefulWidget {
  const PlayerWatchPage({super.key, required this.model});

  final PlayerModel model;

  @override
  State<PlayerWatchPage> createState() => _PlayerWatchPageState();
}

class _PlayerWatchPageState extends State<PlayerWatchPage> {
  bool _moreSynopsis = false;
  int? _pickedSeason;
  int? _lastPlaying;
  final ScrollController _scroll = ScrollController();
  final GlobalKey _playingRow = GlobalKey(debugLabel: 'player.watchpage.playing');
  final GlobalKey _selector = GlobalKey(debugLabel: 'player.watchpage.seasons');

  PlayerModel get model => widget.model;

  @override
  void initState() {
    super.initState();
    _lastPlaying = model.episode.id;
    // iOS `proxy.scrollTo(model.episode.id, anchor: .center)` on appear.
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying(animate: false));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The playing episode's row in the middle of the page; rows not laid out yet are reached by an estimate first.
  void _revealPlaying({required bool animate, int attempt = 0}) {
    if (!mounted || !_scroll.hasClients) return;
    final row = _playingRow.currentContext;
    if (row != null) {
      Scrollable.ensureVisible(
        row,
        alignment: 0.5,
        duration: animate ? const Duration(milliseconds: 350) : Duration.zero,
        curve: Curves.easeInOut,
      );
      return;
    }
    if (attempt > 2) return;
    final list = PlayerSeasonList(all: model.episodes, playing: model.episode, picked: _pickedSeason);
    final index = list.episodes.indexWhere((e) => e.id == model.episode.id);
    if (index < 0) return;
    final estimate = (_scroll.position.maxScrollExtent).clamp(0.0, 400.0 + index * (_rowHeight + 8));
    _scroll.jumpTo(estimate);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying(animate: animate, attempt: attempt + 1));
  }

  /// After a season is picked: the playing episode in view when it is in that season, else the selector at the top.
  void _revealPicked() {
    final list = PlayerSeasonList(all: model.episodes, playing: model.episode, picked: _pickedSeason);
    if (list.episodes.any((e) => e.id == model.episode.id)) {
      _revealPlaying(animate: true);
    } else if (_selector.currentContext case final selector?) {
      Scrollable.ensureVisible(selector, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    }
  }

  static const _stillWidth = 140.0;
  static const _rowHeight = _stillWidth * 9 / 16 + 12;

  /// "Local MP4 · 720p · Sub": the stream's label, quality and kind.
  String? get _streamLine {
    final stream = model.activeStream;
    if (stream == null) return null;
    final parts = <String?>[stream.label, stream.quality, stream.kind == StreamKind.unknown ? null : SubDubChoice.title(stream.kind)];
    return parts.whereType<String>().where((s) => s.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final session = model.session;
    if (_lastPlaying != model.episode.id) {
      _pickedSeason = null;
      _lastPlaying = model.episode.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealPlaying(animate: true));
    }
    final list = PlayerSeasonList(all: model.episodes, playing: model.episode, picked: _pickedSeason);
    final watched = model.episodes.where((e) => e.seen).length;
    final synopsis = session.synopsis;
    final streamLine = _streamLine;
    final children = <Widget>[
      // Header.
      Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 5, children: [
        Text(session.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: playerText(IosType.title2, weight: FontWeight.w700)),
        if (session.showsEpisodes)
          Text(model.episode.subtitle, style: playerText(IosType.subheadline, opacity: 0.75, weight: FontWeight.w500)),
        if (streamLine != null) Text(streamLine, style: playerText(IosType.caption, opacity: 0.5)),
      ]),
      if (synopsis != null && synopsis.isNotEmpty)
        PlayerTap(
          haptic: false,
          onTap: () => setState(() => _moreSynopsis = !_moreSynopsis),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: double.infinity,
                child: Text(synopsis, maxLines: _moreSynopsis ? null : 2, overflow: TextOverflow.ellipsis, style: playerText(IosType.subheadline, opacity: 0.75)),
              ),
            ),
            Text(_moreSynopsis ? context.l10n.mediaLess : context.l10n.mediaMore, style: playerText(IosType.caption, weight: FontWeight.w600)),
          ]),
        ),
      _actions(),
      if (model.availableKinds.length > 1) PlayerKindPicker(model: model),
      if (session.showsEpisodes) ...[
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Text(context.l10n.mediaEpisodes, style: playerText(IosType.headline)),
            const Spacer(),
            Text(context.l10n.mediaWatchedOfTotal(watched, model.episodes.length), style: playerText(IosType.caption, opacity: 0.55)),
          ]),
        ),
        if (list.seasons.isNotEmpty)
          KeyedSubtree(
            key: _selector,
            child: PlayerSeasonSelector(
              seasons: list.seasons,
              shown: list.shown,
              onPick: (s) {
                setState(() => _pickedSeason = s);
                WidgetsBinding.instance.addPostFrameCallback((_) => _revealPicked());
              },
            ),
          ),
        Column(spacing: 8, children: [
          for (final episode in list.episodes)
            PlayerEpisodeRow(
              key: episode.id == model.episode.id ? _playingRow : ValueKey(episode.id),
              episode: episode,
              current: episode.id == model.episode.id,
              artwork: session.artworkUrl,
              stillWidth: _stillWidth,
              showsSeason: list.seasons.isEmpty,
              onTap: () => model.play(episode),
            ),
        ]),
      ],
    ];
    return Stack(fit: StackFit.expand, children: [
      ListView.separated(
        key: const Key('player.watchpage'),
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18).plusBottomInset(context),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, i) => children[i],
      ),
    ]);
  }

  /// Equal tiles, never scrolling sideways: all six in a row when each gets 96 points (an iPad), else two rows of
  /// three.
  Widget _actions() {
    final rate = model.rate;
    Widget icon(IconData data) => Icon(data, size: 21, color: playerWhite);
    final tiles = <(String, Widget, PlayerSheet)>[
      (rate == 1 ? context.l10n.mediaSpeed : PlayerGestureMath.rate(rate), icon(CupertinoIcons.speedometer), PlayerSheet.speed),
      (context.l10n.mediaAudioAndSubs, icon(CupertinoIcons.captions_bubble), PlayerSheet.audioSubtitles),
      (model.quality.isAuto ? context.l10n.mediaQuality : model.quality.label, icon(CupertinoIcons.slider_horizontal_3), PlayerSheet.quality),
      (context.l10n.mediaSources, const ServerRackGlyph(size: 21), PlayerSheet.sources),
      (model.sleepTimer == null ? context.l10n.mediaSleep : context.l10n.mediaSleepOn, icon(CupertinoIcons.moon_zzz), PlayerSheet.sleepTimer),
      (context.l10n.mediaSettings, icon(CupertinoIcons.gear), PlayerSheet.settings),
    ];
    Widget chip((String, Widget, PlayerSheet) tile) {
      final (title, icon, sheet) = tile;
      return PlayerTap(
        onTap: () => model.openSheet(sheet),
        label: title,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: ShapeDecoration(
            color: playerWhite.withValues(alpha: 0.1),
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, spacing: 6, children: [
            SizedBox(height: 22, child: Center(child: icon)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(title, maxLines: 1, style: playerText(IosType.caption, weight: FontWeight.w600)),
            ),
          ]),
        ),
      );
    }

    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= 6 * 96 + 5 * 8) {
        return Row(spacing: 8, children: [for (final t in tiles) Expanded(child: chip(t))]);
      }
      return Column(spacing: 8, children: [
        for (final start in const [0, 3])
          Row(spacing: 8, children: [for (final t in tiles.sublist(start, start + 3)) Expanded(child: chip(t))]),
      ]);
    });
  }
}

/// iOS `PlayerAmbientBackdrop`: the show's artwork, blurred and darkened, so the page takes on its colours; plain
/// dark without artwork. Fills the portrait player behind the video and the watch page, status bar included.
class PlayerAmbientBackdrop extends StatelessWidget {
  const PlayerAmbientBackdrop({super.key, this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    return ExcludeSemantics(
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xFF0F0F0F)),
        if (url != null && url.isNotEmpty)
          Opacity(
            opacity: 0.55,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30, tileMode: TileMode.clamp),
              child: Image(
                image: sourceImageProvider(url, cacheWidth: 240),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
              ),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x26000000), Color(0x8C000000), Color(0xD9000000)],
            ),
          ),
        ),
      ]),
    );
  }
}

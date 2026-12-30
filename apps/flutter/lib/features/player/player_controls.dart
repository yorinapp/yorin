import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/media/player_policies.dart' show PlayerFullScreenPolicy;
import '../../player/playback_session.dart' show PlayerMediaKind;
import '../../player/player_logic.dart';
import '../../player/player_model.dart';
import '../../player/player_settings.dart';
import '../library/title_aliases.dart' show TitleKind, titleAliasesProvider;
import '../media_providers/ui/torrent_player_chip.dart';
import '../reader/reader_chrome.dart' show MarqueeText;
import '../tv/tv_player_keys.dart' show TvSeekScrubber;
import 'player_format.dart';
import 'player_glass.dart';
import 'player_seek_bar.dart';
import 'player_widgets.dart';
import '../../design/haptics.dart';
import '../../design/widgets/source_label.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';

const _white = playerWhite;
const _tabular = [FontFeature.tabularFigures()];

/// The step of the ±10 s buttons when settings give none (iOS `PlayerSettings.doubleTapStep` default).
const playerSeekStep = Duration(seconds: 10);

/// iOS `PlayerControls`: one soft scrim top and bottom; a back button, two-line title and round icon buttons on top;
/// previous, a play disc and next in the middle; the time, a "+10s" chip and the seek bar, then grouped icon capsules
/// at the bottom. Portrait (inline) keeps the essentials and a full screen button.
class PlayerControls extends StatelessWidget {
  const PlayerControls({
    super.key,
    required this.model,
    required this.landscape,
    this.regularWidth = false,
    this.phone = true,
    this.pipAvailable = false,
    required this.onBack,
    required this.onEnterFullScreen,
    required this.onExitFullScreen,
    this.onPip,
    this.tvScrubber,
    this.onTranslate,
  });

  final PlayerModel model;
  final bool landscape;

  /// A wide window (an iPad or desktop): the episodes sidebar toggle shows.
  final bool regularWidth;
  final bool phone;
  final bool pipAvailable;
  final VoidCallback onBack;
  final VoidCallback onEnterFullScreen;
  final VoidCallback onExitFullScreen;
  final VoidCallback? onPip;

  /// On a TV: the remote's scrub preview, drawn over the seek bar.
  final TvSeekScrubber? tvScrubber;

  /// On a TV: opens the Translate subtitles panel (a button beside the tracks one).
  final VoidCallback? onTranslate;

  bool get _backExitsFullScreen =>
      PlayerFullScreenPolicy.backExitsFullScreen(fullScreen: landscape, phone: phone, fillsWindow: model.fullScreen && !landscape);

  @override
  Widget build(BuildContext context) {
    final pad = EdgeInsets.fromLTRB(landscape ? 28 : 10, landscape ? 16 : 6, landscape ? 28 : 10, landscape ? 14 : 4);
    return Stack(fit: StackFit.expand, children: [
      IgnorePointer(child: _Scrim(landscape: landscape)),
      SafeArea(
        top: landscape,
        bottom: landscape,
        child: Padding(
          padding: pad,
          child: Column(children: [
            _topBar(context),
            const Spacer(),
            _bottomBar(context),
          ]),
        ),
      ),
      Center(child: PlayerTransport(model: model, compact: !landscape)),
    ]);
  }

  Widget _topBar(BuildContext context) {
    final session = model.session;
    final subtitle = session.showsEpisodes ? model.episode.subtitle : session.topSubtitle;
    return Row(spacing: 10, children: [
      PlayerIconButton(
        key: const Key('player.back'),
        icon: landscape ? CupertinoIcons.chevron_back : CupertinoIcons.chevron_down,
        label: _backExitsFullScreen ? context.l10n.mediaExitFullScreen : context.l10n.commonClose,
        onPressed: onBack,
      ),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          // iOS `TitleAliases.shared.display(title, kind:)`: the English title for anime when "English titles" is on.
          Consumer(
            builder: (context, ref, _) => MarqueeText(
              ref.watch(titleAliasesProvider).display(
                    session.title,
                    kind: session.kind == PlayerMediaKind.anime ? TitleKind.anime : null,
                  ),
              style: const TextStyle(color: _white, fontSize: 15, fontWeight: FontWeight.w600, decoration: TextDecoration.none),
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: 1),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 12, decoration: TextDecoration.none),
            ),
          ],
          // "Playing from (icon) AnimeUnity · CloudStream" once the stream is up (iOS `PlayingFromLabel`).
          if (!model.showsSpinner)
            if (model.playingFrom case final source?) PlayingFromLabel(source: source),
        ]),
      ),
      if (model.isTorrentActive)
        if (model.activeStream?.url case final url?) TorrentPlayerChip(url: url, compact: !landscape),
      if (model.sleepTimer case final timer?) PlayerSleepBadge(timer: timer, onTap: () => model.openSheet(PlayerSheet.sleepTimer)),
      PlayerIconGroup(spacing: 4, children: [
        if (pipAvailable && onPip != null)
          PlayerIconButton(
            icon: CupertinoIcons.rectangle_on_rectangle,
            symbol: 'pip.enter',
            label: context.l10n.mediaPictureInPicture,
            plain: true,
            onPressed: onPip!,
          ),
        if (PlayerAirPlayButton.supported) const PlayerAirPlayButton(),
        if (landscape)
          PlayerIconButton(icon: CupertinoIcons.lock_open, label: context.l10n.mediaLockControls, plain: true, onPressed: model.toggleLock),
        if (regularWidth && landscape)
          PlayerIconButton(
            icon: CupertinoIcons.sidebar_right,
            label: model.sidePanelVisible ? context.l10n.mediaHideEpisodes : context.l10n.mediaShowEpisodes,
            plain: true,
            onPressed: () {
              model.sidePanelVisible = !model.sidePanelVisible;
              model.changed();
            },
          ),
        PlayerIconButton(
          icon: CupertinoIcons.gear,
          symbol: 'gearshape',
          label: context.l10n.mediaPlayerSettings,
          plain: true,
          onPressed: () => model.openSheet(PlayerSheet.settings),
        ),
      ]),
    ]);
  }

  Widget _bottomBar(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, spacing: landscape ? 10 : 2, children: [
      Row(spacing: 8, children: [
        PlayerClockText(clock: model.clock),
        const Spacer(),
        PlayerStepChip(model: model),
        if (!landscape)
          PlayerIconButton(
            key: const Key('player.fullscreen'),
            icon: CupertinoIcons.arrow_up_left_arrow_down_right,
            label: context.l10n.mediaFullScreen,
            plain: true,
            onPressed: onEnterFullScreen,
          ),
      ]),
      PlayerClockSeekBar(model: model, tvScrubber: tvScrubber),
      if (landscape) _actionRow(context),
    ]);
  }

  Widget _actionRow(BuildContext context) {
    return Row(spacing: 10, children: [
      PlayerIconGroup(children: [
        PlayerIconButton(
          icon: CupertinoIcons.speedometer,
          symbol: 'gauge.with.needle',
          label: context.l10n.mediaSpeed,
          plain: true, onPressed: () => model.openSheet(PlayerSheet.speed)),
        PlayerIconButton(
          key: const Key('player.tracks'),
          icon: CupertinoIcons.captions_bubble,
          label: context.l10n.mediaAudioAndSubtitlesLower,
          plain: true,
          onPressed: () => model.openSheet(PlayerSheet.audioSubtitles),
        ),
        if (onTranslate != null)
          PlayerIconButton(
            key: const Key('player.translate'),
            icon: CupertinoIcons.globe,
            label: context.l10n.translationTranslateEllipsis,
            plain: true,
            onPressed: onTranslate!,
          ),
        PlayerIconButton(icon: CupertinoIcons.slider_horizontal_3, label: context.l10n.mediaQuality, plain: true, onPressed: () => model.openSheet(PlayerSheet.quality)),
        PlayerIconButton(icon: CupertinoIcons.square_stack_3d_up, glyph: const ServerRackGlyph(size: 19), label: context.l10n.mediaSources, plain: true, onPressed: () => model.openSheet(PlayerSheet.sources)),
      ]),
      if (model.rate != 1)
        PlayerGlass(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(PlayerGestureMath.rate(model.rate),
              style: const TextStyle(color: _white, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: _tabular, decoration: TextDecoration.none)),
        ),
      const Spacer(),
      PlayerIconGroup(children: [
        if (model.session.showsEpisodes)
          PlayerIconButton(icon: CupertinoIcons.rectangle_stack, label: context.l10n.mediaEpisodes, plain: true, onPressed: () => model.openSheet(PlayerSheet.episodes)),
        PlayerIconButton(icon: _fitIcon(model.fit), glyph: _fitGlyph(model.fit), label: model.fit.title, plain: true, onPressed: model.cycleFit),
        PlayerIconButton(
          key: const Key('player.exitFullscreen'),
          icon: CupertinoIcons.arrow_down_right_arrow_up_left,
          label: context.l10n.mediaExitFullScreen,
          plain: true,
          onPressed: onExitFullScreen,
        ),
        // The menu comes out of the button, as SwiftUI's `Menu` does.
        Builder(
          builder: (button) => PlayerIconButton(
            icon: CupertinoIcons.ellipsis,
            label: context.l10n.mediaMore,
            plain: true,
            onPressed: () => _more(button),
          ),
        ),
      ]),
    ]);
  }

  static Widget? _fitGlyph(VideoFit fit) => switch (fit) {
        VideoFit.fit => const FitGlyph(inward: true),
        VideoFit.fill => const FitGlyph(inward: false),
        VideoFit.stretch => null,
      };

  static IconData _fitIcon(VideoFit fit) => switch (fit) {
        VideoFit.fit => CupertinoIcons.arrow_down_right_arrow_up_left,
        VideoFit.fill => CupertinoIcons.arrow_up_left_arrow_down_right,
        VideoFit.stretch => CupertinoIcons.arrow_left_right_square,
      };

  void _more(BuildContext context) {
    // iOS: a Menu of four buttons with symbols, no check marks.
    showYorinMenu(context, [
      for (final (title, icon, symbol, sheet) in [
        (context.l10n.mediaSleepTimer, CupertinoIcons.moon_zzz, 'moon.zzz', PlayerSheet.sleepTimer),
        (context.l10n.mediaSubtitleStyle, CupertinoIcons.textformat, 'textformat', PlayerSheet.subtitleStyle),
        (context.l10n.mediaOnlineSubtitles, CupertinoIcons.search, 'magnifyingglass', PlayerSheet.onlineSubtitles),
        (context.l10n.mediaPlayerSettings, CupertinoIcons.gear, 'gearshape', PlayerSheet.settings),
      ])
        YorinMenuAction(label: title, icon: icon, symbol: symbol, onTap: () => model.openSheet(sheet)),
    ]);
  }
}

class _Scrim extends StatelessWidget {
  const _Scrim({required this.landscape});

  final bool landscape;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final stops = PlayerScrim.stops(height: constraints.maxHeight, landscape: landscape);
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [for (final s in stops) Color.fromRGBO(0, 0, 0, s.opacity)],
              stops: [for (final s in stops) s.location],
            ),
          ),
        );
      });
}

/// "12:04 / 24:00" following the fast clock.
class PlayerClockText extends StatelessWidget {
  const PlayerClockText({super.key, required this.clock});

  final PlayerClock clock;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: clock,
        builder: (context, _) => PlayerTimeText(
          position: Duration(milliseconds: clock.positionMs),
          duration: Duration(milliseconds: clock.durationMs),
        ),
      );
}

/// The seek bar over the fast clock; the seek goes to the model (jump guard, progress write).
class PlayerClockSeekBar extends StatelessWidget {
  const PlayerClockSeekBar({super.key, required this.model, this.tvScrubber});

  final PlayerModel model;
  final TvSeekScrubber? tvScrubber;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: tvScrubber == null ? model.clock : Listenable.merge([model.clock, tvScrubber!]),
        builder: (context, _) => PlayerSeekBar(
          key: const Key('player.seekbar'),
          position: Duration(milliseconds: model.clock.positionMs),
          duration: Duration(milliseconds: model.clock.durationMs),
          buffered: Duration(milliseconds: model.clock.bufferedMs),
          onSeek: (target) {
            model.seek(target.inMilliseconds);
            model.scheduleHide();
          },
          onScrubbing: model.setScrubbing,
          skips: [for (final s in model.skips) (Duration(milliseconds: s.startMs), Duration(milliseconds: s.endMs))],
          preview: switch (tvScrubber?.target) {
            final ms? => Duration(milliseconds: ms),
            null => null,
          },
        ),
      );
}

/// "12:04 / 24:00".
class PlayerTimeText extends StatelessWidget {
  const PlayerTimeText({super.key, required this.position, required this.duration});

  final Duration position;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final elapsed = PlayerFormat.time(position);
    final total = duration > Duration.zero ? PlayerFormat.time(duration) : '--:--';
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: _tabular, decoration: TextDecoration.none);
    return Semantics(
      label: context.l10n.mediaPlayerTimeOf(elapsed, total),
      excludeSemantics: true,
      child: Text.rich(TextSpan(style: style, children: [
        TextSpan(text: elapsed, style: const TextStyle(color: _white)),
        TextSpan(text: ' / $total', style: const TextStyle(color: Color(0x99FFFFFF))),
      ])),
    );
  }
}

/// "+10s": jumps ahead by the double-tap step.
class PlayerStepChip extends StatelessWidget {
  const PlayerStepChip({super.key, required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) {
    final step = model.settings.doubleTapStep;
    return Semantics(
      button: true,
      label: context.l10n.mediaForwardSeconds(step),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () {
          Haptics.play(HapticEvent.press);
          model.seekBy(step * 1000);
          model.scheduleHide();
        },
        child: PlayerGlass(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
            const Icon(CupertinoIcons.goforward, size: 13, color: _white),
            Text(
              PlayerFormat.seekLabel(step),
              style: const TextStyle(color: _white, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: _tabular, decoration: TextDecoration.none),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The sleep timer's countdown in the top bar.
class PlayerSleepBadge extends StatelessWidget {
  const PlayerSleepBadge({super.key, required this.timer, required this.onTap});

  final SleepTimer timer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: context.l10n.mediaSleepTimer,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: PlayerGlass(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: StreamBuilder<DateTime>(
              stream: Stream.periodic(const Duration(seconds: 1), (_) => DateTime.now()),
              initialData: DateTime.now(),
              builder: (context, snapshot) => Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
                const Icon(CupertinoIcons.moon_zzz_fill, size: 13, color: _white),
                Text(
                  timer.label(snapshot.data ?? DateTime.now()),
                  style: const TextStyle(color: _white, fontSize: 12, fontWeight: FontWeight.w600, fontFeatures: _tabular, decoration: TextDecoration.none),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Previous, the play/pause disc and next, with the buffering spinner in the disc (iOS `PlayerTransport`). Without
/// episodes (a movie) only the disc shows: the skip step lives in the "+10s" chip.
class PlayerTransport extends StatelessWidget {
  const PlayerTransport({super.key, required this.model, required this.compact});

  final PlayerModel model;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 56.0 : 76.0;
    final episodes = model.session.showsEpisodes;
    final icon = model.phase == PlayerPhase.ended
        ? CupertinoIcons.arrow_counterclockwise
        : model.isPlaying
            ? CupertinoIcons.pause_fill
            : CupertinoIcons.play_fill;
    return Row(mainAxisSize: MainAxisSize.min, spacing: compact ? 40 : 72, children: [
      if (episodes)
        _side(CupertinoIcons.backward_end_fill, context.l10n.mediaPreviousEpisode, enabled: model.previousEpisode != null, onTap: model.playPrevious),
      Semantics(
        button: true,
        label: model.isPlaying ? context.l10n.mediaPause : context.l10n.mediaPlay,
        excludeSemantics: true,
        child: GestureDetector(
          key: const Key('player.play'),
          onTap: () {
            Haptics.play(HapticEvent.toggle);
            model.togglePlay();
            model.scheduleHide();
          },
          child: Stack(clipBehavior: Clip.none, children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, 4))],
              ),
              child: PlayerGlass(
                circle: true,
                tint: 0.2,
                child: SizedBox.square(
                  dimension: size,
                  child: Center(
                    child: model.showsSpinner
                        ? const CupertinoActivityIndicator(radius: 14, color: _white)
                        : Icon(icon, size: size * 0.4, color: _white),
                  ),
                ),
              ),
            ),
            // Under the spinner while the stream opens: where it is being opened from.
            if (model.showsSpinner)
              if (model.playingFrom case final source?)
                Positioned(
                  top: -34,
                  left: -140,
                  right: -140,
                  child: Center(child: PlayingFromLabel(source: source, capsule: true)),
                ),
          ]),
        ),
      ),
      if (episodes)
        _side(CupertinoIcons.forward_end_fill, context.l10n.mediaNextEpisode, enabled: model.nextEpisode != null, onTap: model.playNext),
    ]);
  }

  Widget _side(IconData icon, String label, {bool enabled = true, required VoidCallback onTap}) => Semantics(
        button: true,
        label: label,
        enabled: enabled,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: SizedBox.square(
            dimension: 52,
            child: Icon(icon, size: compact ? 20 : 26, color: _white.withValues(alpha: enabled ? 1 : 0.3)),
          ),
        ),
      );
}

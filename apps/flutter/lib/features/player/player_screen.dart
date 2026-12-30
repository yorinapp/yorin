import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/media/media.dart';
import '../../player/playback_session.dart';
import '../../player/player_args.dart';
import '../../player/player_engine.dart';
import '../../player/player_model.dart';
import '../../player/player_native_bridge.dart';
import '../../player/player_platform.dart';
import '../../player/player_settings.dart';
import '../../app/tv/is_television.dart';
import '../media_providers/ui/torrent_settings_screen.dart' show showTorrentExplanation;
import '../tv/tv_player_keys.dart';
import '../tv/tv_translate_panel.dart';
import 'player_controls.dart';
import 'player_gestures.dart';
import '../../design/widgets/ios_type.dart';
import 'player_widgets.dart';
import 'player_glass.dart';
import 'player_overlays.dart';
import 'player_episodes.dart';
import 'player_providers.dart';
import 'player_sheets.dart';
import 'player_subtitle_overlay.dart';
import 'player_watch_page.dart';
import '../../design/theme.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../l10n/l10n.dart';

/// The player: video, gestures, controls, overlays, panels. Portrait shows the video on top with the watch page
/// below; landscape (or full screen) fills the window. Pass a [session] (a title with episodes) or [args] (one URL).
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, this.args, this.session, this.onClose, this.immersive = true})
    : assert(args != null || session != null, 'Pass a session or args');

  final PlayerArgs? args;
  final PlaybackSession? session;

  /// Defaults to popping the route.
  final VoidCallback? onClose;

  /// Turns the device and hides the system bars for full screen; off in widget tests.
  final bool immersive;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>  {
  late final PlayerEngine _engine;
  late final PlayerModel _model;
  late final PlayerPlatform _platform;
  final PlayerGestureHud _hud = PlayerGestureHud();
  final FocusNode _focus = FocusNode();
  late final PlayerNativeBridge _bridge;
  bool _pipAvailable = false;
  bool _wasPlaying = false;

  /// The remote's D-pad on a TV (left/right scrub with a preview, OK plays or commits, up/down the controls).
  TvPlayerKeyController? _tv;

  /// The model, for parity captures and widget tests that open a panel directly.
  @visibleForTesting
  PlayerModel get debugModel => _model;

  @override
  void initState() {
    super.initState();
    _platform = ref.read(playerPlatformProvider);
    _engine = ref.read(playerEngineFactoryProvider)();
    final session = widget.session ?? _sessionFor(widget.args!);
    _model = PlayerModel(
      session: session,
      engine: _engine,
      settings: ref.read(playerSettingsProvider),
      platform: _platform,
      deps: ref.read(playerDepsProvider),
    );
    _model.addListener(_modelChanged);
    unawaited(_platform.keepAwake.set(true));
    _bridge = PlayerNativeBridge(model: _model, platform: _platform)..start();
    _bridge.inPip.addListener(_pipChanged);
    unawaited(_platform.pip.isAvailable().then((v) {
      if (mounted) setState(() => _pipAvailable = v);
    }));
    unawaited(_bridge.setAutomatic(_model.settings.autoPip));
    final television = ref.read(isTelevisionProvider).value ?? false;
    if (television) _tv = TvPlayerKeyController(_TvHost(_model));
    if (!television) WidgetsBinding.instance.addPostFrameCallback((_) => _openIfWanted());
    unawaited(_model.start());
  }

  /// Opens in full screen when Settings › Watching › Start in full screen is on (iOS `PlayerOrientation.openIfWanted`):
  /// a phone turns sideways, an iPad fills its window; a window already wide stays as it is.
  void _openIfWanted() {
    if (!mounted) return;
    final size = MediaQuery.sizeOf(context);
    final opening = PlayerFullScreenPolicy.opening(
      startInFullScreen: _model.settings.startInFullScreen,
      phone: size.shortestSide < 600,
      windowIsLandscape: size.width > size.height,
    );
    if (opening != PlayerOpening.watchPage) _enterFullScreen();
  }

  static PlaybackSession _sessionFor(PlayerArgs args) => PlaybackSession.single(
    title: args.title,
    episodeTitle: args.subtitle,
    startPositionMs: args.start.inMilliseconds,
    callbacks: _reporting(args.reporter),
    stream: MediaStream(
      url: args.url,
      headers: args.headers,
      kind: StreamKind.unknown,
      subtitles: [
        for (final s in args.subtitles)
          SubtitleRef(url: s.url, label: s.title ?? s.language ?? currentL10n().mediaSubtitlesFallback, lang: s.language, isDefault: s.selected),
      ],
    ),
  );

  /// The session's hooks that tell [reporter] (a Jellyfin server) about playing, progress, pause, stop and watched.
  static PlaybackCallbacks _reporting(PlayerProgressReporter? reporter) {
    if (reporter == null) return const PlaybackCallbacks();
    return PlaybackCallbacks(
      onPlayback: (event, episode, positionMs, durationMs) => switch (event) {
        PlaybackEvent.play => reporter.progress(positionMs, paused: false),
        PlaybackEvent.pause => reporter.progress(positionMs, paused: true),
        PlaybackEvent.close => reporter.stopped(positionMs),
      },
      onProgress: (episode, progress) => reporter.progress(progress.positionMs, paused: false),
      onWatched: (episode) => reporter.watched(),
    );
  }

  void _pipChanged() {
    if (mounted) setState(() {});
  }

  void _modelChanged() {
    if (_model.closeRequested && mounted) _close();
    final consent = _model.torrentConsent;
    if (consent != null && !identical(consent, _askedConsent) && mounted) {
      _askedConsent = consent;
      // The one-time explanation, from the player (a listed torrent about to start).
      // From inside the player's dark theme (iOS presents it inside `PlayerView`, `.colorScheme(.dark)`).
      unawaited(showTorrentExplanation(_themedContext ?? context, dismissible: false).then((accepted) {
        if (identical(_model.torrentConsent, consent)) _model.answerTorrentConsent(accepted);
      }));
    }
    final playing = _model.isPlaying;
    if (playing != _wasPlaying) {
      _wasPlaying = playing;
      unawaited(_platform.keepAwake.set(playing || _model.phase == PlayerPhase.loading));
    }
  }

  @override
  void dispose() {
    _model.removeListener(_modelChanged);
    _model.close();
    _bridge.inPip.removeListener(_pipChanged);
    unawaited(_bridge.setAutomatic(false));
    _bridge.dispose();
    unawaited(_platform.keepAwake.set(false));
    unawaited(_platform.levels.resetBrightness());
    if (widget.immersive) unawaited(_platform.window.restore());
    _hud.dispose();
    _focus.dispose();
    _tv?.dispose();
    _model.dispose();
    unawaited(_engine.dispose());
    super.dispose();
  }

  bool _closing = false;
  TorrentConsent? _askedConsent;

  /// A context under the player's dark theme, for sheets presented from model callbacks.
  BuildContext? _themedContext;

  void _close() {
    if (_closing) return;
    _closing = true;
    final onClose = widget.onClose;
    if (onClose != null) return onClose();
    Navigator.of(context).maybePop();
  }

  void _enterFullScreen() {
    _model.fullScreen = true;
    _model.changed();
    if (widget.immersive) unawaited(_platform.window.setFullScreen(true));
  }

  void _exitFullScreen() {
    _model.fullScreen = false;
    _model.changed();
    if (widget.immersive) unawaited(_platform.window.restore());
  }

  void _back(bool landscape, bool phone) {
    final fills = _model.fullScreen && !landscape;
    if (PlayerFullScreenPolicy.backExitsFullScreen(fullScreen: landscape || _model.fullScreen, phone: phone, fillsWindow: fills)) {
      _exitFullScreen();
    } else {
      _close();
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    // The TV remote first: its arrows scrub, where a keyboard's seek and change the volume.
    final tv = _tv;
    if (tv != null) {
      final handled = tv.handle(event);
      if (handled != KeyEventResult.ignored) return handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    // iOS `PlayerView` key commands (they don't bring the controls up themselves).
    if (key == LogicalKeyboardKey.space) {
      _model.togglePlay();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _model.seekBy(-_model.settings.doubleTapStep * 1000);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _model.seekBy(_model.settings.doubleTapStep * 1000);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      unawaited(_model.nudgeVolume(0.1));
    } else if (key == LogicalKeyboardKey.arrowDown) {
      unawaited(_model.nudgeVolume(-0.1));
    } else if (key == LogicalKeyboardKey.keyF) {
      // The iPad side panel and the controls.
      _model.sidePanelVisible = !_model.sidePanelVisible;
      _model.toggleControls();
    } else if (key == LogicalKeyboardKey.keyN) {
      _model.keyNext();
    } else if (key == LogicalKeyboardKey.keyS) {
      _model.keySkip();
    } else if (key == LogicalKeyboardKey.keyC) {
      _model.toggleSubtitles();
    } else if (key == LogicalKeyboardKey.escape) {
      if (_model.activeSheet != null) {
        _model.closeSheet();
      } else {
        _back(MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height, true);
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The video with its subtitles, gestures, controls and overlays.
  Widget _stage(BuildContext context, {required bool landscape, required bool phone, required bool wide}) {
    final model = _model;
    // iOS hides the controls while dead-ended (`controlsVisible, !locked, !isDeadEnd`): the card is the only UI.
    final controlsShown = model.controlsVisible && !model.isDeadEnd;
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(fit: StackFit.expand, children: [
        ClipRect(
          child: Transform.scale(
            scale: model.zoom,
            child: _engine.buildVideo(context),
          ),
        ),
        SubtitleOverlay(model: model, landscape: landscape),
        PlayerGestureLayer(model: model, hud: _hud),
        if (model.locked)
          PlayerLockOverlay(model: model, hud: _hud)
        else
          IgnorePointer(
            ignoring: !controlsShown || _bridge.inPip.value,
            child: AnimatedOpacity(
              opacity: controlsShown ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: PlayerControls(
                model: model,
                landscape: landscape,
                regularWidth: wide,
                phone: phone,
                pipAvailable: _pipAvailable,
                onBack: () => _back(landscape, phone),
                onEnterFullScreen: _enterFullScreen,
                onExitFullScreen: _exitFullScreen,
                onPip: () => unawaited(_bridge.enterPip()),
                tvScrubber: _tv?.scrubber,
                onTranslate: _tv == null ? null : () => showTvTranslatePanel(context, _model),
              ),
            ),
          ),
        PlayerGestureHudView(model: model, hud: _hud),
        PlayerOverlays(model: model, landscape: landscape),
        // Full screen: centred on the video. Portrait: the page draws it above the watch page (see [_body]).
        if (model.isDeadEnd && landscape) Center(child: PlayerDeadEndCard(model: model, onClose: _close)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    // iOS `.environment(\.colorScheme, .dark)`: the player, its sheets and menus are dark in either appearance.
    final theme = ref.watch(themeSettingsProvider);
    final palette = theme.darkTheme.palette(dark: true, amoled: theme.amoled);
    return YorinTheme(
      palette: palette,
      dark: true,
      child: CupertinoTheme(
        data: cupertinoTheme(palette, dark: true),
        child: Builder(
          builder: (themed) {
            _themedContext = themed;
            return _body(context);
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: ListenableBuilder(
          listenable: _model,
          builder: (context, _) => LayoutBuilder(builder: (context, box) {
            final size = box.biggest;
            final wide = size.shortestSide >= 600;
            final phone = !wide;
            final landscape = PlayerFullScreenPolicy.isFullScreen(width: size.width, height: size.height, forced: _model.fullScreen);
            final sheet = _model.activeSheet;
            // iOS: landscape, a regular size class and at least 900 pt wide; it stays while a side panel is open.
            final showsSide = wide && landscape && size.width >= 900 && _model.sidePanelVisible;
            final Widget body;
            if (landscape) {
              final stage = _stage(context, landscape: true, phone: phone, wide: wide);
              body = showsSide
                  ? Row(children: [
                      Expanded(child: stage),
                      SizedBox(
                        width: size.width * 0.32 < 380 ? size.width * 0.32 : 380,
                        child: PlayerGlass(radius: 0, tint: 0.7, child: SafeArea(left: false, child: _SidebarEpisodes(model: _model))),
                      ),
                    ])
                  : stage;
            } else {
              // iOS: the ambient backdrop fills the window (status bar included) behind the video and the page.
              final top = MediaQuery.paddingOf(context).top;
              body = Stack(fit: StackFit.expand, children: [
                PlayerAmbientBackdrop(url: _model.session.artworkUrl),
                Column(children: [
                  SizedBox(height: top),
                  AspectRatio(aspectRatio: 16 / 9, child: _stage(context, landscape: false, phone: phone, wide: wide)),
                  Expanded(child: PlayerWatchPage(model: _model)),
                ]),
                // The dead-end card is centred on the video and spills over the watch page, never clipped.
                if (_model.isDeadEnd)
                  Positioned.fill(
                    child: CustomSingleChildLayout(
                      delegate: PlayerCenteredAt(centerY: top + size.width * 9 / 16 / 2),
                      child: PlayerDeadEndCard(model: _model, onClose: _close),
                    ),
                  ),
              ]);
            }
            return Stack(fit: StackFit.expand, children: [
              body,
              // The panel slides in (a sheet from the bottom, a side panel from the right) and out again.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                reverseDuration: const Duration(milliseconds: 250),
                transitionBuilder: (child, animation) => PlayerSheetAnimation(animation: animation, child: child),
                layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                child: sheet == null
                    ? const SizedBox.shrink(key: ValueKey('player.nosheet'))
                    : landscape
                        ? PlayerSidePanel(key: ValueKey(('side', sheet)), sheet: sheet, model: _model)
                        : PlayerBottomSheet(key: ValueKey(('sheet', sheet)), sheet: sheet, model: _model),
              ),
            ]);
          }),
        ),
      ),
    );
  }
}

class _SidebarEpisodes extends StatelessWidget {
  const _SidebarEpisodes({required this.model});

  final PlayerModel model;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // "Episodes" with the hide button (iOS `PlayerSidebar`).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
          child: Row(children: [
            Text(context.l10n.mediaEpisodes, style: playerText(IosType.headline)),
            const Spacer(),
            Semantics(
              label: context.l10n.mediaHideEpisodes,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  model.sidePanelVisible = false;
                  model.changed();
                },
                child: const Icon(CupertinoIcons.sidebar_right, size: 19, color: playerWhite),
              ),
            ),
          ]),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20).plusBottomInset(context),
            child: PlayerEpisodesPanel(model: model, closesSheet: false),
          ),
        ),
      ]);
}

/// [PlayerModel] as the TV key controller sees it.
class _TvHost implements TvPlayerHost {
  _TvHost(this.model);
  final PlayerModel model;

  @override
  bool get controlsVisible => model.controlsVisible;
  @override
  int get positionMs => model.positionMs;
  @override
  int get durationMs => model.durationMs;
  @override
  void togglePlay() => model.togglePlay();
  @override
  void play() => model.resume();
  @override
  void pause() => model.pause();
  @override
  void seekTo(int ms) => model.seek(ms);
  @override
  void showControls() => model.showControls();
  @override
  void next() => model.playNext();
  @override
  void previous() => model.playPrevious();
}

/// Lays its child out at its own size, centred horizontally and on [centerY], kept inside the page (the portrait
/// dead-end card over the 16:9 video).
class PlayerCenteredAt extends SingleChildLayoutDelegate {
  PlayerCenteredAt({required this.centerY});

  final double centerY;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen().deflate(const EdgeInsets.all(16));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxTop = size.height - childSize.height;
    final top = (centerY - childSize.height / 2).clamp(0.0, maxTop < 0 ? 0.0 : maxTop);
    return Offset((size.width - childSize.width) / 2, top);
  }

  @override
  bool shouldRelayout(PlayerCenteredAt oldDelegate) => oldDelegate.centerY != centerY;
}

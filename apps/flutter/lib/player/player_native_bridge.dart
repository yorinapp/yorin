/// Joins the player model to the device's Picture in Picture and background-audio ports: pushes the now-playing
/// metadata, answers the lock-screen and headphone buttons, enters PiP when the app goes to the background, and
/// settles playback correctly when PiP ends (restored to the app: keep playing and show the controls; dismissed
/// while the app is in the background: pause, as iOS's player does on close).
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';

import 'player_model.dart';
import 'player_native_ports.dart';
import 'player_platform.dart';
import '../l10n/l10n.dart';

class PlayerNativeBridge with WidgetsBindingObserver {
  PlayerNativeBridge({
    required this.model,
    required this.platform,
    this.seekStep = const Duration(seconds: 10),
    this.aspectRatio = 16 / 9,
    this.lifecycle,
    bool? androidPolicy,
  }) : androidPolicy = androidPolicy ?? defaultTargetPlatform == TargetPlatform.android;

  /// Whether the Android background-play rule applies (the iPhone app keeps its audio session).
  final bool androidPolicy;

  final PlayerModel model;
  final PlayerPlatform platform;
  final Duration seekStep;
  double aspectRatio;

  /// Starting lifecycle for tests; defaults to the binding's.
  AppLifecycleState? lifecycle;

  /// True while the video shows in the PiP window: the screen hides its chrome.
  final ValueNotifier<bool> inPip = ValueNotifier(false);

  StreamSubscription<PlayerRemoteCommand>? _commands;
  StreamSubscription<bool>? _pip;
  StreamSubscription<Duration>? _seeks;
  bool _started = false;
  bool _disposed = false;
  DateTime _lastPush = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastKey = '';
  bool _wasPlayingBeforePip = false;

  AppLifecycleState? get _state => lifecycle ?? WidgetsBinding.instance.lifecycleState;

  /// Starts listening; call once from `initState`.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _commands = platform.background.commands.listen(handleCommand);
    _pip = platform.pip.active.listen(_pipChanged);
    final background = platform.background;
    if (background is ChannelBackgroundPlayback) {
      _seeks = background.seeks.listen((d) => model.seek(d.inMilliseconds));
    }
    model.addListener(_modelChanged);
    unawaited(platform.background.start());
    push(force: true);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    model.removeListener(_modelChanged);
    unawaited(_commands?.cancel());
    unawaited(_pip?.cancel());
    unawaited(_seeks?.cancel());
    unawaited(platform.background.stop());
    inPip.dispose();
  }

  /// Lock screen, notification and headphone buttons.
  void handleCommand(PlayerRemoteCommand command) {
    if (_disposed) return;
    switch (command) {
      case PlayerRemoteCommand.play:
        model.resume();
      case PlayerRemoteCommand.pause:
        model.pause();
      case PlayerRemoteCommand.toggle:
        model.togglePlay();
      case PlayerRemoteCommand.next:
        model.playNext();
      case PlayerRemoteCommand.previous:
        model.playPrevious();
      case PlayerRemoteCommand.seekForward:
        model.seekBy(seekStep.inMilliseconds);
      case PlayerRemoteCommand.seekBack:
        model.seekBy(-seekStep.inMilliseconds);
    }
  }

  void _modelChanged() {
    if (_disposed) return;
    push();
  }

  /// Sends the now-playing state. Metadata and play state go at once; position-only ticks at most once a second
  /// (the OS extrapolates from position and rate in between).
  void push({bool force = false}) {
    final episode = model.episode;
    final label = model.session.showsEpisodes ? _episodeLabel(model) : '';
    final key = '${model.session.title}|$label|${model.isPlaying}|${model.rate}|${model.durationMs}|${episode.id}';
    final now = DateTime.now();
    if (!force && key == _lastKey && now.difference(_lastPush) < const Duration(seconds: 1)) return;
    _lastKey = key;
    _lastPush = now;
    unawaited(platform.background.update(
      title: model.session.title,
      subtitle: label.isEmpty ? null : label,
      artworkUrl: model.session.artworkUrl ?? episode.stillUrl,
      duration: Duration(milliseconds: model.durationMs),
      position: Duration(milliseconds: model.enginePositionMs),
      playing: model.isPlaying,
      rate: model.rate,
    ));
  }

  static String _episodeLabel(PlayerModel model) {
    final e = model.episode;
    final n = e.number == e.number.roundToDouble() ? e.number.toInt().toString() : e.number.toString();
    final prefix = e.season != null ? 'S${e.season} E$n' : currentL10n().mediaEpisodeNumber(n);
    return e.title.isEmpty ? prefix : '$prefix: ${e.title}';
  }

  /// PiP button.
  Future<bool> enterPip() {
    final stream = model.activeStream;
    return platform.pip.enter(
      aspectRatio: aspectRatio,
      url: stream?.url,
      headers: stream?.headers ?? const {},
      positionMs: model.enginePositionMs,
    );
  }

  /// Settings > Watching > Picture in Picture, and the current video shape.
  Future<void> setAutomatic(bool on) => platform.pip.setAutomatic(on, aspectRatio: aspectRatio);

  void _pipChanged(bool active) {
    if (_disposed || inPip.value == active) return;
    inPip.value = active;
    final pip = platform.pip;
    final channel = pip is ChannelPictureInPicture ? pip : null;
    if (active) {
      _wasPlayingBeforePip = model.isPlaying;
      model.hideControls();
      // iOS: an AVPlayer shows the video now; mpv waits paused until the window closes.
      if (channel?.handedOff ?? false) model.pause();
      return;
    }
    // iOS: carry on from where the AVPlayer stopped.
    final handBack = channel?.lastHandBack;
    if (handBack != null) model.seek(handBack.inMilliseconds);
    final state = _state;
    final foreground = state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (foreground) {
      // Expanded back into the app: carry on exactly as it was, with the controls up.
      if (_wasPlayingBeforePip && !model.isPlaying) model.resume();
      model.showControls();
    } else {
      // The window was dismissed with the app away: stop, as closing the player does.
      model.pause();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    lifecycle = null;
    switch (state) {
      case AppLifecycleState.inactive:
        // Backup for OS versions without automatic PiP: the home gesture drops the app to inactive first.
        if (model.settings.autoPip && model.isPlaying && !inPip.value && !model.locked) {
          unawaited(enterPip());
        }
      case AppLifecycleState.resumed:
        push(force: true);
        if (!inPip.value) model.showControls();
      case AppLifecycleState.paused:
        // Android: the sound goes on only when "Keep playing in the background" is on, and never in the PiP window
        // (which has its own controls); the foreground service keeps a playing stream alive without the surface.
        if (androidPolicy && !inPip.value && model.isPlaying && !model.settings.backgroundPlay) model.pause();
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        break;
    }
  }
}

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../domain/media/playback_policy.dart';
import 'media_kit_engine.dart';
import 'player_args.dart';
import 'player_engine.dart';
import 'player_engine_router.dart';
import 'player_settings.dart' show PlayerEnginePreference, SubtitleStyle;
import 'video_player_engine.dart';

/// The player's engine: the platform player (AVPlayer on iOS, Media3 on Android) for what it plays well and mpv for the
/// rest, per stream, following Settings > Watching > Player engine (iOS `HybridPlaybackEngine`). In Automatic a stream
/// the system player can't open, for a reason other than the network, gets one more try on mpv before the model's
/// failover moves on. The model sees one engine; the video surface follows the active one.
class HybridPlayerEngine implements PlayerEngine, RecoverableEngine {
  HybridPlayerEngine({
    required this.preference,
    bool? ios,
    bool? hasSystemEngine,
    PlayerEngine Function()? makeMpv,
    PlayerEngine Function()? makeSystem,
    bool Function()? allowBackground,
  }) : _ios = ios ?? (!kIsWeb && Platform.isIOS),
       _hasSystem = hasSystemEngine ?? (!kIsWeb && (Platform.isIOS || Platform.isAndroid)),
       _makeMpv = makeMpv ?? MediaKitEngine.new,
       _makeSystem = makeSystem ?? (() => VideoPlayerEngine(allowBackground: allowBackground));

  final PlayerEnginePreference Function() preference;
  final bool _ios;
  final bool _hasSystem;
  final PlayerEngine Function() _makeMpv;
  final PlayerEngine Function() _makeSystem;

  PlayerEngine? _mpv;
  PlayerEngine? _system;
  PlayerEngine? _active;
  StreamSubscription<PlayerState>? _sub;
  final _states = StreamController<PlayerState>.broadcast();
  final _surface = ValueNotifier<int>(0);
  PlayerState _state = const PlayerState();
  bool _disposed = false;

  /// Streams the system player couldn't open this session: they go straight to mpv next time.
  final _needsMpv = <String>{};

  double _rate = 1;
  double? _volume;
  SubtitleStyle? _style;
  ({int delayMs, double skew})? _timing;
  bool? _subtitleVisible;

  /// Which engine is active now (tests and the PiP bridge read it).
  PlaybackEngineKind? get activeKind => _active == null ? null : (identical(_active, _system) ? PlaybackEngineKind.system : PlaybackEngineKind.mpv);

  @override
  PlayerState get state => _state;

  @override
  Stream<PlayerState> get states => _states.stream;

  PlayerEngine get _mpvEngine => _mpv ??= _makeMpv();
  PlayerEngine get _systemEngine => _system ??= _makeSystem();

  void _emit(PlayerState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  Future<void> _activate(PlayerEngine engine) async {
    if (identical(engine, _active)) return;
    final old = _active;
    await _sub?.cancel();
    _active = engine;
    if (old != null) await old.stop();
    _surface.value++;
    _sub = engine.states.listen(_forward);
    _emit(const PlayerState());
    // What the model set on the previous engine carries over.
    await engine.setRate(_rate);
    final volume = _volume;
    if (volume != null && (engine.supportsVolumeBoost || volume <= 100)) await engine.setVolume(volume);
  }

  static String _key(PlayerArgs a) => a.originalUrl ?? a.url;

  @override
  Future<void> open(PlayerArgs args) async {
    final pref = preference();
    var kind = PlaybackEngineRouter.engine(args, preference: pref, ios: _ios, hasSystemEngine: _hasSystem);
    if (pref == PlayerEnginePreference.automatic && _needsMpv.contains(_key(args))) kind = PlaybackEngineKind.mpv;
    final other = _otherNext;
    _otherNext = false;
    final sameStream = _lastArgs != null && _key(_lastArgs!) == _key(args);
    if (!sameStream) {
      _switched = false;
      _switchedTo = null;
    }
    // A stream moved to the other engine stays there for its retries and rebuilds.
    kind = _switchedTo ?? kind;
    final current = sameStream ? activeKind ?? kind : kind;
    final otherKind = current == PlaybackEngineKind.mpv ? PlaybackEngineKind.system : PlaybackEngineKind.mpv;
    if (other && _canOpenOn(otherKind, args)) {
      kind = otherKind;
      _switched = true;
      _switchedTo = otherKind;
    }
    _lastArgs = args;
    await _openOn(kind, args, pref);
  }

  /// What the active engine was last asked to open (the boost hand-over reopens it on mpv).
  PlayerArgs? _lastArgs;
  bool _otherNext = false;

  /// The stream opened last was moved to the other engine once already (by the player or the system fallback).
  bool _switched = false;
  PlaybackEngineKind? _switchedTo;

  /// Whether [kind] can open [args]: mpv opens everything; the system engine needs a container it plays and no torrent.
  bool _canOpenOn(PlaybackEngineKind kind, PlayerArgs args) {
    if (kind == PlaybackEngineKind.mpv) return true;
    if (!_hasSystem) return false;
    return !((_ios && args.isMkv) || PlaybackEngineRouter.needsMpv(_key(args), ios: _ios) || args.waitsForPeers);
  }

  @override
  bool get canSwitchEngine {
    final args = _lastArgs;
    if (args == null || _switched || !_hasSystem || preference() != PlayerEnginePreference.automatic) return false;
    final other = identical(_active, _system) ? PlaybackEngineKind.mpv : PlaybackEngineKind.system;
    return _canOpenOn(other, args);
  }

  @override
  void useOtherEngineNext() => _otherNext = true;

  @override
  Future<void> rebuild() async {
    final old = _active;
    if (old == null) return;
    await _sub?.cancel();
    _sub = null;
    _active = null;
    if (identical(old, _mpv)) _mpv = null;
    if (identical(old, _system)) _system = null;
    await old.dispose();
    _surface.value++;
  }

  Future<void> _openOn(PlaybackEngineKind kind, PlayerArgs args, PlayerEnginePreference pref) async {
    _lastArgs = args;
    final engine = kind == PlaybackEngineKind.mpv ? _mpvEngine : _systemEngine;
    await _activate(engine);
    _systemReady = false;
    _fallbackArgs = kind == PlaybackEngineKind.system && pref == PlayerEnginePreference.automatic ? args : null;
    await engine.open(args);
    // The subtitle look is the engine's own to apply (mpv draws styled subtitles); a switch re-applies it.
    final style = _style;
    if (style != null) await engine.setSubtitleStyle(style);
    final timing = _timing;
    if (timing != null) await engine.setSubtitleTiming(delayMs: timing.delayMs, skew: timing.skew);
    final visible = _subtitleVisible;
    if (visible != null) await engine.setSubtitleVisible(visible);
  }

  PlayerArgs? _fallbackArgs;

  /// The system engine reported a duration or played since it was last opened: a later error is not an open failure.
  bool _systemReady = false;

  void _forward(PlayerState next) {
    final system = _system;
    final fallback = _fallbackArgs;
    if (identical(_active, system) && fallback != null) {
      if (next.duration > Duration.zero || next.playing) _systemReady = true;
      if (next.error != null && !_systemReady) {
        // The playback policy's engine switch: a permanent error other than 404/410 (the file is gone everywhere).
        final (kind, status) = PlaybackErrorText.classify(next.error!);
        final switches = PlaybackPolicy.decide(
              StreamFailure(kind: kind, status: status, phase: PlaybackPhase.starting, engineSwitchAvailable: true),
            ).action ==
            RecoveryAction.switchEngine;
        final go = switches &&
            PlaybackEngineRouter.fallsBackToMpv(
              preference: preference(),
              failedBeforeReady: true,
              networkError: PlaybackEngineRouter.isNetworkError(next.error) || PlaybackEngineRouter.isHostRefusal(next.error),
            );
        if (go && !_disposed && !_switched) {
          _fallbackArgs = null;
          _switched = true;
          _needsMpv.add(_key(fallback));
          unawaited(_openOn(PlaybackEngineKind.mpv, fallback, preference()));
          return;
        }
      }
    }
    _emit(next);
  }

  @override
  Future<void> play() async => _active?.play();

  @override
  Future<void> pause() async => _active?.pause();

  @override
  Future<void> playOrPause() async => _active?.playOrPause();

  @override
  Future<void> seek(Duration position) async => _active?.seek(position);

  @override
  Future<void> stop() async => _active?.stop();

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
    await _active?.setRate(rate);
  }

  @override
  Future<void> setVolume(double percent) async {
    _volume = percent;
    final active = _active;
    if (percent > 100 && active != null && !active.supportsVolumeBoost && _canHandOverForBoost) {
      await _handOverToMpv();
      return;
    }
    await active?.setVolume(percent);
  }

  /// AVPlayer and Media3 behind `video_player` give no way to amplify (their audio session and audio mix are the
  /// plugin's own), so a boost above 100% moves the stream to mpv, where the position carries over. Automatic only: a
  /// fixed engine choice stays.
  bool get _canHandOverForBoost =>
      _hasSystem && preference() == PlayerEnginePreference.automatic && identical(_active, _system) && _lastArgs != null;

  Future<void> _handOverToMpv() async {
    final args = _lastArgs!;
    final wasPlaying = _state.playing;
    final position = _state.position;
    _fallbackArgs = null;
    _needsMpv.add(_key(args));
    await _openOn(
      PlaybackEngineKind.mpv,
      PlayerArgs(
        url: args.url,
        headers: args.headers,
        title: args.title,
        subtitle: args.subtitle,
        subtitles: args.subtitles,
        start: position,
        maxBitrate: args.maxBitrate,
        reporter: args.reporter,
        waitsForPeers: args.waitsForPeers,
        isMkv: args.isMkv,
        styledSubtitles: args.styledSubtitles,
        originalUrl: args.originalUrl,
      ),
      preference(),
    );
    if (!wasPlaying) await _active?.pause();
  }

  /// True while a boost is possible: on mpv, or on the system engine in Automatic (the first boost moves the stream
  /// to mpv).
  @override
  bool get supportsVolumeBoost => (_active?.supportsVolumeBoost ?? true) || _canHandOverForBoost;

  @override
  Future<void> setSubtitleTiming({required int delayMs, required double skew}) async {
    _timing = (delayMs: delayMs, skew: skew);
    await _active?.setSubtitleTiming(delayMs: delayMs, skew: skew);
  }

  @override
  Future<void> setSubtitleStyle(SubtitleStyle style) async {
    _style = style;
    await _active?.setSubtitleStyle(style);
  }

  @override
  Future<void> setSubtitleVisible(bool visible) async {
    _subtitleVisible = visible;
    await _active?.setSubtitleVisible(visible);
  }

  @override
  bool get needsHeaderProxy => false;

  /// Automatic may start on either engine, so only "always mpv" can leave the cap to mpv.
  @override
  bool get capsHlsItself => preference() == PlayerEnginePreference.mpv || !_hasSystem;

  @override
  Future<void> addSubtitle(PlayerSubtitle subtitle) async => _active?.addSubtitle(subtitle);

  @override
  Future<void> selectTrack(PlayerTrack track) async => _active?.selectTrack(track);

  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) => ValueListenableBuilder<int>(
    valueListenable: _surface,
    builder: (context, _, _) => _active?.buildVideo(context, fit: fit) ?? const ColoredBox(color: Color(0xFF000000), child: SizedBox.expand()),
  );

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _sub?.cancel();
    await _mpv?.dispose();
    await _system?.dispose();
    _surface.dispose();
    await _states.close();
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../domain/media/media_models.dart';
import 'player_args.dart';
import 'player_engine.dart';
import 'player_settings.dart' show SubtitleStyle;
import 'stream_headers.dart';
import 'stream_sniffer.dart';

/// [PlayerEngine] on the platform's own player through `video_player`: AVPlayer on iOS (HDR and Dolby Vision, lower
/// battery, system AirPlay) and Media3 ExoPlayer on Android. It draws no subtitles itself: plain text ones go to our
/// overlay from parsed cues, and styled ASS/SSA streams are routed to mpv before they open (`PlaybackEngineRouter`).
class VideoPlayerEngine implements PlayerEngine {
  /// [prober] asks a host what an extensionless stream is (tests give their own).
  ///
  /// [allowBackground] says whether the sound may go on when the app is left (Android "Keep playing in the
  /// background"); the platform player otherwise pauses itself.
  VideoPlayerEngine({Future<StreamVerdict> Function(String url, Map<String, String> headers)? prober, bool Function()? allowBackground})
    : _prober = prober ?? StreamSniffer.probe,
      _allowBackground = allowBackground ?? (() => false);

  final bool Function() _allowBackground;

  final Future<StreamVerdict> Function(String url, Map<String, String> headers) _prober;

  VideoPlayerController? _controller;
  final controllerNotifier = ValueNotifier<VideoPlayerController?>(null);
  final _states = StreamController<PlayerState>.broadcast();
  PlayerState _state = const PlayerState();
  int _generation = 0;
  bool _ready = false;
  bool _disposed = false;
  double _rate = 1;

  /// Whether the current item reached ready (the hybrid engine falls back only before it did).
  bool get hasBeenReady => _ready;

  /// The last failure's text, for the network check.
  String? lastFailure;

  @override
  PlayerState get state => _state;

  @override
  Stream<PlayerState> get states => _states.stream;

  void _emit(PlayerState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  @override
  Future<void> open(PlayerArgs args) async {
    final generation = ++_generation;
    _ready = false;
    lastFailure = null;
    await _release();
    _emit(const PlayerState());
    final headers = StreamHeaders.normalise(args.headers);
    final lower = args.url.trimLeft().toLowerCase();
    final VideoPlayerController controller;
    VideoFormat? formatHint;
    if ((lower.startsWith('http://') || lower.startsWith('https://')) && StreamContainer.sniff(args.url) == StreamContainer.unknown) {
      // Nothing in the URL says HLS or MP4, and Media3 then guesses and fails on a playlist: ask the host first
      // (Android `ExoEngine.load`). A web page or a refusal fails here, with its reason, instead of in the decoder.
      final found = await _prober(args.url, headers);
      if (generation != _generation || _disposed) return;
      switch (found) {
        case StreamIsHtml():
          lastFailure = notAVideo;
          _emit(_state.copyWith(error: notAVideo));
          return;
        case StreamRefused(:final code):
          lastFailure = 'HTTP $code';
          _emit(_state.copyWith(error: lastFailure));
          return;
        case StreamIsContainer(container: StreamContainer.hls):
          formatHint = VideoFormat.hls;
        case StreamIsContainer(:final container):
          formatHint = container == StreamContainer.unknown ? null : VideoFormat.other;
        case StreamUnknown():
          break;
      }
    }
    final options = VideoPlayerOptions(mixWithOthers: false, allowBackgroundPlayback: _allowBackground());
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      controller = VideoPlayerController.networkUrl(Uri.parse(args.url), formatHint: formatHint, httpHeaders: headers, videoPlayerOptions: options);
    } else if (lower.startsWith('content://')) {
      controller = VideoPlayerController.contentUri(Uri.parse(args.url), videoPlayerOptions: options);
    } else {
      final path = lower.startsWith('file:') ? Uri.parse(args.url).toFilePath() : args.url;
      controller = VideoPlayerController.file(File(path), videoPlayerOptions: options);
    }
    _controller = controller;
    controllerNotifier.value = controller;
    controller.addListener(() => _onValue(controller, generation));
    try {
      await controller.initialize();
    } on Object catch (error) {
      if (generation != _generation) return;
      lastFailure = error.toString();
      _emit(_state.copyWith(error: lastFailure));
      return;
    }
    if (generation != _generation || _disposed) return;
    _ready = true;
    await controller.setPlaybackSpeed(_rate);
    if (args.start > Duration.zero) await controller.seekTo(args.start);
    await controller.play();
    await _refreshTracks(controller, generation);
    _onValue(controller, generation);
  }

  void _onValue(VideoPlayerController controller, int generation) {
    if (generation != _generation || _disposed) return;
    final v = controller.value;
    if (v.hasError) lastFailure = v.errorDescription;
    var buffered = Duration.zero;
    for (final range in v.buffered) {
      if (range.end > buffered) buffered = range.end;
    }
    _emit(_state.copyWith(
      position: v.position,
      duration: v.duration,
      buffered: buffered,
      playing: v.isPlaying,
      buffering: v.isBuffering,
      completed: v.isCompleted,
      error: v.hasError ? v.errorDescription : null,
    ));
  }

  Future<void> _refreshTracks(VideoPlayerController controller, int generation) async {
    try {
      if (!controller.isAudioTrackSupportAvailable()) return;
      final audio = await controller.getAudioTracks();
      if (generation != _generation) return;
      _emit(_state.copyWith(
        tracks: [
          for (final t in audio)
            PlayerTrack(id: t.id, kind: PlayerTrackKind.audio, title: t.label, language: t.language, codec: t.codec),
        ],
        audioId: audio.where((t) => t.isSelected).firstOrNull?.id,
      ));
    } on Object {
      // No track list: the stream plays its default audio.
    }
  }

  Future<void> _release() async {
    final old = _controller;
    _controller = null;
    controllerNotifier.value = null;
    if (old != null) {
      try {
        await old.dispose();
      } on Object {
        // Already gone.
      }
    }
  }

  @override
  Future<void> play() async => _controller?.play();

  @override
  Future<void> pause() async => _controller?.pause();

  @override
  Future<void> playOrPause() async {
    final c = _controller;
    if (c == null) return;
    c.value.isPlaying ? await c.pause() : await c.play();
  }

  @override
  Future<void> seek(Duration position) async {
    final c = _controller;
    if (c == null) return;
    final max = c.value.duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (max > Duration.zero && target > max) target = max;
    await c.seekTo(target);
  }

  @override
  Future<void> stop() async {
    _generation++;
    await _release();
    _emit(const PlayerState());
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate.clamp(0.25, 4.0);
    await _controller?.setPlaybackSpeed(_rate);
  }

  /// AVPlayer and ExoPlayer cap at the system level (iOS's boost taps the audio itself; not through this plugin).
  @override
  Future<void> setVolume(double percent) async => _controller?.setVolume((percent / 100).clamp(0.0, 1.0));

  @override
  bool get supportsVolumeBoost => false;

  @override
  bool get needsHeaderProxy => false;

  @override
  bool get capsHlsItself => false;

  @override
  Future<void> setSubtitleTiming({required int delayMs, required double skew}) async {}

  @override
  Future<void> setSubtitleStyle(SubtitleStyle style) async {}

  @override
  Future<void> setSubtitleVisible(bool visible) async {}

  /// Our overlay draws subtitle files from parsed cues; the engine takes none.
  @override
  Future<void> addSubtitle(PlayerSubtitle subtitle) async {}

  @override
  Future<void> selectTrack(PlayerTrack track) async {
    final c = _controller;
    if (c == null || track.kind != PlayerTrackKind.audio) return;
    try {
      await c.selectAudioTrack(track.id);
      _emit(_state.copyWith(audioId: track.id));
    } on Object {
      // The platform kept its track.
    }
  }

  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) => ValueListenableBuilder<VideoPlayerController?>(
    valueListenable: controllerNotifier,
    builder: (context, controller, _) {
      if (controller == null) return const ColoredBox(color: Color(0xFF000000), child: SizedBox.expand());
      return ColoredBox(
        color: const Color(0xFF000000),
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            if (!value.isInitialized || value.size.isEmpty) return const SizedBox.expand();
            return SizedBox.expand(
              child: FittedBox(
                fit: fit,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(width: value.size.width, height: value.size.height, child: VideoPlayer(controller)),
              ),
            );
          },
        ),
      );
    },
  );

  @override
  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    await _release();
    controllerNotifier.dispose();
    await _states.close();
  }
}

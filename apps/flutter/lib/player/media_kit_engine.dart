import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';

import 'player_args.dart';
import 'player_engine.dart';
import 'player_settings.dart' show SubtitleEdge, SubtitleStyle;
import 'stream_opener.dart';

/// [PlayerEngine] on media_kit (libmpv on iOS and Android). `MediaKit.ensureInitialized()` must have run at startup.
class MediaKitEngine implements PlayerEngine {
  /// [withVideo] false skips the video output (audio-only checks); the screen always uses the default.
  MediaKitEngine({this.opener = const StreamOpener(), bool withVideo = true})
      : player = mk.Player(configuration: playerConfiguration) {
    if (withVideo) _video = VideoController(player);
    _listen();
  }

  final StreamOpener opener;

  /// libass on, as on iOS (`MPVEngine`): mpv draws styled ASS/SSA and picture subtitles with their own look, and
  /// media_kit's plain `SubtitleView` stays off (our overlay draws plain text from `sub-text`). Android's libass can't
  /// read the system fonts, so it gets a bundled one (MKV files still bring their own through embedded fonts).
  static const playerConfiguration = mk.PlayerConfiguration(
    title: 'Yorin',
    logLevel: mk.MPVLogLevel.error,
    libass: true,
    libassAndroidFont: 'assets/fonts/Inter-Regular.ttf',
    libassAndroidFontName: 'Inter',
  );

  /// The media_kit player, exposed for engine-specific checks (integration tests); the screen never reaches it.
  final mk.Player player;

  VideoController? _video;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _states = StreamController<PlayerState>.broadcast();
  PlayerState _state = const PlayerState();
  List<mk.AudioTrack> _audio = const [];
  List<mk.SubtitleTrack> _subtitles = const [];

  /// Subtitle track ids mpv added for files we gave it (`addSubtitle`); mpv draws those itself.
  final _externalIds = <String>{};

  @override
  PlayerState get state => _state;

  @override
  Stream<PlayerState> get states => _states.stream;

  late final MpvTarget _target = _NativeTarget(player);

  void _listen() {
    final s = player.stream;
    _subscriptions.addAll([
      s.position.listen((v) => _emit(_state.copyWith(position: v))),
      s.duration.listen((v) => _emit(_state.copyWith(duration: v))),
      s.buffer.listen((v) => _emit(_state.copyWith(buffered: v))),
      s.playing.listen((v) => _emit(_state.copyWith(playing: v))),
      s.buffering.listen((v) => _emit(_state.copyWith(buffering: v))),
      s.completed.listen((v) => _emit(_state.copyWith(completed: v))),
      s.error.listen((v) => _emit(_state.copyWith(error: v))),
      s.tracks.listen(_tracksChanged),
      s.track.listen((t) => _emit(_state.copyWith(audioId: t.audio.id, subtitleId: t.subtitle.id))),
      s.subtitle.listen((lines) => _emit(_state.copyWith(subtitleText: lines.isEmpty ? '' : lines.first))),
    ]);
  }

  void _tracksChanged(mk.Tracks tracks) {
    // media_kit lists its 'auto' and 'no' pseudo-tracks first; only real tracks are shown.
    _audio = tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    _subtitles = tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    _emitTracks();
  }

  void _emitTracks() {
    _emit(_state.copyWith(tracks: [
      for (final t in _audio)
        PlayerTrack(id: t.id, kind: PlayerTrackKind.audio, title: t.title, language: t.language, codec: t.codec),
      for (final t in _subtitles)
        PlayerTrack(
          id: t.id,
          kind: PlayerTrackKind.subtitle,
          title: t.title,
          language: t.language == 'und' ? null : t.language,
          codec: t.codec,
          external: _externalIds.contains(t.id),
        ),
    ]));
  }

  void _emit(PlayerState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  @override
  Future<void> open(PlayerArgs args) async {
    // Emitted, not only stored: the screen must drop the previous stream's error and position.
    _emit(const PlayerState());
    _externalIds.clear();
    await _applyOptions();
    // A torrent's first bytes wait for the magnet and peers (the stream server holds the request up to 90 s), as iOS
    // `MPVEngine.load`; media_kit's own 5 s would fail it (and slow hosters) before the stream server reports.
    await _target.setProperty('network-timeout', args.waitsForPeers ? '100' : '20');
    // As iOS `MPVEngine.load`: no subtitle track and nothing drawn until the model picks one, so mpv's own automatic
    // pick (the file's default track) never shows over the viewer's choice.
    await _target.setProperty('sid', 'no');
    await _target.setProperty('sub-visibility', 'no');
    // hls-bitrate sticks to the player: a stream without a cap resets the previous stream's.
    if (args.maxBitrate != null || _bitrateCapped) {
      await _target.setProperty('hls-bitrate', args.maxBitrate?.toString() ?? 'max');
      _bitrateCapped = args.maxBitrate != null;
    }
    await opener.open(args, _target);
  }

  bool _optionsApplied = false;

  /// iOS `MPVEngine`'s options media_kit sets differently (its defaults: volume-max 130, network-timeout 5, smaller
  /// demuxer buffers). keep-open stays media_kit's `yes`: its `completed` event comes from `eof-reached`, which only
  /// keep-open reports.
  static const engineOptions = [
    ('volume-max', '200'),
    ('sub-auto', 'no'),
    ('embeddedfonts', 'yes'),
    ('demuxer-max-bytes', '${96 * 1024 * 1024}'),
    ('demuxer-max-back-bytes', '${32 * 1024 * 1024}'),
  ];

  Future<void> _applyOptions() async {
    if (_optionsApplied) return;
    _optionsApplied = true;
    for (final (name, value) in engineOptions) {
      try {
        await _target.setProperty(name, value);
      } on Object {
        // An option this mpv build lacks keeps its default.
      }
    }
  }

  bool _bitrateCapped = false;
  int _volumePercent = 100;

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> playOrPause() => player.playOrPause();

  @override
  Future<void> seek(Duration position) => player.seek(position < Duration.zero ? Duration.zero : position);

  @override
  Future<void> stop() => player.stop();

  @override
  Future<void> setRate(double rate) => player.setRate(rate.clamp(0.25, 4.0));

  @override
  Future<void> setVolume(double percent) async {
    _volumePercent = percent.clamp(0.0, 200.0).round();
    // volume-max 200 first, or mpv caps the boost at its default 130.
    await _applyOptions();
    await player.setVolume(_volumePercent.toDouble());
  }

  @override
  bool get supportsVolumeBoost => true;

  @override
  bool get needsHeaderProxy => false;

  @override
  bool get capsHlsItself => true;

  @override
  Future<void> setSubtitleTiming({required int delayMs, required double skew}) async {
    await _target.setProperty('sub-delay', (delayMs / 1000).toStringAsFixed(3));
    await _target.setProperty('sub-speed', skew.toStringAsFixed(5));
  }

  @override
  Future<void> setSubtitleVisible(bool visible) => _target.setProperty('sub-visibility', visible ? 'yes' : 'no');

  /// The style settings as mpv `sub-*` options (docs/flutter-rewrite.md section 4). Only plain text subtitles take
  /// them: ASS/SSA keeps its own styling.
  @override
  Future<void> setSubtitleStyle(SubtitleStyle style) async {
    final entries = subtitleStyleProperties(style);
    for (final (name, value) in entries) {
      await _target.setProperty(name, value);
    }
  }

  @override
  Future<void> addSubtitle(PlayerSubtitle subtitle) async {
    await _target.command(StreamOpener.subAdd(subtitle));
    // `sub-add ... select` makes the new track the selected one: its id marks it as ours.
    try {
      final id = await (_target as _NativeTarget).getProperty('sid');
      if (id.isNotEmpty && id != 'no' && id != 'auto') {
        _externalIds.add(id);
        _emitTracks();
      }
    } on Object {
      // No id to read: the track is listed as the stream's own.
    }
  }

  @override
  Future<void> selectTrack(PlayerTrack track) async {
    if (track == PlayerTrack.off) return player.setSubtitleTrack(mk.SubtitleTrack.no());
    switch (track.kind) {
      case PlayerTrackKind.audio:
        final match = _audio.where((t) => t.id == track.id).firstOrNull;
        if (match != null) await player.setAudioTrack(match);
      case PlayerTrackKind.subtitle:
        final match = _subtitles.where((t) => t.id == track.id).firstOrNull;
        if (match != null) await player.setSubtitleTrack(match);
    }
  }

  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) {
    final video = _video;
    if (video == null) return const SizedBox.expand();
    return Video(
      controller: video,
      fit: fit,
      fill: const Color(0xFF000000),
      controls: NoVideoControls,
      wakelock: false,
      // Plain subtitles are drawn by our overlay; libass draws the styled ones into the video.
      subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false),
    );
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _states.close();
    await player.dispose();
  }
}

/// Forwards the opener's calls to media_kit's native player.
class _NativeTarget implements MpvTarget {
  _NativeTarget(this.player);

  final mk.Player player;

  mk.NativePlayer get _native {
    final platform = player.platform;
    if (platform is! mk.NativePlayer) throw StateError('media_kit has no native player on this platform');
    return platform;
  }

  @override
  Future<void> setProperty(String name, String value) => _native.setProperty(name, value);

  @override
  Future<void> command(List<String> args) => _native.command(args);

  @override
  Future<void> openMedia(mk.Media media) => player.open(media);

  Future<String> getProperty(String name) => _native.getProperty(name);
}

String _argb(int value) => '#${value.toRadixString(16).padLeft(8, '0').toUpperCase()}';

/// mpv `sub-*` properties for a [SubtitleStyle]. mpv's font size is in pixels at a 720 px tall window, so the style's
/// points are scaled to keep the same look; the bottom margin follows `sub-pos` (100 is the very bottom).
List<(String, String)> subtitleStyleProperties(SubtitleStyle style) {
  final colour = style.color.color;
  final argb = colour.toARGB32();
  return [
    ('sub-font-size', (style.size * 2.4).round().toString()),
    ('sub-bold', style.weight.code >= 3 ? 'yes' : 'no'),
    ('sub-color', _argb(argb)),
    ('sub-back-color', _argb((((style.backgroundOpacity * 255).round()) << 24) & 0xFF000000)),
    ('sub-border-style', style.backgroundOpacity > 0 ? 'background-box' : 'outline-and-shadow'),
    ('sub-border-size', switch (style.edge) {
      SubtitleEdge.none => '0',
      SubtitleEdge.soft => '1.5',
      SubtitleEdge.outline => '3',
      SubtitleEdge.shadow => '0.8',
    }),
    ('sub-shadow-offset', style.edge == SubtitleEdge.shadow ? '3' : '0'),
    ('sub-pos', (100 - style.verticalOffset * 100).round().clamp(60, 100).toString()),
  ];
}

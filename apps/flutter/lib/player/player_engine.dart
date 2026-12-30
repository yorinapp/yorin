import 'package:flutter/widgets.dart';

import 'player_args.dart';
import 'player_settings.dart' show SubtitleStyle;
import '../l10n/l10n.dart';

/// A playback engine behind one API, so the screen does not know which one plays (media_kit today; AVPlayer for
/// PiP/AirPlay and ExoPlayer on weak TV boxes later, docs/flutter-rewrite.md section 4).
abstract interface class PlayerEngine {
  /// The latest state; [states] emits every change.
  PlayerState get state;

  Stream<PlayerState> get states;

  /// Opens [args] through the engine's `StreamOpener`, with the stream's headers. Plays when opened. Emits
  /// `const PlayerState()` (that very instance) first: the model drops every state before it as the previous stream's.
  Future<void> open(PlayerArgs args);

  Future<void> play();

  Future<void> pause();

  Future<void> playOrPause();

  Future<void> seek(Duration position);

  /// Adds an external subtitle file; it is fetched with the open stream's headers.
  Future<void> addSubtitle(PlayerSubtitle subtitle);

  /// Selects an audio or subtitle track from [PlayerState.tracks]; [PlayerTrack.off] turns subtitles off.
  Future<void> selectTrack(PlayerTrack track);

  /// Stops playback and unloads the file (the engine stays usable: `open` again).
  Future<void> stop();

  /// Playback speed, 0.25 ... 4.
  Future<void> setRate(double rate);

  /// The engine's volume in percent: 100 is the system level, up to 200 for the boost (where [supportsVolumeBoost]).
  Future<void> setVolume(double percent);

  /// Whether [setVolume] can go past 100.
  bool get supportsVolumeBoost;

  /// Delay and speed for the subtitles the engine draws itself (ASS/SSA, embedded tracks): a cue at time `t` shows at
  /// `t x skew + delay`.
  Future<void> setSubtitleTiming({required int delayMs, required double skew});

  /// The style for the subtitles the engine draws itself.
  Future<void> setSubtitleStyle(SubtitleStyle style);

  /// Turns the engine's own subtitle drawing on or off without changing the selected track.
  Future<void> setSubtitleVisible(bool visible);

  /// Whether the engine needs the loopback header proxy for streams with headers (AVPlayer, ExoPlayer for key
  /// requests); media_kit sends the headers itself, so it does not.
  bool get needsHeaderProxy;

  /// Whether the engine caps an HLS stream's variant itself from [PlayerArgs.maxBitrate] (mpv's `hls-bitrate`).
  /// AVPlayer and ExoPlayer behind `video_player` have no such call, so the stream's master playlist goes through
  /// the loopback proxy, which drops the variants over the cap.
  bool get capsHlsItself;

  /// The video surface. The screen draws its own controls above it.
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain});

  Future<void> dispose();
}

/// An engine that can recover a stream the way the playback policy asks (`PlaybackPolicy.decide`): open it on the other
/// engine, or on a fresh engine instance. The hybrid engine is one; a plain engine (tests) is not, and the player then
/// only retries and fails over.
abstract interface class RecoverableEngine {
  /// Whether the stream opened last could open on the other engine (AVPlayer/Media3 vs mpv) and hasn't yet.
  bool get canSwitchEngine;

  /// The next `open` goes to the other engine.
  void useOtherEngineNext();

  /// Throws the active engine instance away; the next `open` builds a new one.
  Future<void> rebuild();
}

enum PlayerTrackKind { audio, subtitle }

/// An audio or subtitle track the engine reports.
@immutable
class PlayerTrack {
  const PlayerTrack({
    required this.id,
    required this.kind,
    this.title,
    this.language,
    this.codec,
    this.external = false,
  });

  /// Subtitles off.
  static const off = PlayerTrack(id: 'no', kind: PlayerTrackKind.subtitle, title: 'Off');

  final String id;
  final PlayerTrackKind kind;
  final String? title;
  final String? language;

  /// The engine's codec name (mpv's `track-list/N/codec`: `ass`, `subrip`, `webvtt`, `hdmv_pgs_subtitle`), when known.
  final String? codec;

  /// A file added with `addSubtitle`, not a track of the stream itself.
  final bool external;

  /// Codecs the engine draws itself (iOS `MPVTrack.engineCodecs`): styled ASS/SSA and picture subtitles.
  static const engineCodecs = {
    'ass',
    'ssa',
    'hdmv_pgs_subtitle',
    'dvd_subtitle',
    'dvb_subtitle',
    'xsub',
    'dvb_teletext',
    'arib_caption',
  };

  /// Subtitles the engine draws with their own styling (iOS `MPVTrack.drawnByEngine`): external files we handed it
  /// (only styled ones are) and styled or picture tracks. Plain text tracks go to our overlay through
  /// [PlayerState.subtitleText], in the viewer's subtitle style.
  bool get drawnByEngine => external || engineCodecs.contains(codec?.toLowerCase());

  /// "English", "ja", or "Track 2".
  String get label => title ?? language ?? currentL10n().mediaTrackNumber(id);

  @override
  bool operator ==(Object other) => other is PlayerTrack && other.id == id && other.kind == kind;

  @override
  int get hashCode => Object.hash(id, kind);
}

/// Everything the controls show, in one value.
@immutable
class PlayerState {
  const PlayerState({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.playing = false,
    this.buffering = false,
    this.completed = false,
    this.error,
    this.tracks = const [],
    this.audioId,
    this.subtitleId,
    this.subtitleText,
  });

  final Duration position;
  final Duration duration;

  /// How far ahead the engine has data.
  final Duration buffered;
  final bool playing;
  final bool buffering;
  final bool completed;

  /// The last playback error (a 403, an unplayable file), or null.
  final String? error;
  final List<PlayerTrack> tracks;

  /// The selected audio track's id, or null before one is.
  final String? audioId;

  /// The selected subtitle track's id: null or `no` when the engine draws none.
  final String? subtitleId;

  /// The selected subtitle track's text on screen now (mpv's `sub-text`, empty between lines), for tracks the overlay
  /// draws; null before the engine reported any.
  final String? subtitleText;

  PlayerState copyWith({
    Duration? position,
    Duration? duration,
    Duration? buffered,
    bool? playing,
    bool? buffering,
    bool? completed,
    String? error,
    List<PlayerTrack>? tracks,
    String? audioId,
    String? subtitleId,
    String? subtitleText,
  }) =>
      PlayerState(
        position: position ?? this.position,
        duration: duration ?? this.duration,
        buffered: buffered ?? this.buffered,
        playing: playing ?? this.playing,
        buffering: buffering ?? this.buffering,
        completed: completed ?? this.completed,
        error: error ?? this.error,
        tracks: tracks ?? this.tracks,
        audioId: audioId ?? this.audioId,
        subtitleId: subtitleId ?? this.subtitleId,
        subtitleText: subtitleText ?? this.subtitleText,
      );
}

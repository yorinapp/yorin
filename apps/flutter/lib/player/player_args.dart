/// What the player opens: one stream with the headers its host needs.
///
/// Passed to `Routes.player` as the route's `extra`.
class PlayerArgs {
  const PlayerArgs({
    required this.url,
    this.headers = const {},
    this.title = '',
    this.subtitle,
    this.subtitles = const [],
    this.start = Duration.zero,
    this.maxBitrate,
    this.reporter,
    this.waitsForPeers = false,
    this.isMkv = false,
    this.styledSubtitles = false,
    this.originalUrl,
  });

  /// The playlist or file: `https://…/master.m3u8`, an MP4, an MKV, or a local path.
  final String url;

  /// The source's request headers, as given. `StreamHeaders.normalise` cleans them before use.
  final Map<String, String> headers;

  /// The top bar's first line (the show).
  final String title;

  /// The top bar's second line (the episode), when there is one.
  final String? subtitle;

  /// External subtitle files, added after the stream opens.
  final List<PlayerSubtitle> subtitles;

  /// Where playback starts (resume position).
  final Duration start;

  /// For an HLS master playlist: the highest bandwidth (bits per second) the engine may pick (mpv `hls-bitrate`);
  /// null adapts freely.
  final int? maxBitrate;

  /// A torrent on the loopback stream server: its first bytes wait for the magnet and peers, so the engine waits
  /// longer before giving up (iOS `PlaybackItem.waitsForPeers`).
  final bool waitsForPeers;

  /// The stream is an MKV (the engine router sends it to mpv on iOS, iOS `PlaybackItem.container == .mkv`).
  final bool isMkv;

  /// A subtitle of the stream is ASS/SSA: only mpv keeps its styling (iOS `PlaybackItem.styledSubtitles`).
  final bool styledSubtitles;

  /// The stream's own URL when [url] is its loopback-proxied copy; the router looks at this one's extension.
  final String? originalUrl;

  /// Told how playback goes (a media server's "now playing"): playing and progress while it runs, paused, stopped on
  /// close, watched at the threshold. Null for plain URLs.
  final PlayerProgressReporter? reporter;

  @override
  String toString() => 'PlayerArgs($url, ${headers.keys.toList()}, start: $start)';
}

/// What a server that tracks playback hears (Jellyfin's `Sessions/Playing`, `Progress`, `Stopped`). Best effort: an
/// implementation drops its own failures.
abstract interface class PlayerProgressReporter {
  /// Playing (first call) or progress; [paused] on a pause.
  void progress(int positionMs, {required bool paused});

  /// The player closed.
  void stopped(int positionMs);

  /// The watched line was crossed.
  void watched();
}

/// An external subtitle file (`.vtt`, `.srt`, `.ass`).
class PlayerSubtitle {
  const PlayerSubtitle({required this.url, this.title, this.language, this.selected = false});

  final String url;
  final String? title;

  /// BCP-47 or ISO 639 code, when the source gives one.
  final String? language;

  /// Selected when added; otherwise mpv's `auto` picks.
  final bool selected;
}

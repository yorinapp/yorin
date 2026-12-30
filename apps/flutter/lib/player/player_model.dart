/// The player's state and actions (iOS `PlayerModel`): streams and failover, transport, tracks, skips, resume,
/// progress and up next. Engine-agnostic: the media_kit engine is the live one and tests drive a fake. The screens
/// listen to it; the fast-changing position lives in [PlayerClock] so only the seek bar and the subtitles follow it
/// at engine rate while everything else follows the once-a-second [positionMs].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../data/db/repositories/media_repository.dart' show MediaProgress;
import '../domain/media/media.dart';
import '../features/media_providers/core/torrent_models.dart' show TorrentSpace;
import '../features/media_providers/torrent/torrent_engine.dart' show TorrentPhase, TorrentStreamStatus;
import '../features/reader/progress_throttle.dart';
import '../data/translation/player_translation_host.dart';
import '../data/translation/subtitle_translation.dart';
import '../data/translation/translation_engines.dart';
import '../domain/translation/languages.dart';
import '../domain/translation/segments.dart';
import 'hls_subtitles.dart';
import 'loopback_proxy.dart';
import 'player_args.dart';
import 'player_engine.dart';
import 'player_logic.dart';
import 'player_offers.dart';
import 'player_platform.dart';
import 'stream_headers.dart' show StreamUserAgent;
import 'player_settings.dart';
import 'playback_session.dart';
import '../l10n/l10n.dart';

part 'player_model_p2p.dart';
part 'player_model_progress.dart';
part 'player_model_streams.dart';
part 'player_model_subtitles.dart';
part 'player_model_translation.dart';

/// Where playback stands.
enum PlayerPhase {
  /// Asking the source for streams.
  resolving,

  /// A stream is opening.
  loading,
  playing,
  paused,

  /// The episode finished and nothing plays next (or up next was cancelled).
  ended,

  /// Nothing ever played: the dead-end card.
  failed,
}

/// The panels the player opens over the video.
enum PlayerSheet {
  speed('Speed'),
  quality('Quality'),
  sources('Sources'),
  audioSubtitles('Audio & Subtitles'),
  episodes('Episodes'),
  settings('Player settings'),
  subtitleStyle('Subtitle style'),
  onlineSubtitles('Online subtitles'),
  sleepTimer('Sleep timer');

  const PlayerSheet(this.englishTitle);
  final String englishTitle;

  String get title => switch (this) {
        speed => currentL10n().mediaSpeed,
        quality => currentL10n().mediaQuality,
        sources => currentL10n().mediaSources,
        audioSubtitles => currentL10n().mediaAudioAndSubtitles,
        episodes => currentL10n().mediaEpisodes,
        settings => currentL10n().mediaPlayerSettings,
        subtitleStyle => currentL10n().mediaSubtitleStyle,
        onlineSubtitles => currentL10n().mediaOnlineSubtitles,
        sleepTimer => currentL10n().mediaSleepTimer,
      };
}

/// The fast-changing playback position, apart from the model.
class PlayerClock extends ChangeNotifier {
  int positionMs = 0;
  int bufferedMs = 0;
  int durationMs = 0;

  void update({int? position, int? buffered, int? duration}) {
    final changed =
        (position != null && position != positionMs) ||
        (buffered != null && buffered != bufferedMs) ||
        (duration != null && duration != durationMs);
    positionMs = position ?? positionMs;
    bufferedMs = buffered ?? bufferedMs;
    durationMs = duration ?? durationMs;
    if (changed) notifyListeners();
  }
}

/// "Stream on cellular?" for an episode, with where it was going to start.
class CellularPrompt {
  const CellularPrompt({required this.episode, this.startMs});

  final PlayerEpisode episode;
  final int? startMs;
}

/// Players that open a plain stream URL, for containers some engines can't play. Only streams without request
/// headers can be handed over: the URL schemes carry no headers.
enum ExternalPlayer {
  vlc('VLC'),
  infuse('Infuse'),
  outplayer('Outplayer');

  const ExternalPlayer(this.title);
  final String title;

  Uri? url(String stream) {
    final encoded = Uri.encodeComponent(stream);
    return switch (this) {
      ExternalPlayer.vlc => Uri.tryParse('vlc-x-callback://x-callback-url/stream?url=$encoded'),
      ExternalPlayer.infuse => Uri.tryParse('infuse://x-callback-url/play?url=$encoded'),
      ExternalPlayer.outplayer => Uri.tryParse('outplayer://$stream'),
    };
  }

  static bool canHandOver(MediaStream stream) =>
      stream.headers.isEmpty && (Uri.tryParse(stream.url)?.scheme.startsWith('http') ?? false);
}

/// Everything the player model reads from outside: injected so tests run without a network or a device.
class PlayerDeps {
  PlayerDeps({
    MediaHttp? http,
    MirrorHealth? mirrorHealth,
    this.fetch,
    this.skipTimes,
    this.onlineSubtitleSearch,
    this.proxyUrl,
    this.writeTemp,
    this.offers,
    this.translation,
    DateTime Function()? now,
  }) : http = http ?? DioMediaHttp(),
       mirrorHealth = mirrorHealth ?? MirrorHealth.shared,
       now = now ?? DateTime.now;

  final MediaHttp http;
  final MirrorHealth mirrorHealth;

  /// Fetches subtitles and playlists with the stream's headers; null uses [http] (and files from disk).
  final Future<List<int>> Function(String url, Map<String, String> headers)? fetch;

  /// AniSkip: MAL id, episode number, duration in ms.
  final Future<List<SkipSegment>> Function(int malId, int episode, int durationMs)? skipTimes;

  /// Every subtitle add-on by IMDb id, season and episode; null asks OpenSubtitles v3 only.
  final Future<List<SubtitleRef>> Function(String imdb, int? season, int? episode)? onlineSubtitleSearch;

  /// Maps a stream URL with headers to the loopback proxy; null uses [LoopbackProxy.shared].
  final Future<Uri> Function(Uri url, Map<String, String> headers, {int? maxBitrate})? proxyUrl;

  /// Writes a subtitle file the engine draws itself (ASS/SSA) and returns its path; null uses the temp folder.
  final Future<String> Function(String name, List<int> bytes)? writeTemp;

  /// Listed torrents and TorBox streams, started when they play; null plays plain streams only.
  final PlayerOffers? offers;

  /// Translates subtitle tracks; null hides "Translate…".
  final PlayerTranslationHost? translation;
  final DateTime Function() now;
}

/// The player's state and actions.
class PlayerModel extends ChangeNotifier {
  PlayerModel({
    required this.session,
    required this.engine,
    required this.settings,
    required this.platform,
    PlayerDeps? deps,
    TitleTrackMemory? trackMemory,
    StreamMemory? streamMemory,
    this.autoTimers = true,
  }) : deps = deps ?? PlayerDeps(),
       trackMemory =
           trackMemory ??
           TitleTrackMemory(read: () => settings.titleTracksJson, write: (json) => settings.titleTracksJson = json),
       streamMemory =
           streamMemory ??
           StreamMemory(
             read: () => settings.streamMemoryRaw,
             write: (raw) => settings.streamMemoryRaw = raw,
             readTraits: () => settings.streamTraitMemoryRaw,
             writeTraits: (raw) => settings.streamTraitMemoryRaw = raw,
           ),
       episodes = List.of(session.episodes),
       episode = session.startEpisode ?? PlayerEpisode(id: 0, number: 1, title: session.title),
       fit = settings.fit {
    _stateSub = engine.states.listen(_onEngineState);
  }

  // MARK: Inputs

  /// Replaced only by "Switch source for this show" (the same episodes, re-mapped to another source).
  PlaybackSession session;
  final PlayerEngine engine;
  final PlayerSettings settings;
  final PlayerPlatform platform;
  final PlayerDeps deps;
  final TitleTrackMemory trackMemory;
  final StreamMemory streamMemory;

  /// Timers (watchdog, up next countdown, auto-hide) run on their own; tests turn them off and call the tick methods
  /// themselves.
  bool autoTimers;
  double watchdogSeconds = 20;

  /// Buffering this long after playback started counts as a failure (a stall).
  double stallSeconds = 20;

  /// A stream lookup that takes longer fails (and the fallback is asked).
  double resolveSeconds = 45;

  // MARK: State

  final PlayerClock clock = PlayerClock();
  List<PlayerEpisode> episodes;
  PlayerEpisode episode;
  PlayerPhase phase = PlayerPhase.resolving;

  /// The dead-end card's reason, while [phase] is failed.
  String? failureMessage;

  /// The failure behind [failureMessage] as the engine reported it, and how many streams were tried (Android
  /// `DeadEnd(message, triedCount)`): the card puts the first in words and the second in a line.
  String? failureRaw;

  /// The bitrate cap the current stream was opened with (null: none).
  int? openedCap;
  int failureTried = 0;
  bool isPlaying = false;
  bool isBuffering = false;

  /// Playback is wanted (autoplay or the viewer's Play); false once they paused. The spinner only shows while this is
  /// set, and a stream that finishes opening only starts when it is.
  bool playRequested = true;

  /// Once a second.
  int positionMs = 0;
  int durationMs = 0;

  List<RankedStream> streams = [];
  MediaStream? activeStream;
  Set<String> triedStreams = {};

  /// Something played this episode, so a failure no longer ends in the dead-end card.
  bool everPlayed = false;
  bool streamStarted = false;

  /// The player asks its view to close (the locked source couldn't play).
  bool closeRequested = false;

  List<PlayerQuality> qualities = [];
  PlayerQuality quality = PlayerQuality.auto;
  List<PlayerAudioOption> audioOptions = [];
  String? selectedAudioId;
  List<SubtitleRef> subtitleTracks = [];
  SubtitleRef? selectedSubtitle;

  /// The cues our overlay draws; null when nothing is selected or the engine draws the track itself.
  CueIndex? cues;

  /// Lines of a plain embedded track as the engine shows them, made into cues for the overlay.
  final legible = LegibleCueCollector();

  /// The active HLS stream's subtitle renditions, read from its master playlist (see [HlsSubtitles]).
  List<SubtitleRef> hlsSubtitles = [];
  int subtitleDelayMs = 0;

  /// From two-tap sync: cue time x skew + delay.
  double subtitleSkew = 1;
  SubtitleSyncSession syncSession = SubtitleSyncSession();
  List<SubtitleRef> onlineSubtitles = [];
  OnlineSubtitlesState onlineState = OnlineSubtitlesState.idle;

  /// Files loaded with "Load file..." for this episode, kept while the player is open.
  List<SubtitleRef> customSubtitles = [];

  /// Online results in every language instead of the subtitle languages only.
  bool showAllSubtitleLanguages = false;

  /// The running or last subtitle translation ("Translate…" in the subtitle menu).
  final subtitleTranslation = SubtitleTranslationState();

  /// 1 ... 2, above the system volume.
  double volumeBoost = 1;
  SleepTimer? sleepTimer;

  /// The "Skipped intro - Undo" toast after an automatic skip.
  SkipUndo? skipUndo;

  /// "A couldn't play E5 · Playing from B instead" for a few seconds after failover moved to another source.
  SourceFailover? failover;
  Timer? failoverTimer;

  /// Waiting for "Stream on cellular?" to be answered.
  CellularPrompt? cellularPrompt;

  /// The wide layout's episode panel beside the video.
  bool sidePanelVisible = true;

  /// Full screen is on (the window is landscape, or the video fills the window).
  bool fullScreen = false;

  List<SkipSegment> skips = [];
  SkipSegment? skipPill;
  PlayerEpisode? nextEpisode;
  bool showNextPill = false;

  /// Seconds left on the "Up next" card, null when it is not showing.
  int? upNextCountdown;

  /// The position an automatic resume jumped to, while the "Resumed at ... - Start over" pill shows.
  int? resumedAtMs;

  double rate = 1;
  VideoFit fit;
  double zoom = 1;
  bool locked = false;
  bool controlsVisible = true;
  bool scrubbing = false;
  PlayerSheet? activeSheet;
  String? toast;

  /// More streams are still being looked for (the Sources panel says so).
  bool searchingMore = false;

  /// The source being switched to ("Switch source for this show").
  String? switchingSource;

  /// A listed torrent waiting for the one-time explanation to be accepted.
  TorrentConsent? torrentConsent;

  /// The listed offer the active stream was started from (its Sources row shows as playing).
  String? activeOfferUrl;

  /// The torrent playing or opening, polled while it is the active stream (the loading line under the spinner).
  TorrentStreamStatus? torrentStatus;
  Timer? torrentStatusTimer;

  /// A failover notice on screen ("P2P failed: … · trying X…"): plain flashes don't cover it until it has shown
  /// [noticeSeconds] and the next stream started (or the dead end shows).
  DateTime? heldNotice;

  /// P2P gave up this episode: failover doesn't start other P2P torrents on its own; they stay in Sources to pick.
  bool p2pFailed = false;

  /// This episode's P2P torrents started and retried ([P2PRetryRule]).
  P2PAttempts p2pAttempts = P2PAttempts();

  /// What the last stream that played was: the next episode prefers the same ([SameSourceRule]).
  StreamTrait? lastPlayedTrait;

  /// The trait this episode's ranking follows: the last episode's, or the title's remembered one when Continue with
  /// last source started the player on that provider.
  StreamTrait? carriedTrait;

  /// The start deadline the watchdog was last given (tests read it with the timers off): for a web stream how long it
  /// may go without buffer growth, for a torrent the whole start.
  double lastStartDeadline = 0;

  /// The hard cap the start watchdog was last given, in ms (`PlaybackPolicy.startCap`); 0 for a torrent.
  int lastStartCapMs = 0;

  /// What the active stream's recovery has used (retries, engine switch, link refresh, plain User-Agent, stalls).
  StreamRecovery recovery = StreamRecovery();

  /// Local or torrent files already tried on the other engine (once each).
  final Set<String> localEngineSwitched = {};

  /// The next load is a recovery of the active stream: [recovery] carries over.
  bool recoveringLoad = false;

  /// The start watchdog's clock: when the load began and when the buffer last grew (ms since epoch, `deps.now`).
  int loadStartedAtMs = 0;
  int lastGrowthAtMs = 0;
  int lastBufferedMs = 0;

  /// Streams the fallback lookup added (the add-ons', for an anime source): failover reads them as add-on streams.
  final Set<String> fallbackUrls = {};

  // MARK: Bookkeeping

  StreamSubscription<PlayerState>? _stateSub;
  PlayerState _last = const PlayerState();

  /// Set by a load until the engine emits its reset (`PlayerEngine.open` emits `const PlayerState()` first): the
  /// previous stream's late states (position ticks, playing) are not the new stream's and must not start it.
  bool _awaitingEngineReset = false;
  bool _disposed = false;
  bool closed = false;
  int loadToken = 0;
  int pendingStartMs = 0;
  bool resumeVerified = true;
  bool announceResume = false;
  final Set<int> firedSkipStarts = {};
  bool watchedFired = false;
  ProgressWriteThrottle throttle = ProgressWriteThrottle(interval: const Duration(seconds: 10));
  int lastGoodMs = 0;
  DateTime lastGoodAt = DateTime.now();
  bool userSeeked = false;
  int watchedSinceWriteMs = 0;
  int lastTickMs = 0;
  Future<void> lastWrite = Future.value();
  Timer? watchdogTimer;
  Timer? stallTimer;
  Timer? recoveryTimer;
  Timer? upNextTimer;
  Timer? hideTimer;
  Timer? toastTimer;
  Timer? resumePillTimer;
  Timer? sleepTimerTick;
  Timer? skipUndoTimer;

  /// The once-per-load fallback lookup has been asked (or is running).
  bool fallbackAsked = false;
  Future<void>? addonFuture;
  StreamKind? kindOverride;

  /// "Dub not available for this episode, playing Sub", shown once the stream it was about is picked.
  String? kindNotice;
  String? lastFailure;

  /// Whether [lastFailure] was a torrent's ("P2P failed: …").
  bool lastFailureWasP2P = false;

  /// The viewer picked a subtitle track this episode, so automatic picks leave it alone.
  bool subtitleUserChosen = false;

  /// The selected track is drawn by the engine (ASS/SSA with libass, embedded tracks), not by the overlay.
  bool subtitleOnEngine = false;
  bool audioApplied = false;

  /// Subtitle track ids the engine added for files we handed it (ASS/SSA): not listed as embedded tracks.
  final Set<String> externalTrackIds = {};
  bool cellularAllowed = false;

  /// The last network check said the connection is cellular or otherwise expensive.
  bool lastCellular = false;
  bool prefetchFired = false;
  final Map<int, List<MediaStream>> prefetched = {};
  int reportedDurationMs = 0;
  final Map<String, int> earlyEndReloads = {};
  bool _engineReady = false;
  bool _hadError = false;

  // MARK: Derived

  bool get isDeadEnd => phase == PlayerPhase.failed;

  /// The centre button's spinner: only while playback is wanted and the stream is opening or buffering.
  bool get showsSpinner => PlayButtonLogic.showsSpinner(
    playRequested: playRequested,
    opening: phase == PlayerPhase.resolving || phase == PlayerPhase.loading,
    buffering: isBuffering,
    finished: phase == PlayerPhase.ended || isDeadEnd,
  );

  /// A previous episode exists in watching order.
  PlayerEpisode? get previousEpisode {
    if (!session.showsEpisodes) return null;
    final previous = NextEpisodeRule.previous('${episode.id}', [for (final e in episodes) e.candidate]);
    if (previous == null) return null;
    return episodes.where((e) => '${e.id}' == previous.id).firstOrNull;
  }

  bool get hasNext => nextEpisode != null;

  int get enginePositionMs => engine.state.position.inMilliseconds;

  /// Notifies unless the model is gone (late timers and futures).
  void changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    deps.translation?.release();
    _stateSub?.cancel();
    clock.dispose();
    _cancelTimers();
    super.dispose();
  }

  void _cancelTimers() {
    for (final t in [
      watchdogTimer,
      stallTimer,
      recoveryTimer,
      upNextTimer,
      hideTimer,
      toastTimer,
      resumePillTimer,
      sleepTimerTick,
      skipUndoTimer,
      failoverTimer,
      torrentStatusTimer,
    ]) {
      t?.cancel();
    }
  }

  // MARK: Starting

  /// Resolves and plays the start episode.
  Future<void> start() async {
    // Continue with last source: the kind and quality the title last played on that provider.
    final locked = session.lockedSource;
    final trait = streamMemory.trait(session.mediaId);
    if (locked != null && trait != null && StreamProvider.matches(trait.provider, locked)) carriedTrait = trait;
    await play(episode, startMs: session.startPositionMs);
  }

  // MARK: Transport

  void togglePlay() {
    if (phase == PlayerPhase.ended) {
      playRequested = true;
      // mpv closes the file at its end: seeking an empty player does nothing, so the stream opens again from the top.
      final stream = activeStream;
      if (stream != null) {
        cancelUpNext();
        unawaited(load(stream, atMs: 0));
        return;
      }
      seek(0);
      unawaited(engine.play());
      return;
    }
    if (isPlaying || (playRequested && !isDeadEnd && phase != PlayerPhase.paused)) {
      pause();
    } else {
      resume();
    }
  }

  /// Play, from the button or the lock screen.
  void resume() {
    cancelUpNext();
    playRequested = true;
    unawaited(engine.play());
    if (phase == PlayerPhase.paused && !streamStarted) {
      // Opened while paused: the stream starts now, so the watchdog guards it again.
      startWatchdog(loadToken);
    }
    scheduleHide();
    changed();
  }

  void pause() {
    playRequested = false;
    unawaited(engine.pause());
    persistProgress(force: true);
    showControls();
    changed();
  }

  /// A seek the user asked for: the jump guard lets it through, and progress is written.
  void seek(int targetMs) {
    final clamped = clampPosition(targetMs);
    userSeeked = true;
    unawaited(engine.seek(Duration(milliseconds: clamped)));
    clock.update(position: clamped);
    positionMs = clamped;
    lastTickMs = clamped;
    if (phase == PlayerPhase.ended && clamped < durationMs - 1000) {
      phase = isPlaying ? PlayerPhase.playing : PlayerPhase.paused;
    }
    cancelUpNext();
    persistProgress(force: true);
    evaluatePosition(clamped);
    changed();
  }

  void seekBy(int deltaMs) => seek(enginePositionMs + deltaMs);

  int clampPosition(int target) {
    final upper = durationMs > 0 ? durationMs - 500 : 1 << 62;
    return target.clamp(0, upper < 0 ? 0 : upper);
  }

  void setRate(double value) {
    rate = value.clamp(0.25, 4.0);
    unawaited(engine.setRate(rate));
    changed();
  }

  void cycleFit() {
    fit = fit.next;
    settings.fit = fit;
    zoom = 1;
    flash(fit.title);
    changed();
  }

  void toggleLock() {
    locked = !locked;
    activeSheet = null;
    if (locked) {
      controlsVisible = false;
    } else {
      showControls();
    }
    changed();
  }

  void openSheet(PlayerSheet sheet) {
    activeSheet = sheet;
    hideTimer?.cancel();
    changed();
  }

  void closeSheet() {
    activeSheet = null;
    scheduleHide();
    changed();
  }

  /// Writes progress, stops the engine and tells the presenter.
  void close() {
    if (closed) return;
    closed = true;
    persistProgress(force: true);
    _cancelTimers();
    session.callbacks.onEpisodeLeft?.call(episode, watchedFired);
    session.callbacks.onPlayback?.call(PlaybackEvent.close, episode, enginePositionMs, durationMs);
    unawaited(engine.stop());
    // Torrents end with the player: removed with their data, nothing seeded afterwards.
    deps.offers?.playerClosed();
    session.callbacks.onClose?.call();
  }

  // MARK: Controls visibility

  void toggleControls() => controlsVisible ? hideControls() : showControls();

  void showControls() {
    if (locked) return;
    controlsVisible = true;
    scheduleHide();
    changed();
  }

  void hideControls() {
    hideTimer?.cancel();
    controlsVisible = false;
    changed();
  }

  /// Hides the controls after 4 s, not while paused, scrubbing or with a panel open.
  void scheduleHide() {
    hideTimer?.cancel();
    if (!autoTimers) return;
    hideTimer = Timer(const Duration(seconds: 4), () {
      if (isPlaying && !scrubbing && activeSheet == null && controlsVisible) {
        controlsVisible = false;
        changed();
      }
    });
  }

  void setScrubbing(bool value) {
    if (scrubbing == value) return;
    scrubbing = value;
    if (value) {
      hideTimer?.cancel();
    } else {
      scheduleHide();
    }
  }

  /// A short message over the video for 2.5 s.
  void flash(String message) {
    if (heldNotice != null) return;
    toast = message;
    toastTimer?.cancel();
    changed();
    if (!autoTimers) return;
    toastTimer = Timer(const Duration(milliseconds: 2500), () {
      toast = null;
      changed();
    });
  }

  // MARK: Engine events

  void _onEngineState(PlayerState state) {
    if (closed || _disposed) return;
    if (_awaitingEngineReset) {
      // The previous stream's late reports: dropped until the engine's reset for this load arrives.
      if (!identical(state, const PlayerState())) return;
      _awaitingEngineReset = false;
      _last = state;
      return;
    }
    final last = _last;
    _last = state;
    if (state.error != null && state.error != last.error) {
      _hadError = true;
      engineFailed(state.error!);
      return;
    }
    // The engine's own early state reports for a stream not opened yet (a listed offer being started).
    if (activeStream != null && deps.offers?.isOffer(activeStream!.url) == true) return;
    if (activeStream == null) return;
    if (state.duration != last.duration && state.duration > Duration.zero) {
      _engineReady = true;
      engineReady(state.duration.inMilliseconds);
    }
    if (state.buffering != last.buffering) bufferingChanged(state.buffering);
    if (state.playing != last.playing) playingChanged(state.playing);
    if (!streamStarted && phase == PlayerPhase.loading) _maybeStarted(state);
    if (state.position != last.position || state.buffered != last.buffered) {
      noteBufferGrowth(state.buffered.inMilliseconds, state.position.inMilliseconds);
      tick(state.position.inMilliseconds, state.buffered.inMilliseconds);
    }
    if (state.completed && !last.completed) {
      if (!reloadAfterEarlyEnd()) episodeEnded();
    }
    if (state.tracks != last.tracks || state.audioId != last.audioId || state.subtitleId != last.subtitleId) {
      tracksChanged();
    }
    if (state.subtitleText != last.subtitleText && state.subtitleText != null) {
      receiveLegible(state.subtitleText!, atMs: state.position.inMilliseconds);
    }
  }

  /// The stream counts as started once it plays with data: position moving, or a duration with the buffer full.
  void _maybeStarted(PlayerState state) {
    if (!state.playing || state.buffering) return;
    if (state.position > Duration.zero || state.duration > Duration.zero) markStarted();
  }

  void engineReady(int duration) {
    reportedDurationMs = duration < 0 ? 0 : duration;
    if (duration > 0) {
      durationMs = duration;
      clock.update(duration: duration);
      skips = SkipLogic.sanitize(skips, duration);
    }
    unawaited(engine.setRate(rate));
    if (playRequested) {
      unawaited(engine.play());
    } else {
      // Paused while it opened: stay paused with Play showing, and don't let the start watchdog fail it.
      watchdogTimer?.cancel();
      unawaited(engine.pause());
      if (!isDeadEnd) phase = PlayerPhase.paused;
    }
    fetchSkipTimesIfNeeded();
    engineSubtitleReady();
    changed();
  }

  void playingChanged(bool playing) {
    if (playing != isPlaying && streamStarted) {
      session.callbacks.onPlayback?.call(
        playing ? PlaybackEvent.play : PlaybackEvent.pause,
        episode,
        enginePositionMs,
        durationMs,
      );
    }
    if (playing) {
      playRequested = true;
      // As iOS `playingChanged`: once started, playing again (Play, a resume after an interruption) shows Pause and
      // hides the controls after 4 s. Before the start, media_kit reports playing as soon as it is asked to play, so the
      // start waits for data (`_maybeStarted`).
      if (!streamStarted) return;
      isPlaying = true;
      if (!isDeadEnd) phase = PlayerPhase.playing;
      scheduleHide();
      changed();
      return;
    }
    if (!streamStarted) return;
    isPlaying = false;
    if (phase == PlayerPhase.playing) {
      // Paused outside the button (an interruption, the lock screen): Play shows, not a spinner.
      phase = PlayerPhase.paused;
      playRequested = false;
      isBuffering = false;
    }
    changed();
  }

  /// A stream played: the watchdog is done, resume is checked and the title remembers the stream.
  void markStarted() {
    if (streamStarted) return;
    final active = activeStream;
    streamStarted = true;
    everPlayed = true;
    isPlaying = true;
    if (active != null) streamPlayed(active);
    // Continue with last source started: from here on (next episodes too) the player behaves as always.
    session.lockedSource = null;
    watchdogTimer?.cancel();
    releaseNoticeIfDue();
    verifyResume();
    if (!isDeadEnd) phase = PlayerPhase.playing;
    session.callbacks.onPlayback?.call(PlaybackEvent.play, episode, enginePositionMs, durationMs);
    scheduleHide();
    changed();
  }

  // MARK: Misc

  /// Kinds the current episode offers, for the sub/dub switch: the streams' kinds, both when the source lists sub and
  /// dub for the title or the stream carries both audio tracks, and raw when a stream is raw.
  List<StreamKind> get availableKinds {
    final supported = [for (final s in streams) if (s.supported) s.stream];
    var kinds = SubDubChoice.offeredKinds(supported);
    if (session.offersSubAndDub || audioTracksOfferBoth) kinds = [StreamKind.sub, StreamKind.dub];
    if (supported.any((s) => s.kind == StreamKind.raw)) kinds = [...kinds, StreamKind.raw];
    return kinds;
  }

  /// Streams AVPlayer-style engines can't play but another app might.
  List<MediaStream> get externalStreams => [
    for (final s in streams)
      if (!s.supported && ExternalPlayer.canHandOver(s.stream)) s.stream,
  ];

  void openExternally(MediaStream stream, ExternalPlayer player) {
    final url = player.url(stream.url);
    if (!ExternalPlayer.canHandOver(stream) || url == null) {
      flash(currentL10n().mediaNeedsHeadersHereOnly);
      return;
    }
    persistProgress(force: true);
    pause();
    platform.launcher.open(url).then((opened) {
      if (!opened) flash(currentL10n().mediaAppNotInstalled(player.title));
    });
  }

  /// The stream's request headers for fetching playlists and subtitles.
  Map<String, String> get streamHeaders => activeStream?.headers ?? const {};

  /// What the debug launcher and tests can read.
  @visibleForTesting
  bool get engineReadyForTest => _engineReady;

  @visibleForTesting
  bool get hadErrorForTest => _hadError;

  /// Reads a URL (file or network) with headers; non-2xx answers throw.
  Future<List<int>> download(String url, Map<String, String> headers) async {
    final custom = deps.fetch;
    if (custom != null) return custom(url, headers);
    final uri = Uri.tryParse(url);
    if (uri != null && (uri.scheme == 'file' || uri.scheme.isEmpty)) {
      return File(uri.scheme == 'file' ? uri.toFilePath() : url).readAsBytes();
    }
    final response = await deps.http.get(url, headers: headers);
    if (response.status < 200 || response.status >= 300) throw MediaHttpException('HTTP ${response.status}');
    return response.body;
  }
}

/// What one stream's recovery has used so far (`PlaybackPolicy`): reset when another stream loads.
class StreamRecovery {
  /// Transient retries made (the second rebuilt the engine).
  int retries = 0;
  bool engineSwitched = false;
  bool linkRefreshed = false;

  /// The stream went out again with the plain User-Agent after a 403/428.
  bool plainUserAgent = false;

  /// Stalls handled during playback (`PlaybackPolicy.stall`).
  int stalls = 0;
}

/// The stream label each title last played on (iOS `StreamMemory`).
class StreamMemory {
  StreamMemory({required String Function() read, required this.write, String Function()? readTraits, this.writeTraits})
    : _labels = _decode(read()),
      _traits = _decodeTraits(readTraits?.call() ?? '');

  StreamMemory.memory() : this(read: () => '', write: (_) {});

  final void Function(String)? writeTraits;
  final Map<int, StreamTrait> _traits;

  /// The kind and quality of the stream the title last played on (Continue with last source prefers the same).
  StreamTrait? trait(int? mediaId) => mediaId == null ? null : _traits[mediaId];

  void rememberTrait(StreamTrait trait, {int? mediaId}) {
    if (mediaId == null || _traits[mediaId] == trait) return;
    _traits.remove(mediaId);
    _traits[mediaId] = trait;
    while (_traits.length > limit) {
      _traits.remove(_traits.keys.first);
    }
    writeTraits?.call(jsonEncode({for (final e in _traits.entries) '${e.key}': e.value.toJson()}));
  }

  static Map<int, StreamTrait> _decodeTraits(String raw) {
    if (raw.isEmpty) return {};
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return {};
      return {
        for (final e in json.entries)
          if (int.tryParse('${e.key}') != null && StreamTrait.fromJson(e.value) != null)
            int.parse('${e.key}'): StreamTrait.fromJson(e.value)!,
      };
    } on FormatException {
      return {};
    }
  }

  static const limit = 200;
  final void Function(String) write;
  final Map<int, String> _labels;

  String? label(int? mediaId) => mediaId == null ? null : _labels[mediaId];

  void remember(String? label, {int? mediaId}) {
    if (mediaId == null || label == null || label.isEmpty) return;
    if (_labels[mediaId] == label) return;
    _labels.remove(mediaId);
    _labels[mediaId] = label;
    while (_labels.length > limit) {
      _labels.remove(_labels.keys.first);
    }
    write(_labels.entries.map((e) => '${e.key}\t${e.value.replaceAll('\n', ' ')}').join('\n'));
  }

  static Map<int, String> _decode(String raw) {
    final result = <int, String>{};
    for (final line in raw.split('\n')) {
      final tab = line.indexOf('\t');
      if (tab <= 0) continue;
      final id = int.tryParse(line.substring(0, tab));
      if (id != null) result[id] = line.substring(tab + 1);
    }
    return result;
  }
}

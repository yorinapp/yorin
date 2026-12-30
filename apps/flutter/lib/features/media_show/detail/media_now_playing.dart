/// The player's Continue on and Discord presence (port of iOS `NowPlayingVideoHooks` and
/// `MediaPlaybackBuilder.withNowPlaying`): play, pause, seek, episode change and close publish this device's
/// now-playing row (every 60 s while playing), and Discord Rich Presence shows the episode or movie. Incognito
/// sessions get none (the caller checks). Reads the player's callbacks only, so playback never waits for it.
library;

import '../../../data/account/cloud_row.dart';
import '../../../data/db/media_records.dart';
import '../../../data/db/repositories/media_repository.dart' show MediaProgress;
import '../../../player/playback_session.dart';
import '../../account/continue_on/now_playing_publisher.dart';
import '../../settings/discord/discord_presence.dart';

class MediaNowPlayingHooks {
  MediaNowPlayingHooks({
    required this.media,
    required PlayerEpisode start,
    required this.lastEpisodeId,
    required this.showsEpisodes,
    required this.sourceName,
    required NowPlayingPublisher? publisher,
    required this.discord,
    required this.aniListId,
  }) : _episode = start,
       _tracker = publisher == null
           ? null
           : NowPlayingVideoTracker(
               publisher: publisher,
               itemKey: CloudKeys.media(media.sourceId, media.url),
               title: media.title,
               cover: media.thumbnailUrl ?? media.backgroundUrl,
               sourceId: media.sourceId,
               sourceName: sourceName,
               start: nowPlayingEpisode(start, media: media, showsEpisodes: showsEpisodes),
               lastEpisodeId: lastEpisodeId,
             );

  final MediaRecord media;
  final int? lastEpisodeId;
  final bool showsEpisodes;
  final String sourceName;
  final DiscordPresenceSink? discord;

  /// The title's AniList id (read once, for Discord's artwork link).
  final int? Function() aniListId;

  final NowPlayingVideoTracker? _tracker;
  PlayerEpisode _episode;
  var _playing = false;
  var _positionMs = 0;
  var _durationMs = 0;
  var _positionAt = DateTime.now();
  int? _anilist;
  var _anilistRead = false;

  /// The player closed: nothing may put the activity back.
  var _presenceClosed = false;

  /// The sync unit of a player episode (`ep:<season>:<number>`, movies `ep:0:1`) and its label (iOS
  /// `NowPlayingVideoHooks.unitKey`, `episode.shortLabel`).
  static NowPlayingEpisode nowPlayingEpisode(PlayerEpisode e, {required MediaRecord media, required bool showsEpisodes}) =>
      NowPlayingEpisode(
        id: e.id,
        unitKey: CloudKeys.episode(
          kind: CloudMediaKind.values.byName(media.kind.name), // the codes differ (database tv 1, contract movie 1)
          season: e.isSpecial ? 0 : (e.season ?? -1).toDouble(),
          mediaSeason: media.seasonNumber,
          number: e.number,
        ),
        label: showsEpisodes ? e.shortLabel : '',
      );

  NowPlayingEpisode _np(PlayerEpisode e) => nowPlayingEpisode(e, media: media, showsEpisodes: showsEpisodes);

  int get _estimatedMs {
    if (!_playing) return _positionMs;
    final running = _positionMs + DateTime.now().difference(_positionAt).inMilliseconds;
    return _durationMs > 0 && running > _durationMs ? _durationMs : running;
  }

  void playback(PlaybackEvent event, PlayerEpisode episode, {required int positionMs, required int durationMs}) {
    _episode = episode;
    _positionMs = positionMs;
    _durationMs = durationMs;
    _positionAt = DateTime.now();
    _playing = event == PlaybackEvent.play;
    _tracker?.playback(
      switch (event) {
        PlaybackEvent.play => NowPlayingPlayback.play,
        PlaybackEvent.pause => NowPlayingPlayback.pause,
        PlaybackEvent.close => NowPlayingPlayback.close,
      },
      _np(episode),
      positionMs: positionMs,
      durationMs: durationMs,
    );
    _presenceClosed = event == PlaybackEvent.close;
    if (event == PlaybackEvent.close) {
      if (discord?.enabled ?? false) discord!.stop();
    } else {
      _sharePresence();
    }
  }

  void progress(PlayerEpisode episode, MediaProgress progress) {
    final expected = _estimatedMs;
    _episode = episode;
    _positionMs = progress.positionMs;
    if (progress.durationMs > 0) _durationMs = progress.durationMs;
    _positionAt = DateTime.now();
    _tracker?.progress(_np(episode), positionMs: progress.positionMs, durationMs: progress.durationMs);
    if (_playing && (progress.positionMs - expected).abs() > NowPlayingVideoTracker.seekJumpMs) _sharePresence();
  }

  void episodeChanged(PlayerEpisode episode) {
    _episode = episode;
    _positionMs = episode.positionMs;
    _durationMs = episode.durationMs;
    _positionAt = DateTime.now();
    _tracker?.episodeChanged(_np(episode), positionMs: episode.positionMs, durationMs: episode.durationMs);
    if (_playing) _sharePresence();
  }

  void watched(PlayerEpisode episode) => _tracker?.watched(_np(episode));

  void dispose() => _tracker?.dispose();

  /// The event Discord shows now (iOS `sharePresence`).
  DiscordPresenceEvent presenceEvent() {
    final episode = _episode;
    final isEpisode = showsEpisodes && media.kind != MediaKind.movie;
    final name = episode.title.trim();
    if (!_anilistRead) {
      _anilistRead = true;
      _anilist = aniListId();
    }
    final anilist = _anilist;
    return DiscordPresenceEvent(
      kind: isEpisode ? DiscordPresenceKind.episode : DiscordPresenceKind.movie,
      title: media.title,
      playback: _playing ? DiscordPlayback.playing : DiscordPlayback.paused,
      season: isEpisode ? (episode.isSpecial ? 0 : episode.season?.toDouble()) : null,
      episode: isEpisode ? episode.number : null,
      unitTitle: isEpisode && name.isNotEmpty ? name : null,
      year: media.year,
      positionMs: _estimatedMs,
      durationMs: _durationMs,
      cover: media.thumbnailUrl ?? media.backgroundUrl,
      anilistId: anilist != null && anilist > 0 ? anilist : null,
      adult: DiscordPresenceEvent.looksAdult(media.genre),
    );
  }

  void _sharePresence() {
    final sink = discord;
    if (sink == null || !sink.enabled || _presenceClosed) return;
    sink.update(presenceEvent());
  }
}

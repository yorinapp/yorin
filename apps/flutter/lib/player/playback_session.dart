/// What the player needs to play a title (iOS `PlaybackSession`): the episodes, where to start, how to find streams
/// and where to write progress. A details screen builds one and pushes it to `Routes.player` as the route's `extra`.
library;

import '../data/db/repositories/media_repository.dart';
import '../domain/media/media.dart';
import '../l10n/l10n.dart';

/// Anime and shows have episodes; a movie (or an anime film played like one) has none in the player.
enum PlayerMediaKind { anime, show, movie }

/// One episode as the player sees it. [id] is the `media_episode` row id, so progress writes go straight to the
/// database; callers without rows pass made-up ids and no store.
class PlayerEpisode {
  const PlayerEpisode({
    required this.id,
    required this.number,
    this.title = '',
    this.stillUrl,
    this.season,
    this.filler = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.seen = false,
    this.isSpecial = false,
  });

  final int id;
  final double number;
  final String title;
  final String? stillUrl;
  final int? season;
  final bool filler;

  /// Saved position and duration, from `media_episode`.
  final int positionMs;
  final int durationMs;
  final bool seen;

  /// Season 0 (Specials). [season] stays null for them, as streams, subtitles and trackers have always asked.
  final bool isSpecial;

  /// The episodes panel's season: 1, 2, 3..., 0 for Specials, -1 for none (`EpisodePanelSeasons`).
  int get panelSeason => isSpecial ? 0 : season ?? EpisodePanelSeasons.noSeason;

  /// "E5", "E12.5".
  String get numberLabel => number.roundToDouble() == number ? 'E${number.toInt()}' : 'E${_trim(number)}';

  /// "S1·E5" when a season is known, else "E5".
  String get shortLabel => season == null ? numberLabel : 'S$season·$numberLabel';

  /// "S1·E5 · The name", without the name when it only repeats the number.
  String get subtitle {
    final name = title.trim();
    final repeats = name.isEmpty || name.toLowerCase() == 'episode ${numberLabel.substring(1)}';
    return repeats ? shortLabel : '$shortLabel · $name';
  }

  EpisodeCandidate get candidate =>
      EpisodeCandidate(id: '$id', number: number, filler: filler, season: panelSeason);

  PlayerEpisode copyWith({int? positionMs, int? durationMs, bool? seen}) => PlayerEpisode(
    id: id,
    number: number,
    title: title,
    stillUrl: stillUrl,
    season: season,
    filler: filler,
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
    seen: seen ?? this.seen,
    isSpecial: isSpecial,
  );

  static String _trim(double value) {
    final text = value.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  @override
  bool operator ==(Object other) => other is PlayerEpisode && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Where the player writes progress: the app's media repository, or a recorder in tests.
abstract interface class PlaybackStore {
  /// Position, duration, watch time and the seen mark; also upserts the history row.
  Future<void> saveProgress(int episodeId, MediaProgress progress);
}

/// Writes through [MediaRepository.saveProgress], which updates `media_episode` and `media_history` together.
class MediaPlaybackStore implements PlaybackStore {
  MediaPlaybackStore(this.repository);

  final MediaRepository repository;

  @override
  Future<void> saveProgress(int episodeId, MediaProgress progress) async =>
      repository.saveProgress(episodeId, progress);
}

/// The playback events trackers scrobble.
enum PlaybackEvent { play, pause, close }

/// Things the screens around the player want to hear about. All optional.
class PlaybackCallbacks {
  const PlaybackCallbacks({
    this.onProgress,
    this.onWatched,
    this.onEpisodeChange,
    this.onClose,
    this.onPlayback,
    this.onEpisodeLeft,
    this.onSourceFailed,
    this.onChangeSource,
  });

  /// After every progress write (the detail page refreshes its rows).
  final void Function(PlayerEpisode episode, MediaProgress progress)? onProgress;

  /// Once per episode, when it reaches the watched threshold. Trackers hook in here.
  final void Function(PlayerEpisode episode)? onWatched;

  /// A new episode started.
  final void Function(PlayerEpisode episode)? onEpisodeChange;

  /// The player closed.
  final void Function()? onClose;

  /// Play, pause and close with the episode, position and duration (ms): Trakt / Simkl scrobbles hook in here.
  final void Function(PlaybackEvent event, PlayerEpisode episode, int positionMs, int durationMs)? onPlayback;

  /// The player moved on from an episode (another one started, or it closed), with whether it was watched.
  final void Function(PlayerEpisode episode, bool watched)? onEpisodeLeft;

  /// `lockedSource` couldn't play the episode: the player closes itself, and the presenter opens Where to watch
  /// ("Seeder couldn't play it").
  final void Function(PlayerEpisode episode, String source)? onSourceFailed;

  /// "Change" on the failover line: the player closes and the presenter opens the list of sources.
  final void Function(PlayerEpisode episode)? onChangeSource;
}

/// One "Switch source for this show" choice: an anime source, or the Stremio add-ons.
class PlayerSourceChoice {
  const PlayerSourceChoice({required this.key, required this.name, this.kind, this.iconUrl});

  final String key;
  final String name;

  /// The kind badge and icon the source row shows (`SourceLabel`).
  final WatchSourceKind? kind;
  final String? iconUrl;
}

/// The show's source and how to change it. [switchTo] re-maps the show to the choice (remembered for it) and returns
/// the session to go on with; it throws when that source doesn't have the show.
class PlayerSourceSwitch {
  const PlayerSourceSwitch({required this.choices, this.current, required this.switchTo});

  final List<PlayerSourceChoice> choices;
  final String? current;
  final Future<PlaybackSession> Function(String key, PlayerEpisode episode) switchTo;
}

/// Why the player could not get a stream.
class PlaybackFailure implements Exception {
  const PlaybackFailure(this.message);

  static PlaybackFailure get noStreams => PlaybackFailure(currentL10n().mediaNoPlayableStreams);
  static PlaybackFailure get allStreamsFailed => PlaybackFailure(currentL10n().mediaNoStreamWouldPlay);

  final String message;

  @override
  String toString() => message;
}

/// The fresh copy of a stream whose signed link expired, from a new list of the episode's streams: the same add-on
/// (label) and release (file name, else quality and container), with another URL.
abstract final class StreamRefresh {
  static MediaStream? match(MediaStream stale, List<MediaStream> fresh) {
    final same = fresh.where((s) => s.label == stale.label && s.url != stale.url).toList();
    if (stale.filename != null) {
      final byName = same.where((s) => s.filename == stale.filename).firstOrNull;
      if (byName != null) return byName;
    }
    if (stale.infoHash != null) {
      final byHash = same.where((s) => s.infoHash == stale.infoHash && s.fileIdx == stale.fileIdx).firstOrNull;
      if (byHash != null) return byHash;
    }
    return same.where((s) => s.quality == stale.quality && s.container == stale.container).firstOrNull;
  }
}

typedef StreamResolver = Future<List<MediaStream>> Function(PlayerEpisode episode);
typedef KindStreamResolver = Future<List<MediaStream>> Function(PlayerEpisode episode, StreamKind? kind);

/// Everything the player needs to play a title.
class PlaybackSession {
  PlaybackSession({
    this.mediaId,
    required this.title,
    this.kind = PlayerMediaKind.anime,
    this.artworkUrl,
    this.synopsis,
    required this.episodes,
    required this.startEpisodeId,
    this.startPositionMs,
    required this.resolve,
    this.store,
    this.callbacks = const PlaybackCallbacks(),
    this.malId,
    this.imdbId,
    this.externalIds,
    this.extraSubtitles,
    this.preferredKind,
    this.resolveKind,
    this.offersSubAndDub = false,
    this.incognito = false,
    this.playsAsMovie = false,
    this.localCopy,
    this.fallback,
    this.fallbackJoinsAtStart = false,
    this.sourceSwitch,
    this.knownSources = const [],
    this.pinnedStreamUrl,
    this.lockedSource,
    this.topSubtitle,
    this.refreshStream,
  });

  final int? mediaId;
  final String title;
  final PlayerMediaKind kind;

  /// The show's backdrop or cover: the watch page's ambient colour and the stand-in for missing stills.
  final String? artworkUrl;
  final String? synopsis;
  List<PlayerEpisode> episodes;
  final int startEpisodeId;

  /// Overrides the saved position of the start episode (a "Start over" from the detail page passes 0).
  final int? startPositionMs;

  /// Finds the streams for an episode; called again for a sub/dub switch or a retry.
  final StreamResolver resolve;
  final PlaybackStore? store;
  final PlaybackCallbacks callbacks;

  /// For AniSkip; episode numbers are sent as they are (relative to the MAL entry).
  final int? malId;

  /// For OpenSubtitles (`tt1234567`), when known up front.
  final String? imdbId;

  /// The title's external ids (`media_external_id`), read when the OpenSubtitles sheet opens.
  final Future<Map<String, String>> Function()? externalIds;

  /// Subtitle tracks from sources other than OpenSubtitles (installed Hayase subtitle sources), asked for an episode
  /// with the online ones and listed with them; a failure is no tracks.
  final Future<List<SubtitleRef>> Function(PlayerEpisode episode)? extraSubtitles;

  /// Sub or dub, as picked on the detail page; null uses the player's default.
  final StreamKind? preferredKind;

  /// Finds the streams for an episode in a given kind. Null: [resolve] is used for every kind.
  final KindStreamResolver? resolveKind;

  /// The source lists both sub and dub for the title, so the player offers the switch before it has seen both.
  final bool offersSubAndDub;

  /// Incognito skips every progress and history write.
  final bool incognito;

  /// An anime film shown with the movie layout.
  final bool playsAsMovie;

  /// The downloaded copy of an episode, played first without asking the source (works offline).
  final MediaStream? Function(int episodeId)? localCopy;

  /// More streams once everything listed failed, asked once per load: other add-ons that have the episode.
  final StreamResolver? fallback;

  /// [fallback] is asked as soon as the first stream starts, not only when every stream failed.
  final bool fallbackJoinsAtStart;

  /// "Switch source for this show" in the Sources panel; null when the title can't switch.
  final PlayerSourceSwitch? sourceSwitch;

  /// The sources a stream's label can belong to, for "Playing from (icon) AnimeUnity · CloudStream".
  final List<WatchSourceInfo> knownSources;

  /// The stream picked in the source picker: it plays first, the rest of the list stays in Sources.
  String? pinnedStreamUrl;

  /// "Continue with last source": until something plays, only this source's streams are tried; when none of them
  /// starts, the player closes and `onSourceFailed` is told.
  String? lockedSource;

  /// The top bar's second line when the session has no episodes to label (a bare "play this URL").
  final String? topSubtitle;

  /// Asks a stream's add-on again for a fresh link after a 403/410 on a signed one; null re-resolves the episode and
  /// takes the same add-on's same release ([StreamRefresh.match]).
  final Future<MediaStream?> Function(PlayerEpisode episode, MediaStream stale)? refreshStream;

  /// Movies (and anime films) have no episode list, episode label, previous / next or up-next in the player.
  bool get showsEpisodes => kind != PlayerMediaKind.movie && !playsAsMovie;

  PlayerEpisode? get startEpisode {
    for (final e in episodes) {
      if (e.id == startEpisodeId) return e;
    }
    return episodes.isEmpty ? null : episodes.first;
  }

  /// One stream with its headers, for callers without episodes (the debug launcher, a "play this URL").
  factory PlaybackSession.single({
    required String title,
    String? episodeTitle,
    required MediaStream stream,
    int startPositionMs = 0,
    PlaybackCallbacks callbacks = const PlaybackCallbacks(),
  }) {
    final episode = PlayerEpisode(id: 0, number: 1, title: episodeTitle ?? '');
    return PlaybackSession(
      title: title,
      kind: PlayerMediaKind.movie,
      topSubtitle: episodeTitle,
      episodes: [episode],
      startEpisodeId: 0,
      startPositionMs: startPositionMs,
      resolve: (_) async => [stream],
      callbacks: callbacks,
      incognito: true,
    );
  }
}

/// Keeps media library entries in step with their trackers (anime on AniList, MyAnimeList and Kitsu; movies and
/// shows on Trakt and Simkl, by [TrackerScope]), on the shared logins: binding, sending each watched episode
/// (forward only, with the status rules), a persistent retry queue, Undo, the two-way pull with its catch-up offer,
/// score sync, and the player's scrobbles. Port of `MediaTrackingManager.swift` and its `+Sync`, `+Watching` and
/// `+TV` extensions. Rows live in `media_track`; the rest in [MediaTrackSyncStore].
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../domain/media/episode_mapper.dart';
import 'ani_zip.dart';
import 'anime_apis.dart';
import 'anime_tracker_service.dart';
import 'media_track_rules.dart';
import 'media_track_sync_store.dart';
import 'media_track_toasts.dart';
import 'scrobble_policy.dart';
import 'tracker_models.dart';
import 'tracker_scope.dart';
import 'tracker_storage.dart';
import '../../l10n/l10n.dart';

/// A previous state to put back: the rows as they were before an episode was sent.
class UndoRecord {
  const UndoRecord({required this.mediaId, required this.previous});
  final int mediaId;
  final List<MediaTrackRecord> previous;
}

/// "AniList says you're at E7. Mark 1-7 watched?" for one media.
class CatchUpOffer {
  const CatchUpOffer({
    required this.tracker,
    required this.progress,
    required this.episodeIds,
    this.kind = MediaKind.anime,
  });

  final MediaTracker tracker;
  final int progress;
  final List<int> episodeIds;
  final MediaKind kind;

  /// "AniList says you're at E7. Mark 1–7 watched?", "Trakt is at S2E3".
  String get message => kind == MediaKind.tv || kind == MediaKind.movie
      ? TvTrackRules.catchUpMessage(tracker, kind, progress)
      : MediaTrackRules.catchUpMessage(tracker, progress);
}

/// The poster's status dot: the tracker's letter on the status colour, a red ring when the last sync failed.
class MediaTrackBadge {
  const MediaTrackBadge({required this.tracker, required this.status, required this.failed});
  final MediaTracker tracker;
  final AnimeStatus status;
  final bool failed;

  /// Watching is the usual state, so it isn't drawn on every cover; a failure always is.
  bool get isShown => failed || status != AnimeStatus.watching;
}

/// The planned changes of watching one episode: the tracker episode and (before, after) per row.
typedef PlannedChanges = ({int episode, List<(MediaTrackRecord, MediaTrackRecord)> changes});

class MediaTrackingManager extends ChangeNotifier {
  MediaTrackingManager({
    required this.media,
    required this.service,
    required this.store,
    required this.values,
    Millis Function()? now,
    TrackerReadSyncMode Function()? readSyncMode,
    bool Function()? scoreSyncEnabled,
    MediaTrackToastCenter? toasts,
  })  : now = now ?? nowMillis,
        readSyncMode = readSyncMode ?? (() => TrackerReadSyncMode.ask),
        scoreSyncEnabled = scoreSyncEnabled ?? (() => true),
        toasts = toasts ?? MediaTrackToastCenter(),
        _updateMode = MediaTrackUpdateMode.fromName(values.getString(updateModeKey));

  static const updateModeKey = 'media_tracking_update_mode';

  /// How long a pull counts as fresh, so reopening the page doesn't ask again.
  static const pullInterval = 60000;

  final MediaRepository media;
  AnimeTrackerService service;
  final MediaTrackSyncStore store;
  final TrackerValues values;
  final Millis Function() now;

  /// What to do when a tracker is further along: the manga option, shared.
  final TrackerReadSyncMode Function() readSyncMode;
  final bool Function() scoreSyncEnabled;
  final MediaTrackToastCenter toasts;

  MediaTrackUpdateMode _updateMode;

  /// A media whose page should open the tracking sheet (the first-play prompt found no id to bind with).
  final ValueNotifier<int?> sheetRequest = ValueNotifier(null);

  /// Goes up whenever a row, a sync state or an offer changes, for chips, badges and the sheet.
  int revision = 0;
  final Set<String> syncing = {};
  final Map<int, CatchUpOffer> catchUpOffers = {};
  final Map<int, Millis> _lastPulled = {};
  final Map<int, AniZipMappings> _mappingCache = {};
  final Map<int, MediaKind> _kindCache = {};
  Timer? _retryTimer;
  bool _disposed = false;

  /// "Update trackers after watching". Default Always.
  MediaTrackUpdateMode get updateMode => _updateMode;

  set updateMode(MediaTrackUpdateMode mode) {
    _updateMode = mode;
    values.setString(updateModeKey, mode.name);
    bump();
  }

  void bump() {
    revision += 1;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    sheetRequest.dispose();
    super.dispose();
  }

  /// Every media tracker that is logged in, anime and Movies & TV.
  List<MediaTracker> get allLoggedInTrackers =>
      [...MediaTracker.animeTrackers, ...MediaTracker.tvTrackers].where(service.isLoggedIn).toList();

  List<MediaTracker> trackersFor(MediaKind kind) => TrackerScope.trackers(kind);

  List<MediaTracker> loggedInTrackers(MediaKind kind) => trackersFor(kind).where(service.isLoggedIn).toList();

  /// The media's kind from its row (anime when it can't be read).
  MediaKind kind(int mediaId) {
    final cached = _kindCache[mediaId];
    if (cached != null) return cached;
    final row = media.byId(mediaId);
    if (row == null) return MediaKind.anime;
    return _kindCache[mediaId] = row.kind;
  }

  /// How many trackers the title is tracked on, in its kind's scope: the action tile's "2 trackers".
  int trackedCount(int mediaId) => tracks(mediaId).length;

  // MARK: State

  MediaTrackSyncState state(int mediaId, int trackerId) {
    if (syncing.contains(MediaTrackSyncData.key(mediaId, trackerId))) return const SyncingState();
    final meta = store.meta(mediaId, trackerId);
    final failure = meta.failure;
    final queued = store.data.queue.contains(mediaId, trackerId);
    if (failure != null) {
      if (meta.needsLogin) return FailedState(failure, needsLogin: true);
      return queued ? const QueuedState() : FailedState(failure);
    }
    return queued ? const QueuedState() : const SyncedState();
  }

  /// The media's links in its kind's scope. A link of the wrong kind (a movie bound to AniList by an older build) is
  /// ignored here and everywhere that reads through this, but stays in the database.
  List<MediaTrackRecord> tracks(int mediaId) => TrackerScope.scoped(media.tracksOf(mediaId), kind(mediaId));

  /// Ids for the media from the source and ani.zip (fetched once, cached 7 days).
  Future<Map<String, String>> externalIds(int mediaId) async {
    final ids = {...media.externalIds(mediaId)};
    final kind = this.kind(mediaId);
    if (kind != MediaKind.anime) {
      // A Stremio / Cinemeta item's IMDb id is in its url (`series/tt0944947`).
      if (ids['imdb'] == null) {
        final last = media.byId(mediaId)?.url.split('/').last;
        if (last != null && last.startsWith('tt')) ids['imdb'] = last;
      }
      return ids;
    }
    final mappings = await this.mappings(mediaId, ids: ids);
    if (mappings != null) {
      final added = <String, String>{};
      mappings.ids.forEach((provider, value) {
        if (ids[provider] == null) {
          ids[provider] = value;
          added[provider] = value;
        }
      });
      if (added.isNotEmpty) media.setExternalIds(mediaId, added);
    }
    return ids;
  }

  Future<AniZipMappings?> mappings(int mediaId, {Map<String, String>? ids}) async {
    final cached = _mappingCache[mediaId];
    if (cached != null) return cached;
    if (kind(mediaId) != MediaKind.anime) return null;
    final known = {...(ids ?? media.externalIds(mediaId))};
    if (known['anilist'] == null && known['mal'] == null) {
      for (final track in tracks(mediaId)) {
        if (track.trackerId == MediaTracker.aniList.id) {
          known['anilist'] = '${track.remoteId}';
        } else if (track.trackerId == MediaTracker.myAnimeList.id) {
          known['mal'] = '${track.remoteId}';
        }
      }
    }
    final found = await service.mappings(known);
    if (found == null) return null;
    return _mappingCache[mediaId] = found;
  }

  // MARK: Binding

  /// Links the media to a tracker entry: reuses the user's list entry if there is one, otherwise adds it as Watching
  /// at the episodes already watched here, or Plan to watch when none are.
  Future<MediaTrackRecord> bind(TrackerMedia result, {required int mediaId}) async {
    final kind = this.kind(mediaId);
    if (!TrackerScope.allows(result.tracker, kind)) {
      throw TrackerApiError(kind == MediaKind.anime
          ? currentL10n().mediaTracksMoviesNotAnime(result.tracker.title)
          : currentL10n().mediaTracksAnimeNotMovies(result.tracker.title));
    }
    if (result.tracker.isTv) return _bindTv(result, mediaId: mediaId, kind: kind);
    MediaTrackRecord track;
    final existing = await service.findEntry(result.id, result.tracker);
    if (existing != null) {
      track = existing.record(mediaId);
      store.update(mediaId, result.tracker.id, (m) {
        m.remoteUpdatedAt = existing.updatedAt;
        m.airing = existing.airing;
      });
    } else {
      final total = result.chapters ?? 0;
      final watched = watchedEpisode(mediaId, entryCount: total, mapper: (await mappings(mediaId))?.mapper);
      track = MediaTrackRecord(
        mediaId: mediaId,
        trackerId: result.tracker.id,
        remoteId: result.id,
        title: result.title,
        totalEpisodes: total,
        remoteUrl: result.url,
        lastEpisodeSeen: watched.toDouble(),
        status: (watched > 0 ? AnimeStatus.watching : AnimeStatus.planToWatch).value,
        startDate: watched > 0 ? now() : 0,
      );
      track = (await service.save(track)).track;
    }
    track = media.saveTrack(track);
    final provider = result.tracker.externalIdKey;
    final animeId = result.tracker == MediaTracker.kitsu ? (track.kitsuAnimeId ?? result.id) : result.id;
    media.setExternalIds(mediaId, {provider: '$animeId', if (result.malId != null) 'mal': '${result.malId}'});
    markSynced(mediaId, result.tracker.id);
    bump();
    return track;
  }

  /// Binds every logged-in tracker it can from the source's MAL / AniList id or ani.zip, without a search. Returns
  /// the trackers bound; empty means the search sheet is needed.
  Future<List<MediaTracker>> autoBind(int mediaId) async {
    final kind = this.kind(mediaId);
    final bound = {for (final t in tracks(mediaId)) t.tracker};
    final wanted = loggedInTrackers(kind).where((t) => !bound.contains(t)).toList();
    if (wanted.isEmpty) return const [];
    final ids = await externalIds(mediaId);
    if (kind != MediaKind.anime) return _autoBindTv(mediaId, kind: kind, trackers: wanted, ids: ids);
    AniListAnime? aniList;
    final aniListId = int.tryParse(ids['anilist'] ?? '');
    final malId = int.tryParse(ids['mal'] ?? '');
    if (aniListId != null || malId != null) {
      try {
        aniList = await service.aniListAnime(id: aniListId, malId: aniListId == null ? malId : null);
      } on Object {
        aniList = null;
      }
    }
    final done = <MediaTracker>[];
    for (final tracker in wanted) {
      final TrackerMedia? candidate = switch (tracker) {
        MediaTracker.aniList => aniList?.media,
        MediaTracker.myAnimeList => (malId ?? aniList?.idMal) == null
            ? null
            : TrackerMedia(
                tracker: MediaTracker.myAnimeList,
                id: (malId ?? aniList?.idMal)!,
                title: aniList?.title ?? '',
                cover: aniList?.cover,
                chapters: aniList?.episodes,
                url: 'https://myanimelist.net/anime/${malId ?? aniList?.idMal}',
              ),
        MediaTracker.kitsu => int.tryParse(ids['kitsu'] ?? '') == null
            ? null
            : TrackerMedia(
                tracker: MediaTracker.kitsu,
                id: int.parse(ids['kitsu']!),
                title: aniList?.title ?? '',
                cover: aniList?.cover,
                chapters: aniList?.episodes,
                url: 'https://kitsu.io/anime/${ids['kitsu']}',
              ),
        _ => null,
      };
      if (candidate == null) continue;
      try {
        await bind(candidate, mediaId: mediaId);
        done.add(tracker);
      } on Object {
        // Left for the search sheet.
      }
    }
    return done;
  }

  /// Unlinks, optionally removing the entry from the tracker too.
  Future<void> remove(MediaTrackRecord track, {required bool fromTracker}) async {
    if (fromTracker) await service.remove(track);
    media.deleteTrack(track.mediaId, track.trackerId);
    store.removeMeta(track.mediaId, track.trackerId);
    bump();
  }

  /// The highest tracker episode watched here (a season code for TV, 1 for a watched movie).
  int watchedEpisode(int mediaId, {required int entryCount, EpisodeMapper? mapper}) {
    final episodes = media.episodesOf(mediaId);
    final kind = this.kind(mediaId);
    var best = 0;
    for (final episode in episodes.where((e) => e.seen)) {
      final code = kind == MediaKind.tv || kind == MediaKind.movie
          ? TvEpisodeCode.ofEpisode(kind, episode)
          : MediaTrackRules.trackerEpisode(sourceNumber: episode.episodeNumber, mapper: mapper, entryCount: entryCount);
      if (code != null && code > best) best = code;
    }
    return best;
  }

  // MARK: Editing

  /// A change from the tracking sheet: saved here, then sent (queued when it can't be).
  Future<void> update(MediaTrackRecord track) async {
    media.saveTrack(track);
    store.update(track.mediaId, track.trackerId, (m) => m.localUpdatedAt = now());
    bump();
    await push(track);
  }

  // MARK: Pushing

  /// Sends one row. Success clears its failure and queue item; a failure queues it (transient), or marks it failed
  /// (login, rejected). Returns the failure, null on success.
  Future<MediaTrackFailure?> push(MediaTrackRecord track) async {
    final tracker = track.tracker;
    if (tracker == null) return null;
    final key = MediaTrackSyncData.key(track.mediaId, track.trackerId);
    if (!service.isLoggedIn(tracker)) {
      _fail(track, LoginFailure(LoginExpiredError(tracker).message));
      return LoginFailure(const NotLoggedInError().message);
    }
    syncing.add(key);
    bump();
    try {
      final result = await service.save(track);
      // Dates sent as -1 (cleared) are stored as unset.
      final saved = result.track.edit(
        startDate: result.track.startDate < 0 ? 0 : result.track.startDate,
        finishDate: result.track.finishDate < 0 ? 0 : result.track.finishDate,
      );
      media.saveTrack(saved);
      markSynced(track.mediaId, track.trackerId, remoteUpdatedAt: result.updatedAt);
      return null;
    } on Object catch (error) {
      final failure = MediaTrackFailure.of(error);
      _fail(track, failure);
      return failure;
    } finally {
      syncing.remove(key);
      bump();
    }
  }

  void markSynced(int mediaId, int trackerId, {Millis? remoteUpdatedAt}) {
    final time = now();
    store.update(mediaId, trackerId, (m) {
      m.failure = null;
      m.needsLogin = false;
      m.lastSyncedAt = time > m.localUpdatedAt ? time : m.localUpdatedAt;
      if (remoteUpdatedAt != null && remoteUpdatedAt > 0) m.remoteUpdatedAt = remoteUpdatedAt;
    });
    store.changeQueue((q) => q.remove(mediaId, trackerId));
  }

  void _fail(MediaTrackRecord track, MediaTrackFailure failure) {
    store.update(track.mediaId, track.trackerId, (m) {
      m.failure = failure.message;
      m.needsLogin = failure is LoginFailure;
    });
    switch (failure) {
      case TransientFailure() || LoginFailure():
        store.changeQueue((q) => q.failed(track.mediaId, track.trackerId, now: now()));
        scheduleRetry();
      case RejectedFailure():
        store.changeQueue((q) => q.remove(track.mediaId, track.trackerId));
    }
  }

  // MARK: Retry queue

  /// Sends what's due (or everything for [mediaId], or all with [force]); logins that are gone wait.
  Future<void> processQueue({int? mediaId, bool force = false}) async {
    final time = now();
    final items = [
      for (final item in store.data.queue.items)
        if ((mediaId == null || item.mediaId == mediaId) && (force || mediaId != null || item.nextAttemptAt <= time)) item,
    ];
    for (final item in items) {
      final tracker = MediaTracker.fromId(item.trackerId);
      if (tracker == null || !service.isLoggedIn(tracker)) continue;
      final track = tracks(item.mediaId).where((t) => t.trackerId == item.trackerId).firstOrNull;
      if (track == null) {
        store.changeQueue((q) => q.remove(item.mediaId, item.trackerId));
        continue;
      }
      await push(track);
    }
    bump();
  }

  /// Retry from a failed chip.
  Future<void> retry(int mediaId, int trackerId) async {
    final track = tracks(mediaId).where((t) => t.trackerId == trackerId).firstOrNull;
    if (track != null) await push(track);
  }

  /// Wakes up when the next queued item is due, while the app runs.
  void scheduleRetry() {
    _retryTimer?.cancel();
    final next = store.data.queue.nextAttempt;
    if (next == null || _disposed) return;
    final wait = (next - now()).clamp(1000, 1 << 31);
    _retryTimer = Timer(Duration(milliseconds: wait), () async {
      await processQueue();
      scheduleRetry();
    });
  }

  // MARK: Pulling (two-way sync)

  /// Pulls the media's linked entries (queued changes go first). [interactive] is the detail page: Ask offers the
  /// catch-up there; the library refresh only acts on Always.
  Future<void> pull(int mediaId, {required bool interactive, bool force = false}) async {
    final time = now();
    final last = _lastPulled[mediaId];
    if (!force && last != null && time - last < pullInterval) return;
    final linked = tracks(mediaId).where((t) => t.tracker != null && service.isLoggedIn(t.tracker!)).toList();
    if (linked.isEmpty) return;
    _lastPulled[mediaId] = time;
    if (store.data.queue.items.any((i) => i.mediaId == mediaId)) await processQueue(mediaId: mediaId);
    final current = <MediaTrackRecord>[];
    final updatedAt = <int, Millis>{};
    for (final track in tracks(mediaId)) {
      final (merged, changedAt) = await _pullOne(track);
      current.add(merged);
      if (changedAt != null) updatedAt[track.trackerId] = changedAt;
    }
    await syncScores(current, updatedAt: updatedAt);
    await offerCatchUp(mediaId, current, interactive: interactive);
    bump();
  }

  /// Pulls one linked entry and takes the newer side; returns the row now and when it last changed.
  Future<(MediaTrackRecord, Millis?)> _pullOne(MediaTrackRecord track) async {
    final tracker = track.tracker;
    if (tracker == null || !service.isLoggedIn(tracker)) return (track, null);
    final RemoteEntry? remote;
    try {
      remote = await service.entry(track);
    } on Object {
      return (track, null);
    }
    if (remote == null) return (track, null);
    final meta = store.meta(track.mediaId, track.trackerId);
    var result = (track, remote.updatedAt > meta.localUpdatedAt ? remote.updatedAt : meta.localUpdatedAt);
    switch (MediaTrackRules.merge(
      local: track,
      localUpdatedAt: meta.localUpdatedAt,
      lastSyncedAt: meta.lastSyncedAt,
      remote: remote,
    )) {
      case MergeSame():
        break;
      case MergeTakeRemote(track: final taken):
        media.saveTrack(taken);
        result = (taken, remote.updatedAt);
      case MergePushLocal():
        await push(track);
        result = (track, meta.localUpdatedAt);
    }
    final time = now();
    store.update(track.mediaId, track.trackerId, (m) {
      m.airing = remote!.airing ?? m.airing;
      if (remote.updatedAt > 0) m.remoteUpdatedAt = remote.updatedAt;
      if (m.failure == null && time > m.lastSyncedAt) m.lastSyncedAt = time;
    });
    return result;
  }

  /// Every linked library entry, for the library refresh; also sends anything queued. Trakt and Simkl are skipped
  /// when their `last_activities` say nothing changed since the last pull.
  Future<void> refreshLibrary({Set<MediaKind>? kinds}) async {
    final loggedIn = allLoggedInTrackers;
    if (loggedIn.isEmpty) return;
    await processQueue();
    final mediaIds = <int>[];
    for (final tracker in loggedIn) {
      if (tracker.isTv && !await service.tv.hasRemoteChanges(tracker)) continue;
      for (final track in media.tracksOn(tracker.id)) {
        if (mediaIds.contains(track.mediaId)) continue;
        if (kinds != null) {
          final row = media.byId(track.mediaId);
          if (row == null || !kinds.contains(row.kind)) continue;
        }
        mediaIds.add(track.mediaId);
      }
    }
    for (final id in mediaIds) {
      await pull(id, interactive: false);
    }
  }

  // MARK: Scores

  TrackerScoreScale? scoreScale(MediaTracker tracker) => TrackerScoreScale.of(tracker, service.aniListScoreFormat);

  /// The most recently changed score goes to the other trackers, each in its own scale.
  Future<void> syncScores(List<MediaTrackRecord> tracks, {required Map<int, Millis> updatedAt}) async {
    if (!scoreSyncEnabled() || tracks.length < 2) return;
    for (final track in MediaTrackRules.scorePushes(tracks, updatedAt: updatedAt, scale: scoreScale)) {
      media.saveTrack(track);
      store.update(track.mediaId, track.trackerId, (m) => m.localUpdatedAt = now());
      await push(track);
    }
  }

  /// The choices a tracker's score picker shows, and the index of a stored score in them and back.
  List<String> scoreChoices(MediaTracker tracker) => switch (tracker) {
        MediaTracker.kitsu => KitsuScores.choices,
        MediaTracker.aniList => service.aniListScoreFormat.choices,
        _ => [for (var i = 0; i <= 10; i++) '$i'],
      };

  int scoreIndex(double score, MediaTracker tracker) => switch (tracker) {
        MediaTracker.kitsu => KitsuScores.index(score),
        MediaTracker.aniList => service.aniListScoreFormat.indexOf(score),
        _ => score.toInt().clamp(0, 10),
      };

  double scoreForIndex(int index, MediaTracker tracker) => switch (tracker) {
        MediaTracker.kitsu => KitsuScores.score(index),
        MediaTracker.aniList => service.aniListScoreFormat.scoreAt(index),
        _ => index.toDouble(),
      };

  // MARK: Catching up

  Future<void> offerCatchUp(int mediaId, List<MediaTrackRecord> tracks, {required bool interactive}) async {
    MediaTrackRecord? leader;
    for (final t in tracks) {
      if (leader == null || t.lastEpisodeSeen > leader.lastEpisodeSeen) leader = t;
    }
    final tracker = leader?.tracker;
    if (leader == null || tracker == null || leader.progress <= 0) {
      catchUpOffers.remove(mediaId);
      return;
    }
    final kind = this.kind(mediaId);
    final episodes = media.episodesOf(mediaId);
    CatchUp? found;
    if (kind == MediaKind.tv || kind == MediaKind.movie) {
      found = TvTrackRules.catchUp(episodes: episodes, kind: kind, remoteProgress: leader.progress);
    } else {
      found = MediaTrackRules.catchUp(
        episodes: episodes,
        remoteProgress: leader.progress,
        mapper: (await mappings(mediaId))?.mapper,
        entryCount: leader.totalEpisodes,
      );
    }
    if (found == null) {
      catchUpOffers.remove(mediaId);
      return;
    }
    switch (readSyncMode()) {
      case TrackerReadSyncMode.always:
        media.setSeen(found.episodeIds, true);
        catchUpOffers.remove(mediaId);
      case TrackerReadSyncMode.ask:
        if (interactive && (store.catchUpDismissed(mediaId) ?? 0) < found.progress) {
          catchUpOffers[mediaId] = CatchUpOffer(
            tracker: tracker,
            progress: found.progress,
            episodeIds: found.episodeIds,
            kind: kind,
          );
        }
      case TrackerReadSyncMode.never:
        catchUpOffers.remove(mediaId);
    }
  }

  /// "Mark watched": returns how many episodes were marked.
  int acceptCatchUp(int mediaId) {
    final offer = catchUpOffers.remove(mediaId);
    if (offer == null) return 0;
    media.setSeen(offer.episodeIds, true);
    bump();
    return offer.episodeIds.length;
  }

  /// "Not now": don't offer again until a tracker moves past this.
  void dismissCatchUp(int mediaId) {
    final offer = catchUpOffers.remove(mediaId);
    if (offer == null) return;
    store.dismissCatchUp(mediaId, offer.progress);
    bump();
  }

  // MARK: Badges

  /// The poster badge for each library entry with a tracker in its kind's scope: the first tracker's status, and
  /// whether its last sync failed.
  Map<int, MediaTrackBadge> badges() {
    final out = <int, MediaTrackBadge>{};
    for (final tracker in [...MediaTracker.animeTrackers, ...MediaTracker.tvTrackers].reversed) {
      for (final track in media.tracksOn(tracker.id)) {
        if (!TrackerScope.allows(tracker, kind(track.mediaId))) continue;
        final failed = store.meta(track.mediaId, track.trackerId).failure != null;
        final previousFailed = out[track.mediaId]?.failed ?? false;
        out[track.mediaId] = MediaTrackBadge(tracker: tracker, status: track.animeStatus, failed: failed || previousFailed);
      }
    }
    return out;
  }

  // MARK: Watching (the player's side)

  /// The changes watching an episode makes, as (before, after) per linked, logged-in tracker in the title's scope.
  /// For TV the episode is a season code ([season] from the player), for a movie 1.
  Future<PlannedChanges?> plannedChanges(int mediaId, {required double sourceNumber, int? season}) async {
    final linked = tracks(mediaId).where((t) => t.tracker != null && service.isLoggedIn(t.tracker!)).toList();
    if (linked.isEmpty) return null;
    final kind = this.kind(mediaId);
    final time = now();
    if (kind == MediaKind.tv || kind == MediaKind.movie) {
      final code = TvEpisodeCode.of(kind, number: sourceNumber, season: season);
      if (code == null) return null;
      final changes = <(MediaTrackRecord, MediaTrackRecord)>[];
      for (final track in linked) {
        MediaTrackRecord? updated;
        if (kind == MediaKind.movie) {
          updated = TvTrackRules.movieWatched(track, now: time);
        } else {
          final airing = store.meta(mediaId, track.trackerId).airing;
          updated = MediaTrackRules.afterWatching(track, episode: code, airing: airing, now: time);
        }
        if (updated != null) changes.add((track, updated));
      }
      return changes.isEmpty ? null : (episode: code, changes: changes);
    }
    final entryCount = linked.map((t) => t.totalEpisodes).fold(0, (a, b) => a > b ? a : b);
    final mapper = (await mappings(mediaId))?.mapper;
    final episode = MediaTrackRules.trackerEpisode(sourceNumber: sourceNumber, mapper: mapper, entryCount: entryCount);
    if (episode == null) return null;
    final changes = <(MediaTrackRecord, MediaTrackRecord)>[];
    for (final track in linked) {
      final airing = store.meta(mediaId, track.trackerId).airing;
      final updated = MediaTrackRules.afterWatching(track, episode: episode, airing: airing, now: time);
      if (updated != null) changes.add((track, updated));
    }
    return changes.isEmpty ? null : (episode: episode, changes: changes);
  }

  /// The player's `onWatched`: sends the episode unless incognito or the setting is Never; Ask asks first. A
  /// rewatched movie adds a play instead (Always only).
  Future<void> episodeWatched(int mediaId, {required double sourceNumber, int? season, required bool incognito}) async {
    if (incognito || updateMode == MediaTrackUpdateMode.never) return;
    final kind = this.kind(mediaId);
    if (kind == MediaKind.movie && updateMode == MediaTrackUpdateMode.always) {
      final rewatched = tracks(mediaId)
          .where((t) => t.tracker != null && service.isLoggedIn(t.tracker!) && TvTrackRules.isMovieRewatch(t))
          .toList();
      if (rewatched.isNotEmpty) await addPlays(rewatched);
    }
    final plan = await plannedChanges(mediaId, sourceNumber: sourceNumber, season: season);
    if (plan == null) return;
    if (updateMode == MediaTrackUpdateMode.ask) {
      final trackers = [for (final c in plan.changes) c.$2.tracker!];
      final names = trackers.map((t) => t.title).join(' & ');
      final question = kind == MediaKind.anime || kind == MediaKind.other
          ? currentL10n().mediaUpdateToEpisode(names, plan.episode)
          : TvTrackRules.askMessage(trackers, kind, plan.episode);
      toasts.show(
        question,
        style: MediaTrackToastStyle.question,
        actionTitle: currentL10n().mediaUpdate,
        action: () => apply(plan.changes, mediaId: mediaId, episode: plan.episode, kind: kind),
      );
      return;
    }
    await apply(plan.changes, mediaId: mediaId, episode: plan.episode, kind: kind);
  }

  /// Saves the changes here, sends them, and says how it went: one merged toast with Undo for the ones that went
  /// through, and one that stays for those that didn't.
  Future<void> apply(
    List<(MediaTrackRecord, MediaTrackRecord)> changes, {
    required int mediaId,
    required int episode,
    MediaKind kind = MediaKind.anime,
  }) async {
    final time = now();
    for (final (_, updated) in changes) {
      media.saveTrack(updated);
      store.update(mediaId, updated.trackerId, (m) => m.localUpdatedAt = time);
    }
    bump();
    final sent = <MediaTracker>[];
    final failed = <(MediaTracker, MediaTrackFailure)>[];
    for (final (_, updated) in changes) {
      final tracker = updated.tracker;
      if (tracker == null) continue;
      final failure = await push(updated);
      if (failure != null) {
        failed.add((tracker, failure));
      } else {
        sent.add(tracker);
      }
    }
    if (sent.isNotEmpty) {
      final completed = changes.any((c) => c.$2.animeStatus == AnimeStatus.completed && c.$1.animeStatus != AnimeStatus.completed);
      final undoRecord = UndoRecord(
        mediaId: mediaId,
        previous: [for (final c in changes) if (c.$1.tracker != null && sent.contains(c.$1.tracker)) c.$1],
      );
      final message = kind == MediaKind.tv || kind == MediaKind.movie
          ? TvTrackRules.updatedMessage(sent, kind, episode)
          : MediaTrackRules.updatedMessage(sent, episode: episode, completed: completed);
      toasts.show(message, style: MediaTrackToastStyle.success, actionTitle: currentL10n().mediaUndo, action: () => undo(undoRecord));
    }
    if (failed.isNotEmpty) showFailure(failed, mediaId: mediaId);
  }

  void showFailure(List<(MediaTracker, MediaTrackFailure)> failed, {required int mediaId}) {
    final names = failed.map((f) => f.$1.title).join(' & ');
    final login = failed.where((f) => f.$2 is LoginFailure).firstOrNull;
    if (login != null) {
      toasts.show(currentL10n().mediaCouldNotUpdateLogIn(names, login.$1.title), style: MediaTrackToastStyle.failure);
    } else if (failed.every((f) => f.$2 is TransientFailure)) {
      toasts.show(currentL10n().mediaCouldNotUpdateOffline(names), style: MediaTrackToastStyle.failure);
    } else {
      final reason = failed.first.$2.message;
      toasts.show(
        currentL10n().mediaCouldNotUpdateReason(names, reason),
        style: MediaTrackToastStyle.failure,
        actionTitle: currentL10n().commonRetry,
        action: () async {
          for (final (tracker, _) in failed) {
            await retry(mediaId, tracker.id);
          }
        },
      );
    }
  }

  /// Puts the rows back as they were and sends them, bypassing forward-only. Dates the episode set are cleared on
  /// the tracker too.
  Future<void> undo(UndoRecord record) async {
    final current = tracks(record.mediaId);
    final restored = <MediaTracker>[];
    for (final previous in record.previous) {
      var outgoing = previous;
      final latest = current.where((t) => t.trackerId == previous.trackerId).firstOrNull;
      if (latest != null) {
        outgoing = outgoing.edit(
          startDate: previous.startDate <= 0 && latest.startDate > 0 ? -1 : null,
          finishDate: previous.finishDate <= 0 && latest.finishDate > 0 ? -1 : null,
          libraryId: latest.libraryId ?? previous.libraryId,
        );
      }
      media.saveTrack(previous);
      store.update(record.mediaId, previous.trackerId, (m) => m.localUpdatedAt = now());
      if (await push(outgoing) == null && previous.tracker != null) restored.add(previous.tracker!);
    }
    bump();
    if (restored.isNotEmpty) {
      toasts.show(currentL10n().mediaUndoneOn(restored.map((t) => t.title).join(' & ')), style: MediaTrackToastStyle.success);
    }
  }

  // MARK: First play

  /// When a title starts playing with nothing linked: "Track on AniList?". Track binds it from its ids, or asks its
  /// page for the search sheet. Asked once per title.
  Future<void> playbackStarted(int mediaId, {required bool incognito}) async {
    if (incognito || updateMode == MediaTrackUpdateMode.never || store.data.promptDismissed.contains(mediaId)) return;
    final trackers = loggedInTrackers(kind(mediaId));
    if (trackers.isEmpty || tracks(mediaId).isNotEmpty) return;
    final name = trackers.length == 1 ? trackers.first.title : trackers.map((t) => t.shortName).join(' & ');
    // Asked once per title, whatever the answer.
    store.dismissPrompt(mediaId);
    toasts.show(
      currentL10n().mediaTrackOn(name),
      style: MediaTrackToastStyle.question,
      actionTitle: currentL10n().mediaTrack,
      action: () async {
        final bound = await autoBind(mediaId);
        if (bound.isEmpty) {
          sheetRequest.value = mediaId;
          toasts.show(currentL10n().mediaPickEntryLater, style: MediaTrackToastStyle.success);
        } else {
          toasts.show(currentL10n().mediaTrackingOn(bound.map((t) => t.title).join(' & ')), style: MediaTrackToastStyle.success);
        }
      },
    );
  }

  // MARK: Movies & TV

  Future<MediaTrackRecord> _bindTv(TrackerMedia result, {required int mediaId, required MediaKind kind}) async {
    var track = MediaTrackRecord(
      mediaId: mediaId,
      trackerId: result.tracker.id,
      remoteId: result.id,
      title: result.title,
      remoteUrl: result.url,
      totalEpisodes: kind == MediaKind.movie ? 1 : 0,
    );
    final existing = await service.tv.entry(result.tracker, result.id, kind);
    if (existing != null) {
      track = existing.applyTo(track);
      if (track.title.isEmpty) track = track.edit(title: result.title);
      store.update(mediaId, result.tracker.id, (m) {
        m.remoteUpdatedAt = existing.updatedAt;
        m.airing = existing.airing;
      });
    } else {
      final watched = watchedEpisode(mediaId, entryCount: 0);
      final time = now();
      final watchedStatus = kind == MediaKind.movie ? AnimeStatus.completed : AnimeStatus.watching;
      track = track.edit(
        lastEpisodeSeen: watched.toDouble(),
        status: (watched > 0 ? watchedStatus : AnimeStatus.planToWatch).value,
        startDate: watched > 0 ? time : null,
        finishDate: watched > 0 && kind == MediaKind.movie ? time : null,
      );
      track = (await service.save(track)).track;
    }
    track = media.saveTrack(track);
    media.setExternalIds(mediaId, {result.tracker == MediaTracker.trakt ? 'trakt' : 'simkl': '${result.id}'});
    markSynced(mediaId, result.tracker.id);
    bump();
    return track;
  }

  /// Binds each tracker from the title's IMDb / TMDB / TVDB ids; empty means the search sheet is needed.
  Future<List<MediaTracker>> _autoBindTv(
    int mediaId, {
    required MediaKind kind,
    required List<MediaTracker> trackers,
    required Map<String, String> ids,
  }) async {
    final done = <MediaTracker>[];
    for (final tracker in trackers) {
      TrackerMedia? found;
      try {
        found = await service.tv.lookup(tracker, kind, ids);
      } on Object {
        found = null;
      }
      if (found == null) continue;
      var candidate = found;
      if (candidate.title.isEmpty) {
        final title = media.byId(mediaId)?.title;
        if (title != null) candidate = candidate.copyWith(title: title);
      }
      try {
        await _bindTv(candidate, mediaId: mediaId, kind: kind);
        done.add(tracker);
      } on Object {
        // Left for the search sheet.
      }
    }
    return done;
  }

  /// The tracking sheet's search: anime trackers as they are; Trakt and Simkl first look the title up by its IMDb id
  /// (when [lookUp]), then search by text, keeping only results of the title's kind.
  Future<List<TrackerMedia>> search(String query, {required MediaTracker tracker, required int mediaId, required bool lookUp}) async {
    final kind = this.kind(mediaId);
    if (!tracker.isTv) return service.search(query, tracker);
    final results = <TrackerMedia>[];
    if (lookUp) {
      try {
        final found = await service.tv.lookup(tracker, kind, await externalIds(mediaId));
        if (found != null) results.add(found);
      } on Object {
        // Falls back to the text search.
      }
    }
    final wantedFormat = kind == MediaKind.movie ? 'Movie' : 'TV';
    for (final result in await service.search(query, tracker)) {
      if (result.format == wantedFormat && !results.any((r) => r.id == result.id)) results.add(result);
    }
    // A lookup gives only the id: show it with the first search hit's details when they match.
    if (results.isNotEmpty && results.first.title.isEmpty) {
      final first = results.first;
      final detailed = results.skip(1).where((r) => r.id == first.id).firstOrNull;
      results[0] = detailed ?? first.copyWith(title: query);
    }
    return results;
  }

  /// A scrobble from the player ([ScrobblePolicy] decides which): only in Always mode and never in incognito.
  /// Failures are ignored, since the history sync covers the watched state.
  Future<void> scrobble(
    int mediaId, {
    required double sourceNumber,
    int? season,
    required ScrobbleAction action,
    required double progress,
    required bool incognito,
  }) async {
    if (incognito || updateMode != MediaTrackUpdateMode.always) return;
    final kind = this.kind(mediaId);
    final code = TvEpisodeCode.of(kind, number: sourceNumber, season: season);
    if (code == null) return;
    for (final track in tracks(mediaId)) {
      final tracker = track.tracker;
      if (tracker == null || !tracker.isTv || !service.isLoggedIn(tracker)) continue;
      try {
        await service.tv.scrobble(track, action, code, progress);
      } on Object {
        // The history sync covers it.
      }
    }
  }

  /// A rewatched movie (already Completed): one more play on each tracker, with "Watched again · Undo".
  Future<void> addPlays(List<MediaTrackRecord> rewatched) async {
    final sent = <MediaTrackRecord>[];
    final failed = <MediaTracker>[];
    for (final track in rewatched) {
      final tracker = track.tracker;
      if (tracker == null) continue;
      try {
        await service.tv.addPlay(track);
        sent.add(track);
      } on Object {
        failed.add(tracker);
      }
    }
    final sentTrackers = [for (final t in sent) t.tracker!];
    if (sentTrackers.isNotEmpty) {
      toasts.show(
        TvTrackRules.watchedAgainMessage(sentTrackers),
        style: MediaTrackToastStyle.success,
        actionTitle: currentL10n().mediaUndo,
        action: () async {
          for (final track in sent) {
            try {
              await service.tv.removeLastPlay(track);
            } on Object {
              // Nothing more to take back.
            }
          }
          toasts.show(currentL10n().mediaUndoneOn(TvTrackRules.names(sentTrackers)), style: MediaTrackToastStyle.success);
        },
      );
    }
    if (failed.isNotEmpty) {
      toasts.show(currentL10n().mediaCouldNotUpdate(TvTrackRules.names(failed)), style: MediaTrackToastStyle.failure);
    }
  }
}

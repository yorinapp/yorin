/// What the media tracking needs from the trackers and ani.zip (port of `AnimeTrackerService.swift`). The live one
/// goes through the tracking logins (token refresh, expired logins) and the Trakt / Simkl clients; tests pass fakes.
library;

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import 'ani_zip.dart';
import 'anime_apis.dart';
import 'media_track_rules.dart';
import 'scrobble_policy.dart';
import 'simkl_client.dart';
import 'tracker_logins.dart';
import 'tracker_models.dart';
import 'trakt_client.dart';
import '../../l10n/l10n.dart';

/// The row as saved (list id filled in) and the tracker's update time.
typedef SavedTrack = ({MediaTrackRecord track, Millis updatedAt});

/// What the Movies & TV tracking needs beyond the anime calls. The defaults do nothing.
abstract class TvTrackerService {
  const TvTrackerService();

  bool isLoggedIn(MediaTracker tracker) => false;

  /// The tracker's item for these external ids (`imdb`, `tmdb`, `tvdb`, `trakt`, `simkl`), null when unknown.
  Future<TrackerMedia?> lookup(MediaTracker tracker, MediaKind kind, Map<String, String> ids) async => null;

  /// The user's state for a Trakt / Simkl id of a kind, null when it isn't tracked there.
  Future<RemoteEntry?> entry(MediaTracker tracker, int remoteId, MediaKind kind) async => null;

  Future<List<TrackerMedia>> search(String query, MediaTracker tracker) async => const [];

  Future<SavedTrack> save(MediaTrackRecord track) async => throw TrackerApiError(currentL10n().mediaTrackerNoMovies);

  Future<void> remove(MediaTrackRecord track) async {}

  Future<void> scrobble(MediaTrackRecord track, ScrobbleAction action, int code, double progress) async {}

  /// A rewatched movie's extra play, and its Undo.
  Future<void> addPlay(MediaTrackRecord track) async {}

  Future<void> removeLastPlay(MediaTrackRecord track) async {}

  /// Whether anything changed on the tracker since the last pull (`last_activities`).
  Future<bool> hasRemoteChanges(MediaTracker tracker) async => true;
}

class NoTvTrackerService extends TvTrackerService {
  const NoTvTrackerService();
}

/// Trakt and Simkl, with their logins (`TVTracking`).
class LiveTvTracker extends TvTrackerService {
  LiveTvTracker({required this.trakt, required this.simkl});

  final TraktClient trakt;
  final SimklClient simkl;

  @override
  bool isLoggedIn(MediaTracker tracker) => switch (tracker) {
        MediaTracker.trakt => trakt.isLoggedIn,
        MediaTracker.simkl => simkl.isLoggedIn,
        _ => false,
      };

  /// The kind a stored link is for, from its URL.
  static MediaKind kindOf(MediaTrackRecord track) => track.trackerId == MediaTracker.simkl.id
      ? SimklRequests.kindOfUrl(track.remoteUrl)
      : TraktRequests.kindOfUrl(track.remoteUrl);

  @override
  Future<List<TrackerMedia>> search(String query, MediaTracker tracker) async => switch (tracker) {
        MediaTracker.trakt => [for (final item in await trakt.search(query)) item.searchResult],
        MediaTracker.simkl => simkl.search(query),
        _ => const [],
      };

  @override
  Future<TrackerMedia?> lookup(MediaTracker tracker, MediaKind kind, Map<String, String> ids) async => switch (tracker) {
        MediaTracker.trakt => (await trakt.lookup(kind: kind, ids: ids))?.searchResult,
        MediaTracker.simkl => simkl.lookup(kind: kind, ids: ids),
        _ => null,
      };

  @override
  Future<RemoteEntry?> entry(MediaTracker tracker, int remoteId, MediaKind kind) async => switch (tracker) {
        MediaTracker.trakt => trakt.entry(traktId: remoteId, kind: kind),
        MediaTracker.simkl => simkl.entry(simklId: remoteId, kind: kind),
        _ => null,
      };

  @override
  Future<SavedTrack> save(MediaTrackRecord track) async => switch (track.tracker) {
        MediaTracker.trakt => (track: track, updatedAt: await trakt.save(track)),
        MediaTracker.simkl => (track: track, updatedAt: await simkl.save(track)),
        _ => throw TrackerApiError(currentL10n().mediaTrackerNoMovies),
      };

  @override
  Future<void> remove(MediaTrackRecord track) async {
    switch (track.tracker) {
      case MediaTracker.trakt:
        await trakt.remove(track);
      case MediaTracker.simkl:
        await simkl.remove(track);
      default:
        break;
    }
  }

  @override
  Future<void> scrobble(MediaTrackRecord track, ScrobbleAction action, int code, double progress) async {
    switch (track.tracker) {
      case MediaTracker.trakt:
        await trakt.scrobble(track, action, code, progress);
      case MediaTracker.simkl:
        await simkl.scrobble(track, action, code, progress);
      default:
        break;
    }
  }

  @override
  Future<void> addPlay(MediaTrackRecord track) async {
    switch (track.tracker) {
      case MediaTracker.trakt:
        await trakt.addPlay(track);
      case MediaTracker.simkl:
        await simkl.addPlay(track);
      default:
        break;
    }
  }

  /// Undo of a play; Simkl only moved its watch date, so there is nothing to take back.
  @override
  Future<void> removeLastPlay(MediaTrackRecord track) async {
    if (track.tracker == MediaTracker.trakt) await trakt.removeLastPlay(track);
  }

  @override
  Future<bool> hasRemoteChanges(MediaTracker tracker) async => switch (tracker) {
        MediaTracker.trakt => trakt.hasRemoteChanges(),
        MediaTracker.simkl => simkl.hasRemoteChanges(),
        _ => true,
      };
}

abstract class AnimeTrackerService {
  const AnimeTrackerService();

  bool isLoggedIn(MediaTracker tracker);

  Future<List<TrackerMedia>> search(String query, MediaTracker tracker);

  /// The user's entry for an anime id on the tracker, null when it isn't on their list.
  Future<RemoteEntry?> findEntry(int animeId, MediaTracker tracker);

  /// A linked entry as the tracker has it now, null when it was removed there.
  Future<RemoteEntry?> entry(MediaTrackRecord track);

  /// Adds or updates; returns the row as saved (list id filled in) and the tracker's update time.
  Future<SavedTrack> save(MediaTrackRecord track);

  Future<void> remove(MediaTrackRecord track);

  /// The user's whole anime list.
  Future<List<RemoteEntry>> list(MediaTracker tracker);

  /// ani.zip's ids and episode map for an anime with these ids.
  Future<AniZipMappings?> mappings(Map<String, String> ids);

  /// The AniList anime for an AniList or MAL id (public, no login), for auto-binding.
  Future<AniListAnime?> aniListAnime({int? id, int? malId});

  AniListScoreFormat get aniListScoreFormat;

  /// Trakt and Simkl's extra calls. [search], [entry], [save] and [remove] above route them too.
  TvTrackerService get tv;
}

class LiveAnimeTrackerService extends AnimeTrackerService {
  LiveAnimeTrackerService({
    required this.logins,
    required this.caller,
    required this.aniZip,
    required this.tv,
  })  : _aniList = AniListAnimeApi(caller),
        _mal = MalAnimeApi(caller),
        _kitsu = KitsuAnimeApi(caller);

  final TrackerLogins logins;
  final TrackerCaller caller;
  final AniZipClient aniZip;
  @override
  final TvTrackerService tv;
  final AniListAnimeApi _aniList;
  final MalAnimeApi _mal;
  final KitsuAnimeApi _kitsu;

  @override
  bool isLoggedIn(MediaTracker tracker) => tracker.isTv ? tv.isLoggedIn(tracker) : logins.isLoggedIn(tracker);

  @override
  AniListScoreFormat get aniListScoreFormat => logins.aniListScoreFormat;

  int? get _aniListUserId => int.tryParse(logins.userId(MediaTracker.aniList) ?? '');

  String? get _kitsuUserId => logins.userId(MediaTracker.kitsu);

  @override
  Future<List<TrackerMedia>> search(String query, MediaTracker tracker) async => switch (tracker) {
        MediaTracker.aniList => _aniList.search(query),
        MediaTracker.myAnimeList => _mal.search(query),
        MediaTracker.kitsu => _kitsu.search(query),
        MediaTracker.trakt || MediaTracker.simkl => tv.search(query, tracker),
      };

  @override
  Future<RemoteEntry?> findEntry(int animeId, MediaTracker tracker) async {
    switch (tracker) {
      case MediaTracker.aniList:
        final userId = _aniListUserId;
        if (userId == null) throw const NotLoggedInError();
        return _aniList.entry(mediaId: animeId, userId: userId);
      case MediaTracker.myAnimeList:
        return (await _mal.entry(animeId)).entry;
      case MediaTracker.kitsu:
        final userId = _kitsuUserId;
        if (userId == null) throw const NotLoggedInError();
        return _kitsu.findEntry(animeId: animeId, userId: userId);
      default:
        return null;
    }
  }

  @override
  Future<RemoteEntry?> entry(MediaTrackRecord track) async {
    final tracker = track.tracker;
    switch (tracker) {
      case null:
        return null;
      case MediaTracker.trakt || MediaTracker.simkl:
        return tv.entry(tracker, track.remoteId, LiveTvTracker.kindOf(track));
      case MediaTracker.kitsu:
        return _kitsu.entry(track.libraryId ?? track.remoteId);
      default:
        return findEntry(track.remoteId, tracker);
    }
  }

  @override
  Future<SavedTrack> save(MediaTrackRecord track) async {
    switch (track.tracker) {
      case MediaTracker.trakt || MediaTracker.simkl:
        return tv.save(track);
      case MediaTracker.aniList:
        final saved = await _aniList.save(track);
        return (track: track.edit(libraryId: saved.listId), updatedAt: saved.updatedAt);
      case MediaTracker.myAnimeList:
        final saved = await _mal.update(track);
        // Keep dates being cleared (-1) as they were sent; MAL echoes an empty date.
        final applied = saved.appliedTo(track).edit(startDate: track.startDate, finishDate: track.finishDate);
        return (track: applied, updatedAt: millisFromIsoDateTime(saved.updatedAt));
      case MediaTracker.kitsu:
        var current = track;
        if (current.libraryId == null || current.libraryId == 0) {
          final userId = _kitsuUserId;
          if (userId == null) throw const NotLoggedInError();
          final animeId = current.kitsuAnimeId ?? current.remoteId;
          final libraryId = await _kitsu.add(current, animeId: animeId, userId: userId);
          current = current.edit(libraryId: libraryId, remoteId: libraryId, remoteUrl: KitsuAnimeApi.animeUrl(animeId));
        }
        await _kitsu.update(current);
        return (track: current, updatedAt: nowMillis());
      case null:
        throw TrackerApiError(currentL10n().mediaTrackerNoAnimeLists);
    }
  }

  @override
  Future<void> remove(MediaTrackRecord track) async {
    switch (track.tracker) {
      case MediaTracker.trakt || MediaTracker.simkl:
        await tv.remove(track);
      case MediaTracker.aniList:
        final listId = track.libraryId;
        if (listId != null) await _aniList.remove(listId);
      case MediaTracker.myAnimeList:
        await _mal.remove(track.remoteId);
      case MediaTracker.kitsu:
        await _kitsu.remove(track.libraryId ?? track.remoteId);
      case null:
        break;
    }
  }

  @override
  Future<List<RemoteEntry>> list(MediaTracker tracker) async {
    switch (tracker) {
      case MediaTracker.aniList:
        final userId = _aniListUserId;
        if (userId == null) throw const NotLoggedInError();
        return _aniList.list(userId);
      case MediaTracker.myAnimeList:
        return _mal.list();
      default:
        throw TrackerApiError(currentL10n().mediaImportWorksWith);
    }
  }

  @override
  Future<AniZipMappings?> mappings(Map<String, String> ids) => aniZip.mappings(ids);

  @override
  Future<AniListAnime?> aniListAnime({int? id, int? malId}) => _aniList.anime(id: id, malId: malId);
}

/// MAL's `updated_at` ("2020-01-05T12:00:00+00:00") as milliseconds.
Millis millisFromIsoDateTime(String? text) => text == null ? 0 : (DateTime.tryParse(text)?.millisecondsSinceEpoch ?? 0);

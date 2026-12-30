/// Simkl for Movies & TV: device-code login, history sync, lists, ratings, scrobbles (ports of
/// `TV/SimklClient.swift` and `TV/SimklRequests.swift`). The token is in secure storage; the sync bookkeeping is in
/// the preferences.
library;

import 'dart:convert';

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import 'scrobble_policy.dart';
import 'tracker_http.dart';
import 'tracker_models.dart';
import 'tracker_scope.dart';
import 'tracker_storage.dart';
import 'trakt_client.dart';
import '../../l10n/l10n.dart';

class SimklDeviceCode {
  const SimklDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.expiresIn,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUrl;
  final int expiresIn;
  final int interval;
}

/// One device-code poll's answer.
sealed class SimklPoll {
  const SimklPoll();
}

class SimklToken extends SimklPoll {
  const SimklToken(this.token);
  final String token;
}

class SimklPending extends SimklPoll {
  const SimklPending();
}

class SimklSlowDown extends SimklPoll {
  const SimklSlowDown();
}

class SimklExpired extends SimklPoll {
  const SimklExpired();
}

class SimklDenied extends SimklPoll {
  const SimklDenied();
}

class SimklWatched {
  const SimklWatched({
    required this.simklId,
    this.list,
    this.aired = const [],
    this.watched = const {},
    this.toBeAired = 0,
    this.total = 0,
    this.lastWatchedAt = 0,
  });

  final int simklId;

  /// `watching`, `completed`, `hold`, `dropped`, `plantowatch`.
  final String? list;
  final List<int> aired;
  final Set<int> watched;
  final int toBeAired;
  final int total;
  final Millis lastWatchedAt;
}

class SimklListItem {
  const SimklListItem({
    required this.simklId,
    required this.kind,
    required this.title,
    this.year,
    required this.ids,
    required this.status,
  });

  final int simklId;
  final MediaKind kind;
  final String title;
  final int? year;
  final Map<String, String> ids;
  final AnimeStatus status;
}

abstract final class SimklRequests {
  static const clientId = 'bea5702c4608d728052096ea3e16018078ca0af4ac9845a1098596bda9bca096';
  static const api = 'https://api.simkl.com';
  static const appName = 'yorin';

  /// Simkl wants the client id and the app's name and version on every call, and the token on the user's.
  static TrackerRequest authorized(TrackerRequest request, {String? token, String version = '1.0'}) {
    final query = {
      for (final e in request.url.queryParameters.entries)
        if (!['client_id', 'app-name', 'app-version'].contains(e.key)) e.key: e.value,
      'client_id': clientId,
      'app-name': appName,
      'app-version': version,
    };
    final path = request.url.path;
    final isPublic = path.startsWith('/oauth') || path.startsWith('/search/');
    return TrackerRequest(
      request.method,
      request.url.replace(queryParameters: query),
      headers: {
        ...request.headers,
        'simkl-api-key': clientId,
        'Content-Type': 'application/json',
        if (token != null && !isPublic) 'Authorization': 'Bearer $token',
      },
      json: request.json,
      form: request.form,
    );
  }

  // MARK: Device login (OAuth 2.0, RFC 8628)

  static TrackerRequest deviceCode() => TrackerRequest.postJson('$api/oauth2/device', {'client_id': clientId});

  static SimklDeviceCode parseDeviceCode(TrackerResponse response) {
    final root = response.object;
    final device = jsonString(root['device_code']);
    final code = jsonString(root['user_code']);
    if (device == null || code == null) {
      throw TrackerApiError(
        jsonString(root['message']) ?? jsonString(root['error_description']) ?? currentL10n().mediaSimklNoCode,
      );
    }
    String? url;
    for (final key in ['verification_uri_complete', 'verification_uri', 'verification_url']) {
      final value = jsonString(root[key]);
      if (value != null && value.isNotEmpty) {
        url = value;
        break;
      }
    }
    return SimklDeviceCode(
      deviceCode: device,
      userCode: code,
      verificationUrl: url ?? 'https://simkl.com/pin',
      expiresIn: jsonInt(root['expires_in']) ?? 900,
      interval: jsonInt(root['interval']) ?? 5,
    );
  }

  static TrackerRequest pollToken(String deviceCode) => TrackerRequest.postJson('$api/oauth2/token', {
        'client_id': clientId,
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        'device_code': deviceCode,
      });

  static SimklPoll parsePoll(TrackerResponse response) {
    final root = response.object;
    switch (jsonString(root['error'])) {
      case 'authorization_pending':
        return const SimklPending();
      case 'slow_down':
        return const SimklSlowDown();
      case 'expired_token':
        return const SimklExpired();
      case 'access_denied':
        return const SimklDenied();
    }
    final token = jsonString(root['access_token']);
    if (response.ok && token != null && token.isNotEmpty) return SimklToken(token);
    throw TrackerApiError(
      jsonString(root['error_description']) ?? jsonString(root['message']) ?? currentL10n().mediaTrackerReturnedHttp('Simkl', response.status),
    );
  }

  static TrackerRequest settings() => TrackerRequest.get('$api/users/settings');

  static String? parseUsername(TrackerResponse response) =>
      jsonString(jsonMap(response.object['user'])?['name']);

  static TrackerRequest activities() => TrackerRequest.get('$api/sync/activities');

  static String? parseActivity(TrackerResponse response) => jsonString(response.object['all']);

  // MARK: Reading

  static TrackerRequest watched(Map<String, String> ids, {required bool episodes}) {
    final idObject = <String, Object?>{
      for (final e in ids.entries) e.key: e.key != 'imdb' && int.tryParse(e.value) != null ? int.parse(e.value) : e.value,
    };
    return TrackerRequest.postJson('$api/sync/watched${episodes ? '?extended=episodes' : ''}', [
      {'ids': idObject},
    ]);
  }

  static SimklWatched? parseWatched(TrackerResponse response, MediaKind kind) {
    final row = response.array.firstOrNull;
    if (row == null || row['result'] == 'not_found') return null;
    final simkl = jsonInt(row['simkl']) ?? jsonInt(jsonMap(row['ids'])?['simkl']);
    if (simkl == null) return null;
    final aired = <int>{};
    final watched = <int>{};
    for (final season in jsonMaps(row['seasons'])) {
      final number = jsonInt(season['number']) ?? 1;
      if (number < 1 && kind != MediaKind.anime) continue;
      for (final episode in jsonMaps(season['episodes'])) {
        final episodeNumber = jsonInt(episode['number']);
        if (episodeNumber == null) continue;
        final code = kind == MediaKind.anime ? episodeNumber : TvEpisodeCode.encode(season: number, episode: episodeNumber);
        if (jsonBool(episode['aired']) != false) aired.add(code);
        if (jsonBool(episode['watched']) == true) watched.add(code);
      }
    }
    return SimklWatched(
      simklId: simkl,
      list: jsonString(row['list']),
      aired: aired.toList()..sort(),
      watched: watched,
      toBeAired: jsonInt(row['episodes_to_be_aired']) ?? 0,
      total: jsonInt(row['episodes_total']) ?? 0,
      lastWatchedAt: TraktRequests.time(jsonString(row['last_watched_at'])),
    );
  }

  static RemoteEntry? entry(SimklWatched watched, MediaKind kind, {String title = ''}) {
    final status = SimklRequests.status(watched.list) ?? (watched.watched.isEmpty ? null : AnimeStatus.watching);
    if (status == null) return null;
    final progress = switch (kind) {
      MediaKind.movie => status == AnimeStatus.completed || watched.lastWatchedAt > 0 ? 1 : 0,
      _ => watched.watched.isEmpty ? 0 : watched.watched.reduce((a, b) => a > b ? a : b),
    };
    final total = switch (kind) {
      MediaKind.movie => 1,
      MediaKind.anime => watched.total,
      _ => watched.toBeAired == 0 && watched.aired.isNotEmpty ? watched.aired.last : 0,
    };
    return RemoteEntry(
      tracker: MediaTracker.simkl,
      remoteId: watched.simklId,
      animeId: watched.simklId,
      title: title,
      progress: progress,
      totalEpisodes: total,
      status: status,
      score: -1,
      startDate: -1,
      finishDate: -1,
      updatedAt: watched.lastWatchedAt,
      url: webUrl(kind, watched.simklId),
      airing: kind == MediaKind.tv ? watched.toBeAired > 0 : null,
    );
  }

  static TrackerRequest search(MediaKind kind, String query) => TrackerRequest(
        'GET',
        Uri.parse('$api/search/${searchType(kind)}').replace(queryParameters: {'q': query, 'extended': 'full'}),
      );

  static List<TrackerMedia> parseSearch(TrackerResponse response, MediaKind kind) {
    final out = <TrackerMedia>[];
    for (final row in response.array) {
      final ids = jsonMap(row['ids']);
      final id = jsonInt(ids?['simkl_id']) ?? jsonInt(ids?['simkl']);
      if (id == null) continue;
      final poster = jsonString(row['poster']);
      out.add(TrackerMedia(
        tracker: MediaTracker.simkl,
        id: id,
        title: jsonString(row['title']) ?? '',
        cover: poster == null ? null : 'https://simkl.in/posters/${poster}_m.jpg',
        format: kind == MediaKind.movie ? 'Movie' : 'TV',
        url: webUrl(kind, id),
        year: jsonInt(row['year']),
        altTitles: [
          ?jsonString(row['title_en']),
          ?jsonString(row['title_romaji']),
        ],
      ));
    }
    return out;
  }

  static TrackerRequest allItems(MediaKind kind, String status) =>
      TrackerRequest.get('$api/sync/all-items/${plural(kind)}/$status');

  static List<SimklListItem> parseAllItems(TrackerResponse response, MediaKind kind) {
    final out = <SimklListItem>[];
    for (final row in jsonMaps(response.object[plural(kind)])) {
      final item = jsonMap(row['show'] ?? row['movie'] ?? row['anime']);
      final ids = jsonMap(item?['ids']);
      final simkl = jsonInt(ids?['simkl']);
      if (item == null || ids == null || simkl == null) continue;
      final external = {'simkl': '$simkl'};
      for (final key in ['imdb', 'tmdb', 'tvdb']) {
        final value = jsonString(ids[key]);
        if (value != null && value.isNotEmpty) external[key] = value;
      }
      out.add(SimklListItem(
        simklId: simkl,
        kind: kind,
        title: jsonString(item['title']) ?? '',
        year: jsonInt(item['year']),
        ids: external,
        status: status(jsonString(row['status'])) ?? AnimeStatus.watching,
      ));
    }
    return out;
  }

  // MARK: Writing

  static TrackerRequest addHistory(MediaKind kind, int simklId, {List<int> codes = const [], String? status, Millis? watchedAt}) =>
      TrackerRequest.postJson(
        '$api/sync/history',
        historyBody(kind, simklId, codes: codes, status: status, watchedAt: watchedAt),
      );

  static TrackerRequest removeHistory(MediaKind kind, int simklId, {List<int> codes = const []}) =>
      TrackerRequest.postJson('$api/sync/history/remove', historyBody(kind, simklId, codes: codes));

  static Map<String, Object?> historyBody(
    MediaKind kind,
    int simklId, {
    List<int> codes = const [],
    String? status,
    Millis? watchedAt,
  }) {
    final entry = <String, Object?>{
      'ids': {'simkl': simklId},
      'status': ?status,
      if (watchedAt != null) 'watched_at': TraktRequests.iso(watchedAt),
    };
    if (kind == MediaKind.anime && codes.isNotEmpty) {
      entry['episodes'] = [for (final c in [...codes]..sort()) {'number': c}];
    } else if (kind != MediaKind.movie && codes.isNotEmpty) {
      entry['seasons'] = [
        for (final season in TvTrackRules.bySeason(codes))
          {
            'number': season.season,
            'episodes': [for (final n in season.episodes) {'number': n}],
          },
      ];
    }
    return {
      kind == MediaKind.movie ? 'movies' : 'shows': [entry],
    };
  }

  static TrackerRequest addToList(MediaKind kind, int simklId, String list) =>
      TrackerRequest.postJson('$api/sync/add-to-list', {
        kind == MediaKind.movie ? 'movies' : 'shows': [
          {'to': list, 'ids': {'simkl': simklId}},
        ],
      });

  static TrackerRequest rate(MediaKind kind, int simklId, int rating) => TrackerRequest.postJson('$api/sync/ratings', {
        plural(kind): [
          {'rating': rating.clamp(1, 10), 'ids': {'simkl': simklId}},
        ],
      });

  static TrackerRequest removeRating(MediaKind kind, int simklId) => TrackerRequest.postJson('$api/sync/ratings/remove', {
        plural(kind): [
          {'ids': {'simkl': simklId}},
        ],
      });

  static TrackerRequest removeAll(MediaKind kind, int simklId) => removeHistory(kind, simklId);

  static TrackerRequest scrobble(ScrobbleAction action, MediaKind kind, int simklId, int code, double progress) {
    final body = <String, Object?>{'progress': (progress.clamp(0, 100) * 100).round() / 100};
    switch (kind) {
      case MediaKind.movie:
        body['movie'] = {'ids': {'simkl': simklId}};
      case MediaKind.anime:
        body['anime'] = {'ids': {'simkl': simklId}};
        body['episode'] = {'number': code};
      default:
        body['show'] = {'ids': {'simkl': simklId}};
        body['episode'] = {
          'season': TvEpisodeCode.season(code) < 1 ? 1 : TvEpisodeCode.season(code),
          'number': TvEpisodeCode.episode(code),
        };
    }
    return TrackerRequest.postJson('$api/scrobble/${action.name}', body);
  }

  static String listName(AnimeStatus status, MediaKind kind) => switch (status) {
        AnimeStatus.watching || AnimeStatus.rewatching => kind == MediaKind.movie ? 'plantowatch' : 'watching',
        AnimeStatus.completed => 'completed',
        AnimeStatus.onHold => kind == MediaKind.movie ? 'plantowatch' : 'hold',
        AnimeStatus.dropped => 'dropped',
        AnimeStatus.planToWatch => 'plantowatch',
      };

  static AnimeStatus? status(String? list) => switch (list) {
        'watching' => AnimeStatus.watching,
        'completed' => AnimeStatus.completed,
        'hold' => AnimeStatus.onHold,
        'dropped' => AnimeStatus.dropped,
        'plantowatch' => AnimeStatus.planToWatch,
        _ => null,
      };

  static String webUrl(MediaKind kind, int simklId) {
    final path = switch (kind) {
      MediaKind.movie => 'movies',
      MediaKind.anime => 'anime',
      _ => 'tv',
    };
    return 'https://simkl.com/$path/$simklId';
  }

  static MediaKind kindOfUrl(String url) {
    if (url.contains('/movies/')) return MediaKind.movie;
    return url.contains('/anime/') ? MediaKind.anime : MediaKind.tv;
  }

  static String plural(MediaKind kind) => switch (kind) {
        MediaKind.movie => 'movies',
        MediaKind.anime => 'anime',
        _ => 'shows',
      };

  static String searchType(MediaKind kind) => switch (kind) {
        MediaKind.movie => 'movie',
        MediaKind.anime => 'anime',
        _ => 'tv',
      };
}

/// What was last sent for a Simkl title, so an edit only sends the difference.
class SimklSynced {
  const SimklSynced({required this.progress, this.list, this.rating});

  factory SimklSynced.fromJson(Map<String, Object?> json) =>
      SimklSynced(progress: jsonInt(json['progress']) ?? 0, list: jsonString(json['list']), rating: jsonInt(json['rating']));

  final int progress;
  final String? list;
  final int? rating;

  Map<String, Object?> toJson() => {'progress': progress, 'list': list, 'rating': rating};
}

class SimklClient {
  SimklClient({
    required this.transport,
    required this.values,
    required this.secrets,
    Millis Function()? now,
    this.appVersion = '1.0',
    this.onExpired,
  }) : now = now ?? nowMillis;

  static const tokenKey = 'tracker.simkl.token';
  static const usernameKey = 'simkl_user_name';
  static const lastActivityKey = 'simkl_last_activity';
  static const syncedKey = 'simkl_synced';

  final TrackerTransport transport;
  final TrackerValues values;
  final TrackerSecrets secrets;
  final Millis Function() now;
  final String appVersion;
  void Function()? onExpired;

  String? _token;
  String? username;

  Future<void> load() async {
    _token = await secrets.read(tokenKey);
    username = values.getString(usernameKey);
  }

  bool get isLoggedIn => _token != null;

  Future<void> _setToken(String? token) async {
    _token = token;
    await secrets.write(tokenKey, token);
  }

  // MARK: Login

  Future<SimklDeviceCode> requestDeviceCode() async {
    final response = await rawCall(SimklRequests.deviceCode());
    return SimklRequests.parseDeviceCode(response);
  }

  /// One poll; a token logs in.
  Future<SimklPoll> pollDeviceCode(String deviceCode) async {
    final response = await rawCall(SimklRequests.pollToken(deviceCode));
    final result = SimklRequests.parsePoll(response);
    if (result is SimklToken) {
      await _setToken(result.token);
      try {
        final name = SimklRequests.parseUsername(await call(SimklRequests.settings()));
        if (name != null) {
          username = name;
          await values.setString(usernameKey, name);
        }
      } on TrackerError {
        // The name is cosmetic.
      }
    }
    return result;
  }

  Future<void> logOut() async {
    await _setToken(null);
    username = null;
    for (final key in [usernameKey, lastActivityKey, syncedKey]) {
      await values.setString(key, null);
    }
  }

  // MARK: Calls

  Future<TrackerResponse> rawCall(TrackerRequest request) async {
    final response = await transport(SimklRequests.authorized(request, token: _token, version: appVersion));
    if (response.status == 401 && _token != null && !request.url.path.startsWith('/oauth')) {
      await _setToken(null);
      onExpired?.call();
      throw const LoginExpiredError(MediaTracker.simkl);
    }
    if (response.status == 429) throw RateLimitedError(MediaTracker.simkl, retryAfter: response.retryAfter);
    return response.body.isEmpty ? TrackerResponse.text(response.status, '{}', headers: response.headers) : response;
  }

  Future<TrackerResponse> call(TrackerRequest request) async {
    final response = await rawCall(request);
    if (response.status == 401) throw const NotLoggedInError();
    if (!response.ok) throw TrackerApiError(currentL10n().mediaTrackerReturnedHttp('Simkl', response.status));
    return response;
  }

  void _requireLogin() {
    if (!isLoggedIn) throw const NotLoggedInError();
  }

  // MARK: Search and lookup

  Future<List<TrackerMedia>> search(String query) async {
    final results = <TrackerMedia>[];
    for (final kind in [MediaKind.tv, MediaKind.movie]) {
      try {
        results.addAll(SimklRequests.parseSearch(await call(SimklRequests.search(kind, query)), kind));
      } on TrackerError {
        // One kind failing leaves the other's results.
      }
    }
    return results;
  }

  TrackerMedia _media(int id, MediaKind kind, int total) => TrackerMedia(
        tracker: MediaTracker.simkl,
        id: id,
        title: '',
        format: kind == MediaKind.movie ? 'Movie' : 'TV',
        chapters: total > 0 ? total : null,
        url: SimklRequests.webUrl(kind, id),
      );

  Future<TrackerMedia?> lookup({required MediaKind kind, required Map<String, String> ids}) async {
    _requireLogin();
    final simkl = int.tryParse(ids['simkl'] ?? '');
    if (simkl != null) return _media(simkl, kind, kind == MediaKind.movie ? 1 : 0);
    final usable = {
      for (final e in ids.entries)
        if (['imdb', 'tmdb', 'tvdb'].contains(e.key) && e.value.isNotEmpty) e.key: e.value,
    };
    if (usable.isEmpty) return null;
    final found = SimklRequests.parseWatched(await call(SimklRequests.watched(usable, episodes: false)), kind);
    return found == null ? null : _media(found.simklId, kind, kind == MediaKind.movie ? 1 : 0);
  }

  // MARK: Entries

  Future<SimklWatched?> _remote(int id, MediaKind kind) async {
    final response = await call(SimklRequests.watched({'simkl': '$id'}, episodes: kind != MediaKind.movie));
    return SimklRequests.parseWatched(response, kind);
  }

  Future<RemoteEntry?> entry({required int simklId, required MediaKind kind}) async {
    _requireLogin();
    final watched = await _remote(simklId, kind);
    if (watched == null) return null;
    final entry = SimklRequests.entry(watched, kind);
    if (entry == null) return null;
    final previous = synced(simklId);
    await _setSynced(simklId, SimklSynced(progress: entry.progress, list: watched.list, rating: previous?.rating));
    return entry;
  }

  /// Sends the row's state; returns when it was done.
  Future<Millis> save(MediaTrackRecord track) async {
    _requireLogin();
    final kind = SimklRequests.kindOfUrl(track.remoteUrl);
    final id = track.remoteId;
    final status = track.animeStatus;
    final list = SimklRequests.listName(status, kind);
    final previous = synced(id);
    final target = track.progress;
    final String? serverList;
    if (kind == MediaKind.movie) {
      serverList = await _syncMovie(id, watched: target >= 1, previous: previous);
    } else {
      serverList = await _syncShow(track, kind, previous: status == AnimeStatus.rewatching ? null : previous?.progress);
    }
    if (serverList != list) await call(SimklRequests.addToList(kind, id, list));
    final rating = TraktClient.personalScore(track.score);
    if (rating != previous?.rating) {
      if (rating != null) {
        await call(SimklRequests.rate(kind, id, rating));
      } else if (previous?.rating != null) {
        await call(SimklRequests.removeRating(kind, id));
      }
    }
    await _setSynced(id, SimklSynced(progress: target, list: list, rating: rating));
    return now();
  }

  Future<String?> _syncMovie(int id, {required bool watched, SimklSynced? previous}) async {
    if (watched && previous?.progress != 1) {
      await call(SimklRequests.addHistory(MediaKind.movie, id, watchedAt: now()));
      return 'completed';
    }
    if (!watched && previous?.progress == 1) {
      // A movie's history is the item itself: removing it takes it off the list too.
      await call(SimklRequests.removeHistory(MediaKind.movie, id));
      return null;
    }
    return previous?.list;
  }

  Future<String?> _syncShow(MediaTrackRecord track, MediaKind kind, {int? previous}) async {
    final id = track.remoteId;
    final target = track.progress;
    final remote = await _remote(id, kind);
    if (remote == null) throw TrackerApiError(currentL10n().mediaSimklUnknownTitle);
    var serverList = remote.list;
    final diff = TvTrackRules.historyDiff(aired: remote.aired, watched: remote.watched, previous: previous, target: target);
    if (diff.add.isNotEmpty) {
      await call(SimklRequests.addHistory(kind, id, codes: diff.add, watchedAt: now()));
      final finished = track.totalEpisodes > 0 && target >= track.totalEpisodes;
      serverList = finished ? 'completed' : 'watching';
    }
    if (diff.remove.isNotEmpty) await call(SimklRequests.removeHistory(kind, id, codes: diff.remove));
    return serverList;
  }

  Future<void> remove(MediaTrackRecord track) async {
    await call(SimklRequests.removeAll(SimklRequests.kindOfUrl(track.remoteUrl), track.remoteId));
  }

  Future<void> scrobble(MediaTrackRecord track, ScrobbleAction action, int code, double progress) async {
    final kind = SimklRequests.kindOfUrl(track.remoteUrl);
    final response = await rawCall(SimklRequests.scrobble(action, kind, track.remoteId, code, progress));
    // 400 and 409: Simkl locks repeated scrobbles for 20 seconds.
    if (!response.ok && response.status != 400 && response.status != 409) {
      throw TrackerApiError(currentL10n().mediaTrackerReturnedHttp('Simkl', response.status));
    }
  }

  /// A rewatched movie's extra play (Simkl moves its watch date).
  Future<void> addPlay(MediaTrackRecord track) async {
    await call(SimklRequests.addHistory(MediaKind.movie, track.remoteId, watchedAt: now()));
  }

  Future<bool> hasRemoteChanges() async {
    try {
      final latest = SimklRequests.parseActivity(await call(SimklRequests.activities()));
      if (latest == null) return true;
      if (latest == values.getString(lastActivityKey)) return false;
      await values.setString(lastActivityKey, latest);
      return true;
    } on Object {
      return true;
    }
  }

  /// Watching and Plan to watch, for "Track your library".
  Future<List<SimklListItem>> importList() async {
    _requireLogin();
    final items = <SimklListItem>[];
    for (final (kind, status) in [
      (MediaKind.tv, 'watching'),
      (MediaKind.tv, 'plantowatch'),
      (MediaKind.movie, 'plantowatch'),
    ]) {
      items.addAll(SimklRequests.parseAllItems(await call(SimklRequests.allItems(kind, status)), kind));
    }
    return items;
  }

  SimklSynced? synced(int id) {
    final all = readJsonMap(values, syncedKey);
    final entry = jsonMap(all['$id']);
    return entry == null ? null : SimklSynced.fromJson(entry);
  }

  Future<void> _setSynced(int id, SimklSynced value) async {
    final all = readJsonMap(values, syncedKey);
    all['$id'] = value.toJson();
    await values.setString(syncedKey, jsonEncode(all));
  }
}

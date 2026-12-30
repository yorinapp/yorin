/// Trakt for Movies & TV: PKCE login, history sync, watchlist and Plan to watch, ratings and score, progress,
/// scrobbles, recommendations (ports of `TV/TraktClient.swift` and `TV/TraktRequests.swift`). Trakt has no list
/// status, so it is derived from history ([TvTrackRules.traktStatus]). Tokens are in secure storage (never in
/// backups); the sync bookkeeping is in the preferences.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import 'scrobble_policy.dart';
import 'tracker_http.dart';
import 'tracker_models.dart';
import 'tracker_scope.dart';
import 'tracker_storage.dart';
import '../../l10n/l10n.dart';

class TraktToken {
  const TraktToken({required this.accessToken, required this.refreshToken, required this.expiresAt});

  factory TraktToken.fromJson(Map<String, Object?> json) => TraktToken(
        accessToken: jsonString(json['accessToken']) ?? '',
        refreshToken: jsonString(json['refreshToken']) ?? '',
        expiresAt: jsonInt(json['expiresAt']) ?? 0,
      );

  final String accessToken;
  final String refreshToken;
  final Millis expiresAt;

  Map<String, Object?> toJson() =>
      {'accessToken': accessToken, 'refreshToken': refreshToken, 'expiresAt': expiresAt};
}

class TraktProgress {
  const TraktProgress({
    required this.aired,
    required this.watched,
    this.lastWatchedAt = 0,
    this.next,
    this.nextTitle,
    this.nextAiredAt = 0,
  });

  /// Season codes of the aired episodes, ascending.
  final List<int> aired;
  final Set<int> watched;
  final Millis lastWatchedAt;
  final int? next;
  final String? nextTitle;
  final Millis nextAiredAt;
}

class TraktItem {
  TraktItem({
    required this.kind,
    required this.traktId,
    this.slug,
    required this.title,
    this.year,
    required this.ids,
    this.listedAt = 0,
  });

  final MediaKind kind;
  final int traktId;
  final String? slug;
  final String title;
  final int? year;

  /// `trakt`, `imdb`, `tmdb`, `tvdb`.
  final Map<String, String> ids;
  Millis listedAt;

  String get url => TraktRequests.webUrl(kind, slug ?? '$traktId');

  TrackerMedia get searchResult => TrackerMedia(
        tracker: MediaTracker.trakt,
        id: traktId,
        title: title,
        cover: ids['imdb'] == null ? null : 'https://images.metahub.space/poster/medium/${ids['imdb']}/img',
        format: kind == MediaKind.movie ? 'Movie' : 'TV',
        url: url,
        year: year,
      );
}

class TraktPlay {
  const TraktPlay(this.historyId, this.watchedAt);
  final int historyId;
  final Millis watchedAt;
}

class PendingTraktLogin {
  const PendingTraktLogin({required this.verifier, required this.state, required this.redirect});

  factory PendingTraktLogin.fromJson(Map<String, Object?> json) => PendingTraktLogin(
        verifier: jsonString(json['verifier']) ?? '',
        state: jsonString(json['state']) ?? '',
        redirect: jsonString(json['redirect']) ?? '',
      );

  final String verifier;
  final String state;
  final String redirect;

  Map<String, Object?> toJson() => {'verifier': verifier, 'state': state, 'redirect': redirect};
}

/// The requests and parsers, pure.
abstract final class TraktRequests {
  static const clientId = 'nPyMAMtI9Gyh_0R0r2IGiR-7pDtmsfOUfCTg07-Ftb0';
  static const api = 'https://api.trakt.tv';
  static const auth = 'https://auth.trakt.tv';
  static const redirectScheme = 'tachiyomi';
  static const redirect = 'tachiyomi://trakt-auth';
  static const redirectOob = 'urn:ietf:wg:oauth:2.0:oob';

  /// Trakt records a scrobble `stop` at or above this as a watch.
  static const watchedProgress = 80.0;

  // MARK: PKCE

  static String makeCodeVerifier([Random? random]) {
    const characters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rng = random ?? Random.secure();
    return String.fromCharCodes([for (var i = 0; i < 64; i++) characters.codeUnitAt(rng.nextInt(characters.length))]);
  }

  static String codeChallenge(String verifier) =>
      base64Url.encode(sha256.convert(utf8.encode(verifier)).bytes).replaceAll('=', '');

  static Uri authorizeUrl({required String challenge, required String state, String redirect = redirect}) =>
      Uri.parse('$auth/oauth/authorize').replace(queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirect,
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
      });

  /// The `code` in Trakt's redirect when its `state` is the one the login sent.
  static String? authCode(Uri url, {required String state}) {
    if (url.queryParameters['state'] != state) return null;
    return url.queryParameters['code'];
  }

  static TrackerRequest exchange({required String code, required String verifier, required String redirect}) =>
      _post('$auth/oauth/token', {
        'code': code,
        'client_id': clientId,
        'redirect_uri': redirect,
        'grant_type': 'authorization_code',
        'code_verifier': verifier,
      });

  static TrackerRequest refresh({required String refreshToken, required String redirect}) =>
      _post('$auth/oauth/token', {
        'refresh_token': refreshToken,
        'client_id': clientId,
        'redirect_uri': redirect,
        'grant_type': 'refresh_token',
      });

  static TrackerRequest revoke(String token) => _post('$auth/oauth/revoke', {'token': token, 'client_id': clientId});

  static TraktToken parseToken(TrackerResponse response, {required Millis now}) {
    final root = response.object;
    final access = jsonString(root['access_token']);
    if (access == null) throw TrackerApiError(currentL10n().mediaTraktNoToken);
    final expiresIn = jsonInt(root['expires_in']) ?? 86400;
    final createdAt = jsonInt(root['created_at']) == null ? now : jsonInt(root['created_at'])! * 1000;
    return TraktToken(
      accessToken: access,
      refreshToken: jsonString(root['refresh_token']) ?? '',
      expiresAt: createdAt + expiresIn * 1000,
    );
  }

  /// Trakt's headers; the bearer token only goes to the API host.
  static TrackerRequest authorized(TrackerRequest request, {String? accessToken}) => request.copyWith(headers: {
        ...request.headers,
        'Content-Type': 'application/json',
        'trakt-api-version': '2',
        'trakt-api-key': clientId,
        if (accessToken != null && request.url.host == 'api.trakt.tv') 'Authorization': 'Bearer $accessToken',
      });

  static TrackerRequest settings() => _get('$api/users/settings');

  static String? parseUsername(TrackerResponse response) {
    final user = jsonMap(response.object['user']);
    return jsonString(user?['username']) ?? jsonString(user?['name']);
  }

  static TrackerRequest lastActivities() => _get('$api/sync/last_activities');

  static String? parseLastActivity(TrackerResponse response) => jsonString(response.object['all']);

  // MARK: Lookup and search

  static TrackerRequest lookup({required String provider, required String id, required MediaKind kind}) =>
      _get('$api/search/$provider/${Uri.encodeComponent(id)}?type=${type(kind)}&extended=full');

  static TrackerRequest search(String query) => TrackerRequest(
        'GET',
        Uri.parse('$api/search/show,movie').replace(queryParameters: {'query': query, 'limit': '20', 'extended': 'full'}),
      );

  static List<TraktItem> parseSearch(TrackerResponse response) {
    final out = <TraktItem>[];
    for (final row in response.array) {
      final type = jsonString(row['type']);
      final kind = type == 'show' ? MediaKind.tv : (type == 'movie' ? MediaKind.movie : null);
      final body = type == null ? null : jsonMap(row[type]);
      if (kind == null || body == null) continue;
      final item = _item(kind, body);
      if (item != null) out.add(item);
    }
    return out;
  }

  // MARK: Reading the user's state

  static TrackerRequest showProgress(int traktId) =>
      _get('$api/shows/$traktId/progress/watched?hidden=false&specials=false&count_specials=false&extended=full');

  static TraktProgress parseProgress(TrackerResponse response) {
    final root = response.object;
    final aired = <int>[];
    final watched = <int>{};
    for (final season in jsonMaps(root['seasons'])) {
      final number = jsonInt(season['number']);
      if (number == null || number < 1) continue;
      for (final episode in jsonMaps(season['episodes'])) {
        final episodeNumber = jsonInt(episode['number']);
        if (episodeNumber == null) continue;
        final code = TvEpisodeCode.encode(season: number, episode: episodeNumber);
        aired.add(code);
        if (episode['completed'] == true) watched.add(code);
      }
    }
    final next = jsonMap(root['next_episode']);
    int? nextCode;
    final nextSeason = jsonInt(next?['season']);
    final nextNumber = jsonInt(next?['number']);
    if (nextSeason != null && nextNumber != null) {
      nextCode = TvEpisodeCode.encode(season: nextSeason, episode: nextNumber);
    }
    return TraktProgress(
      aired: aired..sort(),
      watched: watched,
      lastWatchedAt: time(jsonString(root['last_watched_at'])),
      next: nextCode,
      nextTitle: jsonString(next?['title']),
      nextAiredAt: time(jsonString(next?['first_aired'])),
    );
  }

  static TrackerRequest show(int traktId) => _get('$api/shows/$traktId?extended=full');

  static bool parseEnded(TrackerResponse response) =>
      const ['ended', 'canceled'].contains(jsonString(response.object['status'])?.toLowerCase());

  static TrackerRequest watchlist(MediaKind kind) => _get('$api/sync/watchlist/${plural(kind)}');

  static List<TraktItem> parseList(TrackerResponse response, MediaKind kind) {
    final out = <TraktItem>[];
    for (final row in response.array) {
      final body = jsonMap(row[type(kind)]);
      final item = body == null ? null : _item(kind, body);
      if (item == null) continue;
      item.listedAt = time(jsonString(row['listed_at']));
      out.add(item);
    }
    return out;
  }

  static TrackerRequest ratings(MediaKind kind) => _get('$api/sync/ratings/${plural(kind)}');

  static Map<int, int> parseRatings(TrackerResponse response, MediaKind kind) {
    final ratings = <int, int>{};
    for (final row in response.array) {
      final ids = jsonMap(jsonMap(row[type(kind)])?['ids']);
      final id = jsonInt(ids?['trakt']);
      final rating = jsonInt(row['rating']);
      if (id != null && rating != null) ratings[id] = rating;
    }
    return ratings;
  }

  static TrackerRequest movieHistory(int traktId) => _get('$api/sync/history/movies/$traktId?limit=10');

  /// A movie's plays, newest first.
  static List<TraktPlay> parsePlays(TrackerResponse response) => [
        for (final row in response.array)
          if (jsonInt(row['id']) case final id?) TraktPlay(id, time(jsonString(row['watched_at']))),
      ]..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));

  static TrackerRequest watchedShows() => _get('$api/sync/watched/shows?extended=noseasons');

  static List<TraktItem> parseWatchedShows(TrackerResponse response) {
    final out = <TraktItem>[];
    for (final row in response.array) {
      final body = jsonMap(row['show']);
      final item = body == null ? null : _item(MediaKind.tv, body);
      if (item == null) continue;
      item.listedAt = time(jsonString(row['last_watched_at']));
      out.add(item);
    }
    return out;
  }

  static TrackerRequest related(MediaKind kind, int traktId) => _get('$api/${plural(kind)}/$traktId/related?limit=20');

  static TrackerRequest recommendations(MediaKind kind) =>
      _get('$api/recommendations/${plural(kind)}?limit=20&ignore_collected=true&ignore_watchlisted=true');

  static List<TraktItem> parseItems(TrackerResponse response, MediaKind kind) =>
      [for (final row in response.array) ?_item(kind, row)];

  // MARK: Writing

  static TrackerRequest addHistory(MediaKind kind, int traktId, {List<int> codes = const [], Millis? watchedAt}) =>
      _post('$api/sync/history', itemsBody(kind, traktId, codes: codes, watchedAt: watchedAt));

  static TrackerRequest removeHistory(MediaKind kind, int traktId, {List<int> codes = const []}) =>
      _post('$api/sync/history/remove', itemsBody(kind, traktId, codes: codes));

  static TrackerRequest removePlays(List<int> historyIds) => _post('$api/sync/history/remove', {'ids': historyIds});

  static TrackerRequest removeAll(MediaKind kind, int traktId) => removeHistory(kind, traktId);

  static TrackerRequest addWatchlist(MediaKind kind, int traktId) =>
      _post('$api/sync/watchlist', itemsBody(kind, traktId));

  static TrackerRequest removeWatchlist(MediaKind kind, int traktId) =>
      _post('$api/sync/watchlist/remove', itemsBody(kind, traktId));

  static TrackerRequest rate(MediaKind kind, int traktId, int rating) => _post('$api/sync/ratings', {
        plural(kind): [
          {'rating': rating.clamp(1, 10), 'ids': {'trakt': traktId}},
        ],
      });

  static TrackerRequest removeRating(MediaKind kind, int traktId) =>
      _post('$api/sync/ratings/remove', itemsBody(kind, traktId));

  static TrackerRequest scrobble(ScrobbleAction action, MediaKind kind, int traktId, int code, double progress) {
    final body = <String, Object?>{'progress': (progress.clamp(0, 100) * 100).round() / 100};
    if (kind == MediaKind.movie) {
      body['movie'] = {'ids': {'trakt': traktId}};
    } else {
      body['show'] = {'ids': {'trakt': traktId}};
      body['episode'] = {'season': max(TvEpisodeCode.season(code), 1), 'number': TvEpisodeCode.episode(code)};
    }
    return _post('$api/scrobble/${action.name}', body);
  }

  static Map<String, Object?> itemsBody(MediaKind kind, int traktId, {List<int> codes = const [], Millis? watchedAt}) {
    final entry = <String, Object?>{'ids': {'trakt': traktId}};
    if (kind == MediaKind.movie && watchedAt != null) entry['watched_at'] = iso(watchedAt);
    if (kind != MediaKind.movie && codes.isNotEmpty) {
      entry['seasons'] = [
        for (final season in TvTrackRules.bySeason(codes))
          {
            'number': season.season,
            'episodes': [
              for (final number in season.episodes)
                {'number': number, if (watchedAt != null) 'watched_at': iso(watchedAt)},
            ],
          },
      ];
    }
    return {
      plural(kind): [entry],
    };
  }

  // MARK: Entries

  /// The list entry for a Trakt item: derived status, scores and dates unknown (-1) unless rated.
  static RemoteEntry entry({
    required int traktId,
    required MediaKind kind,
    String title = '',
    String? url,
    required AnimeStatus status,
    required int progress,
    required int total,
    int? rating,
    required Millis updatedAt,
    bool? airing,
  }) =>
      RemoteEntry(
        tracker: MediaTracker.trakt,
        remoteId: traktId,
        animeId: traktId,
        title: title,
        progress: progress,
        totalEpisodes: total,
        status: status,
        score: rating?.toDouble() ?? -1,
        startDate: -1,
        finishDate: -1,
        updatedAt: updatedAt,
        url: url ?? webUrl(kind, '$traktId'),
        airing: airing,
        statusDerived: true,
      );

  static String webUrl(MediaKind kind, String slug) => 'https://trakt.tv/${plural(kind)}/$slug';

  static MediaKind kindOfUrl(String url) => url.contains('/movies/') ? MediaKind.movie : MediaKind.tv;

  static String type(MediaKind kind) => kind == MediaKind.movie ? 'movie' : 'show';

  static String plural(MediaKind kind) => kind == MediaKind.movie ? 'movies' : 'shows';

  static TraktItem? _item(MediaKind kind, Map<String, Object?> body) {
    final ids = jsonMap(body['ids']);
    final trakt = jsonInt(ids?['trakt']);
    if (ids == null || trakt == null) return null;
    final external = {'trakt': '$trakt'};
    final imdb = jsonString(ids['imdb']);
    if (imdb != null && imdb.isNotEmpty) external['imdb'] = imdb;
    final tmdb = jsonInt(ids['tmdb']);
    if (tmdb != null) external['tmdb'] = '$tmdb';
    final tvdb = jsonInt(ids['tvdb']);
    if (tvdb != null) external['tvdb'] = '$tvdb';
    return TraktItem(
      kind: kind,
      traktId: trakt,
      slug: jsonString(ids['slug']),
      title: jsonString(body['title']) ?? '',
      year: jsonInt(body['year']),
      ids: external,
    );
  }

  // MARK: JSON

  static TrackerRequest _get(String url) => TrackerRequest.get(url);

  static TrackerRequest _post(String url, Object? body) => TrackerRequest.postJson(url, body);

  static String iso(Millis millis) => DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toIso8601String();

  static Millis time(String? value) {
    if (value == null) return 0;
    return DateTime.tryParse(value)?.millisecondsSinceEpoch ?? 0;
  }
}

class TraktClient {
  TraktClient({
    required this.transport,
    required this.values,
    required this.secrets,
    Millis Function()? now,
    this.onExpired,
  }) : now = now ?? nowMillis;

  static const tokenKey = 'tracker.trakt.oauth';
  static const usernameKey = 'trakt_user_name';
  static const loginRedirectKey = 'trakt_login_redirect';
  static const pendingKey = 'trakt_pkce_pending';
  static const lastActivityKey = 'trakt_last_activity';
  static const syncedKey = 'trakt_synced_progress';

  static const refreshAhead = 24 * 3600000;
  static const cacheTime = 2 * 60000;
  static const endedCacheTime = 24 * 3600000;
  static const scrobbleMemory = 30 * 60000;
  static const writeSpacing = 1000;

  final TrackerTransport transport;
  final TrackerValues values;
  final TrackerSecrets secrets;
  final Millis Function() now;
  void Function()? onExpired;

  TraktToken? _token;
  String? username;

  final Map<MediaKind, ({Set<int> ids, Millis at})> _watchlists = {};
  final Map<MediaKind, ({Map<int, int> values, Millis at})> _ratings = {};
  final Map<int, ({bool ended, Millis at})> _endedShows = {};
  final Map<String, Millis> _scrobbled = {};
  Millis _lastWrite = 0;
  Future<TraktToken?>? _refreshTask;

  /// Reads the saved token; call once before use.
  Future<void> load() async {
    final saved = await secrets.read(tokenKey);
    if (saved != null) {
      try {
        _token = TraktToken.fromJson((jsonDecode(saved) as Map).cast<String, Object?>());
      } on Object {
        _token = null;
      }
    }
    username = values.getString(usernameKey);
  }

  bool get isLoggedIn => _token != null;

  Future<void> _setToken(TraktToken? token) async {
    _token = token;
    await secrets.write(tokenKey, token == null ? null : jsonEncode(token.toJson()));
  }

  String get loginRedirect => values.getString(loginRedirectKey) ?? TraktRequests.redirect;

  // MARK: Login

  /// The authorize page; the redirect is the app's scheme, or the out-of-band one to paste the code back.
  Future<Uri> startLogin({required bool oob}) async {
    final verifier = TraktRequests.makeCodeVerifier();
    final state = _randomState();
    final redirect = oob ? TraktRequests.redirectOob : TraktRequests.redirect;
    await writeJson(values, pendingKey, PendingTraktLogin(verifier: verifier, state: state, redirect: redirect).toJson());
    return TraktRequests.authorizeUrl(challenge: TraktRequests.codeChallenge(verifier), state: state, redirect: redirect);
  }

  PendingTraktLogin? get pendingLogin {
    final map = readJsonMap(values, pendingKey);
    return map.isEmpty ? null : PendingTraktLogin.fromJson(map);
  }

  /// The app's `tachiyomi://trakt-auth?code=...` came back: finishes the login with it.
  Future<void> finishLoginFromRedirect(Uri url) async {
    final pending = pendingLogin;
    final code = pending == null ? null : TraktRequests.authCode(url, state: pending.state);
    if (code == null) throw TrackerApiError(currentL10n().mediaTraktNoCode);
    await finishLogin(code: code);
  }

  Future<void> finishLogin({required String code}) async {
    final pending = pendingLogin;
    if (pending == null) {
      throw TrackerApiError(currentL10n().mediaTraktRestartLogin);
    }
    final request = TraktRequests.authorized(
      TraktRequests.exchange(code: code.trim(), verifier: pending.verifier, redirect: pending.redirect),
    );
    final response = await transport(request);
    if (!response.ok) {
      throw TrackerApiError(currentL10n().mediaTraktRefusedCode(response.status));
    }
    await values.setString(pendingKey, null);
    await _setToken(TraktRequests.parseToken(response, now: now()));
    await values.setString(loginRedirectKey, pending.redirect);
    try {
      final settings = await call(TraktRequests.settings());
      final name = TraktRequests.parseUsername(settings);
      if (name != null) {
        username = name;
        await values.setString(usernameKey, name);
      }
    } on TrackerError {
      // The name is cosmetic.
    }
  }

  Future<void> logOut() async {
    final token = _token;
    if (token != null) {
      unawaited(transport(TraktRequests.authorized(TraktRequests.revoke(token.accessToken))).then((_) {}, onError: (_) {}));
    }
    await _setToken(null);
    username = null;
    for (final key in [usernameKey, loginRedirectKey, lastActivityKey, syncedKey]) {
      await values.setString(key, null);
    }
    _watchlists.clear();
    _ratings.clear();
  }

  // MARK: Calls

  /// Sends a request with the token (refreshed when near its end, or after a 401) and returns the response whatever
  /// its status, except a lost login and rate limits, which throw.
  Future<TrackerResponse> rawCall(TrackerRequest request) async {
    final isApi = request.url.host == 'api.trakt.tv';
    var used = _token;
    if (isApi && used != null && used.expiresAt - now() < refreshAhead) {
      used = await _refresh(used) ?? used;
    }
    var response = await transport(TraktRequests.authorized(request, accessToken: used?.accessToken));
    if (isApi && response.status == 401 && used != null) {
      final refreshed = await _refresh(used);
      if (refreshed != null) {
        response = await transport(TraktRequests.authorized(request, accessToken: refreshed.accessToken));
      }
      if (response.status == 401) {
        await _setToken(null);
        onExpired?.call();
        throw const LoginExpiredError(MediaTracker.trakt);
      }
    }
    if (response.status == 429) throw RateLimitedError(MediaTracker.trakt, retryAfter: response.retryAfter);
    return response;
  }

  Future<TrackerResponse> call(TrackerRequest request) async {
    final response = await rawCall(request);
    if (response.status == 401) throw const NotLoggedInError();
    if (!response.ok) throw TrackerApiError(currentL10n().mediaTrackerReturnedHttp('Trakt', response.status));
    return response;
  }

  Future<TrackerResponse> _write(TrackerRequest request) async {
    final wait = writeSpacing - (now() - _lastWrite);
    if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
    try {
      return await call(request);
    } finally {
      _lastWrite = now();
    }
  }

  Future<TraktToken?> _refresh(TraktToken used) async {
    final current = _token;
    if (current != null && current.accessToken != used.accessToken) return current;
    final running = _refreshTask;
    if (running != null) return running;
    if (used.refreshToken.isEmpty) return null;
    final request = TraktRequests.authorized(
      TraktRequests.refresh(refreshToken: used.refreshToken, redirect: loginRedirect),
    );
    final time = now();
    final task = () async {
      try {
        final response = await transport(request);
        if (!response.ok) return null;
        return TraktRequests.parseToken(response, now: time);
      } on Object {
        return null;
      }
    }();
    _refreshTask = task;
    final refreshed = await task;
    _refreshTask = null;
    if (refreshed != null) await _setToken(refreshed);
    return refreshed;
  }

  void _requireLogin() {
    if (!isLoggedIn) throw const NotLoggedInError();
  }

  // MARK: Entries

  /// The user's state for a Trakt id, null when it isn't tracked (not in history or watchlist).
  Future<RemoteEntry?> entry({required int traktId, required MediaKind kind}) async {
    _requireLogin();
    final onWatchlist = (await _watchlist(kind)).contains(traktId);
    final rating = (await _ratingsOf(kind))?[traktId] ?? 0;
    if (kind == MediaKind.movie) {
      final plays = TraktRequests.parsePlays(await call(TraktRequests.movieHistory(traktId)));
      final status = TvTrackRules.traktStatus(
        kind: kind,
        watchedCount: plays.length,
        airedCount: 1,
        ended: true,
        onWatchlist: onWatchlist,
      );
      if (status == null) return null;
      final progress = plays.isEmpty ? 0 : 1;
      await _setSyncedProgress(_key(kind, traktId), progress);
      return TraktRequests.entry(
        traktId: traktId,
        kind: kind,
        status: status,
        progress: progress,
        total: 1,
        rating: rating,
        updatedAt: plays.isEmpty ? 0 : plays.first.watchedAt,
      );
    }
    final progress = TraktRequests.parseProgress(await call(TraktRequests.showProgress(traktId)));
    final ended = await _isEnded(traktId);
    final status = TvTrackRules.traktStatus(
      kind: kind,
      watchedCount: progress.watched.length,
      airedCount: progress.aired.length,
      ended: ended,
      onWatchlist: onWatchlist,
    );
    if (status == null) return null;
    final last = progress.watched.isEmpty ? 0 : progress.watched.reduce(max);
    await _setSyncedProgress(_key(kind, traktId), last);
    return TraktRequests.entry(
      traktId: traktId,
      kind: kind,
      status: status,
      progress: last,
      total: ended && progress.aired.isNotEmpty ? progress.aired.last : 0,
      rating: rating,
      updatedAt: progress.lastWatchedAt,
      airing: !ended,
    );
  }

  /// Sends the row's state: rating, watchlist, and the history up to its progress. Returns when it was done.
  Future<Millis> save(MediaTrackRecord track) async {
    _requireLogin();
    final kind = TraktRequests.kindOfUrl(track.remoteUrl);
    final id = track.remoteId;
    await _syncRating(kind, id, personalScore(track.score));
    await _syncWatchlist(kind, id, track.animeStatus == AnimeStatus.planToWatch && track.lastEpisodeSeen < 1);
    if (kind == MediaKind.movie) {
      await _syncMovie(track);
    } else {
      await _syncShow(track);
    }
    return now();
  }

  /// A stored 0-10 score as a 1-10 rating, null for none.
  static int? personalScore(double score) => score <= 0 ? null : score.round().clamp(1, 10);

  Future<void> _syncShow(MediaTrackRecord track) async {
    final id = track.remoteId;
    final target = track.progress;
    final progress = TraktRequests.parseProgress(await call(TraktRequests.showProgress(id)));
    final diff = TvTrackRules.historyDiff(
      aired: progress.aired,
      watched: {...progress.watched, ..._recentlyScrobbled(MediaKind.tv, id)},
      // A rewatch starts over here; the plays on Trakt stay.
      previous: track.animeStatus == AnimeStatus.rewatching ? null : syncedProgress(_key(MediaKind.tv, id)),
      target: target,
    );
    if (diff.add.isNotEmpty) {
      await _write(TraktRequests.addHistory(MediaKind.tv, id, codes: diff.add, watchedAt: now()));
    }
    if (diff.remove.isNotEmpty) {
      await _write(TraktRequests.removeHistory(MediaKind.tv, id, codes: diff.remove));
    }
    await _setSyncedProgress(_key(MediaKind.tv, id), target);
  }

  Future<void> _syncMovie(MediaTrackRecord track) async {
    final id = track.remoteId;
    final watched = track.lastEpisodeSeen >= 1;
    final previous = syncedProgress(_key(MediaKind.movie, id));
    if (watched && previous != 1 && _recentlyScrobbled(MediaKind.movie, id).isEmpty) {
      final plays = TraktRequests.parsePlays(await call(TraktRequests.movieHistory(id)));
      if (plays.isEmpty) await _write(TraktRequests.addHistory(MediaKind.movie, id, watchedAt: now()));
    } else if (!watched && previous == 1) {
      await removeLastPlay(track);
    }
    await _setSyncedProgress(_key(MediaKind.movie, id), watched ? 1 : 0);
  }

  Future<void> remove(MediaTrackRecord track) async {
    final kind = TraktRequests.kindOfUrl(track.remoteUrl);
    await _write(TraktRequests.removeAll(kind, track.remoteId));
    try {
      await _write(TraktRequests.removeWatchlist(kind, track.remoteId));
      await _write(TraktRequests.removeRating(kind, track.remoteId));
    } on TrackerError {
      // Only the history matters.
    }
    _watchlists.remove(kind);
    _ratings.remove(kind);
  }

  Future<void> scrobble(MediaTrackRecord track, ScrobbleAction action, int code, double progress) async {
    final kind = TraktRequests.kindOfUrl(track.remoteUrl);
    final response = await rawCall(TraktRequests.scrobble(action, kind, track.remoteId, code, progress));
    if (!response.ok && response.status != 409) throw TrackerApiError(currentL10n().mediaTrackerReturnedHttp('Trakt', response.status));
    if (action == ScrobbleAction.stop && progress >= TraktRequests.watchedProgress) {
      _scrobbled['${_key(kind, track.remoteId)}:$code'] = now();
    }
  }

  /// A rewatched movie's extra play.
  Future<void> addPlay(MediaTrackRecord track) async {
    if (_recentlyScrobbled(MediaKind.movie, track.remoteId).isNotEmpty) return;
    await _write(TraktRequests.addHistory(MediaKind.movie, track.remoteId, watchedAt: now()));
  }

  /// Undo of a play: removes the newest.
  Future<void> removeLastPlay(MediaTrackRecord track) async {
    final plays = TraktRequests.parsePlays(await call(TraktRequests.movieHistory(track.remoteId)));
    if (plays.isEmpty) return;
    await _write(TraktRequests.removePlays([plays.first.historyId]));
    final prefix = _key(MediaKind.movie, track.remoteId);
    _scrobbled.removeWhere((key, _) => key.startsWith(prefix));
  }

  /// Whether anything changed on Trakt since the last pull (`last_activities`).
  Future<bool> hasRemoteChanges() async {
    try {
      final latest = TraktRequests.parseLastActivity(await call(TraktRequests.lastActivities()));
      if (latest == null) return true;
      if (latest == values.getString(lastActivityKey)) return false;
      await values.setString(lastActivityKey, latest);
      _watchlists.clear();
      _ratings.clear();
      return true;
    } on Object {
      return true;
    }
  }

  // MARK: Helpers

  Future<void> _syncRating(MediaKind kind, int id, int? wanted) async {
    final current = (await _ratingsOf(kind))?[id];
    if (current == wanted) return;
    if (wanted != null) {
      await _write(TraktRequests.rate(kind, id, wanted));
    } else if (current != null) {
      await _write(TraktRequests.removeRating(kind, id));
    }
    final cached = _ratings[kind];
    if (cached != null) {
      final updated = {...cached.values};
      if (wanted == null) {
        updated.remove(id);
      } else {
        updated[id] = wanted;
      }
      _ratings[kind] = (values: updated, at: cached.at);
    }
  }

  Future<void> _syncWatchlist(MediaKind kind, int id, bool wanted) async {
    final listed = (await _watchlist(kind)).contains(id);
    if (listed == wanted) return;
    try {
      final request = wanted ? TraktRequests.addWatchlist(kind, id) : TraktRequests.removeWatchlist(kind, id);
      final response = await rawCall(request);
      _lastWrite = now();
      if (!response.ok) return;
      final cached = _watchlists[kind];
      if (cached != null) {
        final ids = {...cached.ids};
        wanted ? ids.add(id) : ids.remove(id);
        _watchlists[kind] = (ids: ids, at: cached.at);
      }
    } on LoginExpiredError {
      rethrow;
    } on TrackerError {
      // Plan to watch stays local; only a lost login matters here.
    }
  }

  Future<Set<int>> _watchlist(MediaKind kind) async {
    final cached = _watchlists[kind];
    if (cached != null && now() - cached.at < cacheTime) return cached.ids;
    var ids = <int>{};
    try {
      ids = {for (final item in TraktRequests.parseList(await call(TraktRequests.watchlist(kind)), kind)) item.traktId};
    } on LoginExpiredError {
      rethrow;
    } on TrackerError {
      // Treated as empty.
    }
    _watchlists[kind] = (ids: ids, at: now());
    return ids;
  }

  Future<Map<int, int>?> _ratingsOf(MediaKind kind) async {
    final cached = _ratings[kind];
    if (cached != null && now() - cached.at < cacheTime) return cached.values;
    try {
      final parsed = TraktRequests.parseRatings(await call(TraktRequests.ratings(kind)), kind);
      _ratings[kind] = (values: parsed, at: now());
      return parsed;
    } on LoginExpiredError {
      rethrow;
    } on TrackerError {
      return null;
    }
  }

  Future<bool> _isEnded(int traktId) async {
    final cached = _endedShows[traktId];
    if (cached != null && now() - cached.at < endedCacheTime) return cached.ended;
    var ended = false;
    try {
      ended = TraktRequests.parseEnded(await call(TraktRequests.show(traktId)));
    } on TrackerError {
      ended = false;
    }
    _endedShows[traktId] = (ended: ended, at: now());
    return ended;
  }

  Set<int> _recentlyScrobbled(MediaKind kind, int id) {
    final time = now();
    _scrobbled.removeWhere((_, at) => time - at > scrobbleMemory);
    final prefix = '${_key(kind, id)}:';
    return {
      for (final key in _scrobbled.keys)
        if (key.startsWith(prefix)) ?int.tryParse(key.substring(prefix.length)),
    };
  }

  String _key(MediaKind kind, int id) => '${TraktRequests.type(kind)}:$id';

  int? syncedProgress(String key) => jsonInt(readJsonMap(values, syncedKey)[key]);

  Future<void> _setSyncedProgress(String key, int code) async {
    final synced = readJsonMap(values, syncedKey);
    synced[key] = code;
    await writeJson(values, syncedKey, synced);
  }

  static String _randomState() {
    final rng = Random.secure();
    return base64Url.encode([for (var i = 0; i < 16; i++) rng.nextInt(256)]).replaceAll('=', '');
  }

  // MARK: Search and lookup

  Future<List<TraktItem>> search(String query) async => TraktRequests.parseSearch(await call(TraktRequests.search(query)));

  /// The Trakt item for external ids (`trakt`, `imdb`, `tmdb`, `tvdb`), null when unknown.
  Future<TraktItem?> lookup({required MediaKind kind, required Map<String, String> ids}) async {
    final trakt = int.tryParse(ids['trakt'] ?? '');
    if (trakt != null) return TraktItem(kind: kind, traktId: trakt, title: '', ids: ids);
    for (final provider in const ['imdb', 'tmdb', 'tvdb']) {
      final id = ids[provider];
      if (id == null || id.isEmpty) continue;
      final found = TraktRequests.parseSearch(await call(TraktRequests.lookup(provider: provider, id: id, kind: kind)));
      for (final item in found) {
        if (item.kind == kind) return item;
      }
    }
    return null;
  }

  /// The next episode to watch and when it airs.
  Future<({int code, Millis airsAt})?> nextEpisode(int traktId) async {
    final progress = TraktRequests.parseProgress(await call(TraktRequests.showProgress(traktId)));
    final next = progress.next;
    return next == null ? null : (code: next, airsAt: progress.nextAiredAt);
  }

  /// Trakt's watched shows and watchlist, for "Track your library".
  Future<List<({TraktItem item, AnimeStatus status})>> importList() async {
    _requireLogin();
    final watching = TraktRequests.parseWatchedShows(await call(TraktRequests.watchedShows()));
    final planned = <TraktItem>[];
    for (final kind in [MediaKind.tv, MediaKind.movie]) {
      planned.addAll(TraktRequests.parseList(await call(TraktRequests.watchlist(kind)), kind));
    }
    final seen = {for (final i in watching) i.traktId};
    return [
      for (final i in watching) (item: i, status: AnimeStatus.watching),
      for (final i in planned)
        if (i.kind == MediaKind.movie || !seen.contains(i.traktId)) (item: i, status: AnimeStatus.planToWatch),
    ];
  }

  Future<List<TraktItem>> related(MediaKind kind, int traktId) async =>
      TraktRequests.parseItems(await call(TraktRequests.related(kind, traktId)), kind);

  Future<List<TraktItem>> recommendations(MediaKind kind) async =>
      TraktRequests.parseItems(await call(TraktRequests.recommendations(kind)), kind);
}

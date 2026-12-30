/// Kitsu's JSON:API with J2K's requests, ported from iOS `Kitsu.swift`. As in J2K, a Kitsu track's `remote_id` is
/// the library entry id (so Android backups restore), and searches go through Algolia. Uses kitsu.io, as J2K:
/// kitsu.app puts a Cloudflare check in front of the token endpoint.
library;

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

class KitsuClient extends TrackerClient {
  KitsuClient(super.deps);

  static const baseUrl = 'https://kitsu.io/api/edge/';
  static const loginUrl = 'https://kitsu.io/api/oauth/token';
  static const algoliaKeyUrl = 'https://kitsu.io/api/edge/algolia-keys/media/';
  static const algoliaUrl = 'https://AWQO5J657S-dsn.algolia.net/1/indexes/production_media/query/';
  static const algoliaAppId = 'AWQO5J657S';
  static const algoliaFilter = '&facetFilters=%5B%22kind%3Amanga%22%5D&attributesToRetrieve=%5B%22synopsis%22%2C'
      '%22canonicalTitle%22%2C%22chapterCount%22%2C%22posterImage%22%2C%22startDate%22%2C%22subtype%22%2C'
      '%22endDate%22%2C%20%22id%22%5D';
  static const jsonApi = 'application/vnd.api+json';

  static String mangaUrl(int id) => 'https://kitsu.io/manga/$id';

  /// 1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read.
  static const _apiNames = {1: 'current', 2: 'completed', 3: 'on_hold', 4: 'dropped', 5: 'planned'};

  static String statusToApi(int status) => _apiNames[status] ?? 'current';

  static int statusFromApi(String? name) {
    for (final e in _apiNames.entries) {
      if (e.value == name) return e.key;
    }
    return 1;
  }

  @override
  TrackerId get id => TrackerId.kitsu;

  Map<String, dynamic>? _oauth;
  String? _userId;
  String? _userName;
  Future<Map<String, dynamic>>? _refreshing;

  @override
  Future<void> load() async {
    _oauth = await readJson('oauth');
    _userId = await readValue('user_id');
    _userName = await readValue('user_name');
  }

  @override
  bool get isLoggedIn => _oauth != null && _userId != null;

  @override
  String? get accountName => _userName;

  @override
  String? get userId => _userId;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    Map<String, dynamic> oauth = _oauth ?? (throw TrackerException.notLoggedIn(id));
    if (forceRefresh || isExpired(oauth)) oauth = await _refresh(oauth);
    return oauth['access_token'] as String;
  }

  @override
  Future<void> logOut() async {
    _oauth = null;
    _userId = null;
    _userName = null;
    await writeJson('oauth', null);
    await writeValue('user_id', null);
    await writeValue('user_name', null);
  }

  // MARK: Login

  @override
  List<LoginField> get loginFields => [
        LoginField('username', currentL10n().coreLoginEmail, keyboard: LoginKeyboard.email),
        LoginField('password', currentL10n().coreLoginPassword, secret: true),
      ];

  @override
  Future<void> logInWithFields(Map<String, String> values) async {
    final username = (values['username'] ?? '').trim();
    final password = values['password'] ?? '';
    final oauth = await _fetchToken({
      'username': username,
      'password': password,
      'grant_type': 'password',
      'client_id': config.kitsuClientId,
      'client_secret': config.kitsuClientSecret,
    }, step: currentL10n().coreTrackStepLoggingIn('Kitsu'));
    final response = await http.send('GET', '${baseUrl}users', step: currentL10n().coreTrackStepLoadingProfile('Kitsu'), query: {'filter[self]': 'true'}, headers: _headers(oauth['access_token'] as String), retries: 1);
    checkResponse(response, id, detail: (r) => failureMessage(r.status, r));
    final data = response.map['data'];
    final first = data is List && data.isNotEmpty ? data.first : null;
    final userId = first is Map ? stringOf(first['id']) : null;
    if (userId == null) throw TrackerException.api(currentL10n().coreTrackerNoUser('Kitsu'));
    _oauth = oauth;
    _userId = userId;
    _userName = username;
    await writeJson('oauth', oauth);
    await writeValue('user_id', userId);
    await writeValue('user_name', username);
  }

  Future<Map<String, dynamic>> _fetchToken(Map<String, String> form, {required String step}) async {
    final response = await http.send('POST', loginUrl, step: step, form: form);
    if (!response.ok) {
      throw TrackerException.api(currentL10n().coreTrackerStepFailed(step, failureMessage(response.status, response)), tracker: id);
    }
    final json = response.map;
    if (json['access_token'] == null) throw TrackerException.api(currentL10n().coreTrackerStepUnexpected(step, 'Kitsu'));
    return {...json, 'created_at': toInt(json['created_at']) ?? DateTime.now().millisecondsSinceEpoch ~/ 1000};
  }

  /// J2K's `isExpired`: an hour early, so a request does not race the expiry.
  static bool isExpired(Map<String, dynamic> oauth, {DateTime? now}) {
    final seconds = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    return seconds > (toInt(oauth['created_at']) ?? 0) + (toInt(oauth['expires_in']) ?? 0) - 3600;
  }

  Future<Map<String, dynamic>> _refresh(Map<String, dynamic> old) {
    final running = _refreshing;
    if (running != null) return running;
    final refreshToken = old['refresh_token'] as String?;
    if (refreshToken == null) expire();
    final task = () async {
      try {
        final refreshed = await _fetchToken({
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
          'client_id': config.kitsuClientId,
          'client_secret': config.kitsuClientSecret,
        }, step: currentL10n().coreTrackStepRefreshingLogin('Kitsu'));
        _oauth = refreshed;
        await writeJson('oauth', refreshed);
        return refreshed;
      } on TrackerException catch (e) {
        if (e.message.contains('invalid')) expire();
        rethrow;
      }
    }();
    _refreshing = task;
    return task.whenComplete(() => _refreshing = null);
  }

  // MARK: Scores

  @override
  List<String> get scoreChoices => KitsuScores.choices;
  @override
  int scoreIndex(double score) => KitsuScores.indexForScore(score);
  @override
  double scoreForIndex(int index) => KitsuScores.scoreForIndex(index);

  // MARK: Calls

  Map<String, String> _headers(String token) => {'Authorization': 'Bearer $token', 'Accept': jsonApi};

  /// Runs a Kitsu call with a fresh token, as J2K's `KitsuInterceptor`.
  Future<T> _call<T>(Future<T> Function(String token) call) async {
    Map<String, dynamic> oauth = _oauth ?? (throw TrackerException.notLoggedIn(id));
    if (isExpired(oauth) && oauth['refresh_token'] != null) {
      try {
        oauth = await _refresh(oauth);
      } on TrackerException catch (e) {
        if (e.kind == TrackerErrorKind.loginExpired) rethrow;
      }
    }
    try {
      return await call(oauth['access_token'] as String);
    } on TrackerUnauthorized {
      oauth = await _refresh(oauth);
      try {
        return await call(oauth['access_token'] as String);
      } on TrackerUnauthorized {
        expire();
      }
    }
  }

  Future<TrackerResponse> _send(String method, String url, String token,
      {String? step, Map<String, String>? query, Object? json}) async {
    final response = await http.send(method, url,
        step: step ?? currentL10n().coreTrackStepTalkingTo('Kitsu'),
        query: query,
        json: json,
        contentType: json == null ? null : jsonApi,
        headers: _headers(token),
        retries: method == 'GET' ? 1 : 0);
    if (response.status == 401) throw const TrackerUnauthorized();
    if (!response.ok) throw TrackerException.api(failureMessage(response.status, response), tracker: id);
    return response;
  }

  static String failureMessage(int code, TrackerResponse response) {
    final root = response.map;
    final description = root['error_description'];
    if (description is String) return description;
    final errors = root['errors'];
    if (errors is List) {
      for (final e in errors) {
        if (e is Map) {
          final detail = e['detail'] ?? e['title'];
          if (detail is String) return currentL10n().coreTrackerHttpStatusDetail('Kitsu', code, detail);
        }
      }
    }
    if (response.body.length > 200 ? response.body.substring(0, 200).contains('Just a moment') : response.body.contains('Just a moment')) {
      return currentL10n().coreTrackerCloudflare('Kitsu', code);
    }
    return currentL10n().coreTrackerHttpStatus('Kitsu', code);
  }

  // MARK: Entries

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    final key = await _call((t) async {
      final response = await _send('GET', algoliaKeyUrl, t, step: currentL10n().coreTrackStepSearching('Kitsu'));
      final media = response.map['media'];
      final value = media is Map ? media['key'] : null;
      if (value is! String) throw TrackerException.api(currentL10n().coreTrackerKitsuNoSearchKey);
      return value;
    });
    final response = await http.send('POST', algoliaUrl,
        step: currentL10n().coreTrackStepSearching('Kitsu'),
        json: {'params': 'query=${Uri.encodeQueryComponent(query)}$algoliaFilter'},
        headers: {'X-Algolia-Application-Id': algoliaAppId, 'X-Algolia-API-Key': key});
    if (response.status == 429) throw TrackerException.rateLimited(id, retryAfter: response.retryAfter);
    if (!response.ok) throw TrackerException.api(currentL10n().coreTrackerSearchHttpStatus('Kitsu', response.status), tracker: id);
    return parseSearch(response.map);
  }

  /// J2K's `KitsuSearchManga`, novels left out.
  static List<TrackerMedia> parseSearch(Map<String, dynamic> body) {
    final out = <TrackerMedia>[];
    for (final hit in (body['hits'] as List? ?? const [])) {
      if (hit is! Map) continue;
      final hitId = toInt(hit['id']);
      final title = hit['canonicalTitle'];
      if (hitId == null || title is! String) continue;
      final subtype = hit['subtype'] as String?;
      if (subtype == 'novel') continue;
      final chapters = toInt(hit['chapterCount']);
      final start = hit['startDate'] as String?;
      out.add(TrackerMedia(
        tracker: TrackerId.kitsu,
        id: hitId,
        title: title,
        cover: (hit['posterImage'] as Map?)?['original'] as String?,
        format: subtype == null || subtype.isEmpty ? null : subtype[0].toUpperCase() + subtype.substring(1),
        status: hit['endDate'] is String ? 'Finished' : 'Publishing',
        chapters: chapters != null && chapters > 0 ? chapters : null,
        summary: hit['synopsis'] as String?,
        url: mangaUrl(hitId),
        year: start == null || start.length < 4 ? null : int.tryParse(start.substring(0, 4)),
      ));
    }
    return out;
  }

  /// Kitsu's ISO 8601 dates (`2020-01-02T03:04:05.000Z`).
  static Millis _millis(String? text) {
    if (text == null) return 0;
    return DateTime.tryParse(text)?.millisecondsSinceEpoch ?? 0;
  }

  static String? _isoDate(Millis millis) => millis > 0 ? DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toIso8601String() : null;

  /// J2K's `KitsuLibManga.toTrack`: library entries with their included manga.
  static List<TrackRecord> parseEntries(Map<String, dynamic> root, int ownerId) {
    final entries = root['data'] as List? ?? const [];
    final included = root['included'] as List? ?? const [];
    final out = <TrackRecord>[];
    for (final entry in entries) {
      if (entry is! Map) continue;
      final libraryId = toInt(entry['id']);
      final attributes = entry['attributes'];
      if (libraryId == null || attributes is! Map) continue;
      final ref = (((entry['relationships'] as Map?)?['manga'] as Map?)?['data']) as Map?;
      Map? manga;
      for (final item in included) {
        if (item is Map && stringOf(item['id']) == stringOf(ref?['id'])) manga = item;
      }
      manga ??= included.isNotEmpty && included.first is Map ? included.first as Map : null;
      final mangaAttributes = (manga?['attributes'] as Map?) ?? const {};
      final mangaId = toInt(manga?['id']);
      out.add(TrackRecord(
        mangaId: ownerId,
        syncId: TrackerId.kitsu.id,
        mediaId: libraryId,
        libraryId: libraryId,
        title: '${mangaAttributes['canonicalTitle'] ?? ''}',
        lastChapterRead: (toInt(attributes['progress']) ?? 0).toDouble(),
        totalChapters: toInt(mangaAttributes['chapterCount']) ?? 0,
        status: statusFromApi(attributes['status'] as String?),
        score: (toDouble(attributes['ratingTwenty']) ?? 0) / 2,
        trackingUrl: mangaId == null ? '' : mangaUrl(mangaId),
        startDate: _millis(attributes['startedAt'] as String?),
        finishDate: _millis(attributes['finishedAt'] as String?),
        isPrivate: attributes['private'] == true,
      ));
    }
    return out;
  }

  Future<TrackRecord?> _entry(String query, String value, int ownerId, {String? userId}) async {
    final response = await _call((t) => _send('GET', '${baseUrl}library-entries', t, query: {
          'filter[$query]': value,
          'filter[user_id]': ?userId,
          'include': 'manga',
        }));
    final entries = parseEntries(response.map, ownerId);
    return entries.isEmpty ? null : entries.first;
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final userId = _userId;
    if (userId == null) throw TrackerException.notLoggedIn(id);
    final local = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      totalChapters: media.chapters ?? 0,
      status: 1,
      trackingUrl: media.url,
    );
    var found = await _entry('manga_id', '${media.id}', ownerId, userId: userId);
    if (found != null) {
      found = found.copyWith(trackingUrl: media.url);
      if (found.totalChapters == 0) found = found.copyWith(totalChapters: local.totalChapters);
      return found;
    }
    final response = await _call((t) => _send('POST', '${baseUrl}library-entries', t, json: {
          'data': {
            'type': 'libraryEntries',
            'attributes': {'status': statusToApi(local.status), 'progress': local.lastChapterRead.toInt(), 'private': local.isPrivate},
            'relationships': {
              'user': {'data': {'id': userId, 'type': 'users'}},
              'media': {'data': {'id': '${media.id}', 'type': 'manga'}},
            },
          },
        }));
    final created = toInt((response.map['data'] as Map?)?['id']);
    if (created == null) throw TrackerException.api(currentL10n().coreTrackerKitsuNoEntry);
    return local.copyWith(mediaId: created, libraryId: created);
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) async {
    final remote = await _entry('id', '${track.mediaId}', track.mangaId);
    if (remote == null) return null;
    return remote.trackingUrl.isEmpty ? remote.copyWith(trackingUrl: track.trackingUrl) : remote;
  }

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    // Progress is capped at the total, the score is in twentieths, null clears an unset score or date.
    final progress = track.totalChapters > 0 && track.totalChapters < track.lastChapterRead.toInt()
        ? track.totalChapters
        : track.lastChapterRead.toInt();
    final response = await _call((t) => _send('PATCH', '${baseUrl}library-entries/${track.mediaId}', t, json: {
          'data': {
            'type': 'libraryEntries',
            'id': '${track.mediaId}',
            'attributes': {
              'status': statusToApi(track.status),
              'progress': progress,
              'ratingTwenty': track.score > 0 ? '${(track.score * 2).toInt()}' : null,
              'startedAt': _isoDate(track.startDate),
              'finishedAt': _isoDate(track.finishDate),
              'private': track.isPrivate,
            },
          },
        }));
    return applyUpdateResponse(response.map, track);
  }

  /// J2K's `updateLibManga` response handling: Kitsu's dates win, a missing one only clears an unset one.
  static TrackRecord applyUpdateResponse(Map<String, dynamic> body, TrackRecord track) {
    final attributes = (body['data'] as Map?)?['attributes'];
    if (attributes is! Map) return track;
    final started = _millis(attributes['startedAt'] as String?);
    final finished = _millis(attributes['finishedAt'] as String?);
    return track.copyWith(
      startDate: track.startDate <= 0 || started > 0 ? started : track.startDate,
      finishDate: track.finishDate <= 0 || finished > 0 ? finished : track.finishDate,
    );
  }

  @override
  Future<void> remove(TrackRecord track) async {
    await _call((t) => _send('DELETE', '${baseUrl}library-entries/${track.mediaId}', t,
        json: {'data': {'type': 'libraryEntries', 'id': '${track.mediaId}'}}));
  }
}

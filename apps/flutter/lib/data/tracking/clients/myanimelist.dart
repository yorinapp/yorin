/// MyAnimeList's v2 REST API with J2K's requests, ported from iOS `MyAnimeList.swift` and
/// `TrackingManager+MyAnimeList.swift`. OAuth2 authorization code with PKCE "plain"; the token is refreshed here.
library;

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

class MyAnimeListClient extends TrackerClient {
  MyAnimeListClient(super.deps);

  static const oauthBase = 'https://myanimelist.net/v1/oauth2';
  static const apiBase = 'https://api.myanimelist.net/v2';
  static const detailFields = 'id,title,alternative_titles,synopsis,num_chapters,main_picture,status,media_type,start_date';

  /// Stored statuses: 1 reading, 2 completed, 3 on hold, 4 dropped, 6 plan to read, 7 rereading (reading on MAL
  /// with `is_rereading`).
  static const _apiNames = {1: 'reading', 2: 'completed', 3: 'on_hold', 4: 'dropped', 6: 'plan_to_read', 7: 'reading'};

  static String statusToApi(int status) => _apiNames[status] ?? 'reading';

  static int statusFromApi(String? name, {bool rereading = false}) {
    if (rereading) return 7;
    for (final e in _apiNames.entries) {
      if (e.value == name && e.key != 7) return e.key;
    }
    return 1;
  }

  @override
  TrackerId get id => TrackerId.myAnimeList;

  _MalOAuth? _oauth;
  String? _userName;
  String? _verifier;
  String? _state;
  Future<_MalOAuth>? _refreshing;

  @override
  Future<void> load() async {
    final json = await readJson('oauth');
    _oauth = json == null ? null : _MalOAuth.fromJson(json);
    _userName = await readValue('user_name');
  }

  @override
  bool get isLoggedIn => _oauth != null;

  @override
  String? get accountName => _userName;

  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    var oauth = _oauth;
    if (oauth == null) throw TrackerException.notLoggedIn(id);
    if (forceRefresh || oauth.isExpired()) oauth = await _refresh(oauth);
    return oauth.accessToken;
  }

  @override
  Future<void> logOut() async {
    _oauth = null;
    _userName = null;
    await writeJson('oauth', null);
    await writeValue('user_name', null);
  }

  // MARK: Login

  @override
  String? get loginProblem => config.malClientId.isEmpty ? currentL10n().coreTrackerNoClientId('MyAnimeList') : null;

  /// J2K's `PkceUtil.generateCodeVerifier`: 50 random bytes, base64url without padding.
  static String makeCodeVerifier() => randomUrlSafe(50);

  /// MAL only supports PKCE "plain", so the challenge is the verifier. No `redirect_uri`, as J2K: MAL then uses the
  /// one registered for the client, so a small difference from it cannot fail the login.
  Uri authorizeUriFor(String verifier, String state) => Uri.parse('$oauthBase/authorize').replace(queryParameters: {
        'response_type': 'code',
        'client_id': config.malClientId,
        'code_challenge': verifier,
        'code_challenge_method': 'plain',
        'state': state,
      });

  @override
  Uri authorizeUri() {
    _verifier = makeCodeVerifier();
    _state = randomUrlSafe(16);
    return authorizeUriFor(_verifier!, _state!);
  }

  /// MAL's reason when the redirect carries an error instead of a code.
  static String? authError(Uri redirect) {
    final error = redirect.queryParameters['error'];
    if (error == null) return null;
    return (redirect.queryParameters['error_description'] ?? error).replaceAll('+', ' ');
  }

  /// The authorization code in the redirect, when its state matches.
  static String? authCode(Uri redirect, String state) {
    if (redirect.queryParameters['state'] != state) return null;
    final code = redirect.queryParameters['code'];
    return code == null || code.isEmpty ? null : code;
  }

  @override
  Future<void> completeOAuth(Uri callback) async {
    final verifier = _verifier;
    final state = _state;
    if (verifier == null || state == null) {
      throw TrackerException.api(currentL10n().coreTrackerMalStartAgain);
    }
    final reason = authError(callback);
    if (reason != null) throw TrackerException.api(currentL10n().coreTrackerMalLoginRefused(reason));
    final code = authCode(callback, state);
    if (code == null) throw TrackerException.api(currentL10n().coreTrackerNoAuthCode('MyAnimeList'));
    _MalOAuth oauth;
    try {
      oauth = await _fetchToken(
        {'client_id': config.malClientId, 'code': code, 'code_verifier': verifier, 'grant_type': 'authorization_code'},
        step: currentL10n().coreTrackStepExchangingCode('MyAnimeList'),
      );
    } on TrackerUnauthorized {
      throw TrackerException.api(currentL10n().coreTrackerMalCodeRefused);
    }
    _verifier = null;
    _state = null;
    await _setOAuth(oauth);
    // Keep the login even if the profile cannot be loaded: the name is only for display.
    try {
      final data = await _send('GET', '$apiBase/users/@me', step: currentL10n().coreTrackStepLoadingProfile('MyAnimeList'), token: oauth.accessToken);
      _userName = '${data.map['name'] ?? ''}';
      await writeValue('user_name', _userName);
    } on TrackerException catch (e) {
      _userName = null;
      throw TrackerException.api(currentL10n().coreTrackerMalNoUserName(e.message));
    }
  }

  Future<void> _setOAuth(_MalOAuth? oauth) async {
    _oauth = oauth;
    await writeJson('oauth', oauth?.toJson());
  }

  Future<_MalOAuth> _fetchToken(Map<String, String> form, {required String step, String? bearer}) async {
    final response = await http.send(
      'POST',
      '$oauthBase/token',
      step: step,
      form: form,
      headers: {'Accept': 'application/json', if (bearer != null) 'Authorization': 'Bearer $bearer'},
      retries: 1,
    );
    checkResponse(response, id, detail: _failureDetail);
    final json = response.map;
    if (json['access_token'] == null) throw TrackerException.api(currentL10n().coreTrackerMalUnexpectedLogin);
    return _MalOAuth.fromJson({...json, 'created_at': nowMillis()});
  }

  static String _failureDetail(TrackerResponse response) {
    final map = response.map;
    return [map['error'], map['message']].whereType<String>().where((s) => s.isNotEmpty).join(' – ');
  }

  /// One refresh at a time: MAL rotates refresh tokens, so parallel refreshes would race.
  Future<_MalOAuth> _refresh(_MalOAuth old) {
    final running = _refreshing;
    if (running != null) return running;
    final task = () async {
      try {
        final refreshed = await _fetchToken(
          {'client_id': config.malClientId, 'refresh_token': old.refreshToken, 'grant_type': 'refresh_token'},
          step: currentL10n().coreTrackStepRefreshingLogin('MyAnimeList'),
          bearer: old.accessToken,
        );
        await _setOAuth(refreshed);
        return refreshed;
      } on TrackerUnauthorized {
        expire();
      } on TrackerException catch (e) {
        if (e.message.contains('HTTP 400')) expire();
        rethrow;
      }
    }();
    _refreshing = task;
    return task.whenComplete(() => _refreshing = null);
  }

  // MARK: Calls

  Future<TrackerResponse> _send(String method, String url,
      {required String step, required String token, Map<String, String>? query, Map<String, String>? form}) async {
    final response = await http.send(
      method,
      url,
      step: step,
      query: query,
      form: form,
      headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      retries: method == 'GET' ? 1 : 0,
    );
    checkResponse(response, id, detail: _failureDetail);
    return response;
  }

  /// Runs a MAL call with a fresh token: refreshes it when expired, and once more if MAL says it is unauthorized.
  Future<T> _call<T>(Future<T> Function(String token) call) async {
    var oauth = _oauth;
    if (oauth == null) throw TrackerException.notLoggedIn(id);
    if (oauth.isExpired()) oauth = await _refresh(oauth);
    try {
      return await call(oauth.accessToken);
    } on TrackerUnauthorized {
      oauth = await _refresh(oauth);
      try {
        return await call(oauth.accessToken);
      } on TrackerUnauthorized {
        expire();
      }
    }
  }

  // MARK: Entries

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (query.startsWith('id:')) {
      final mediaId = int.tryParse(query.substring(3).trim());
      if (mediaId != null) {
        final response = await _call((t) => _send('GET', '$apiBase/manga/$mediaId',
            step: currentL10n().coreTrackStepSearching('MyAnimeList'), token: t, query: {'fields': detailFields}));
        return [parseManga(response.map)];
      }
    }
    final response = await _call((t) => _send('GET', '$apiBase/manga',
        step: currentL10n().coreTrackStepSearching('MyAnimeList'),
        token: t,
        query: {'q': query.length > 64 ? query.substring(0, 64) : query, 'nsfw': 'true', 'fields': detailFields}));
    return parseSearch(response.map, novels: novel);
  }

  /// MAL's search page; novels are left out (or, for [novels], the only ones kept).
  static List<TrackerMedia> parseSearch(Map<String, dynamic> body, {bool novels = false}) {
    final out = <TrackerMedia>[];
    for (final item in (body['data'] as List? ?? const [])) {
      final node = (item as Map)['node'];
      if (node is! Map) continue;
      final isNovel = '${node['media_type'] ?? ''}'.contains('novel');
      if (isNovel != novels) continue;
      out.add(parseManga(Map<String, dynamic>.from(node)));
    }
    return out;
  }

  /// Every light novel and novel on the user's MyAnimeList list, for the Books library's "Import from trackers" (iOS
  /// `MyAnimeListAPI.novelList`): the list row, its `list_status.status` and the novel.
  Future<List<({TrackRecord track, String status, TrackerMedia media})>> novelList() async {
    final items = <({TrackRecord track, String status, TrackerMedia media})>[];
    var offset = 0;
    while (true) {
      final response = await _call((t) => _send('GET', '$apiBase/users/@me/mangalist',
          step: currentL10n().coreTrackStepLoadingNovelList('MyAnimeList'),
          token: t,
          query: {
            'fields': 'list_status{start_date,finish_date,updated_at},num_chapters,alternative_titles,status,'
                'main_picture,start_date,media_type',
            'limit': '500',
            'offset': '$offset',
            'nsfw': 'true',
          }));
      final body = response.map;
      final data = body['data'] as List? ?? const [];
      for (final item in data) {
        final node = (item as Map)['node'];
        final status = item['list_status'];
        if (node is! Map || status is! Map) continue;
        final type = '${node['media_type'] ?? ''}';
        if (type != 'light_novel' && type != 'novel') continue;
        final media = parseManga(Map<String, dynamic>.from(node));
        final track = applyListStatus(
          status,
          TrackRecord(
            mangaId: 0,
            syncId: id.id,
            mediaId: media.id,
            title: media.title,
            totalChapters: media.chapters ?? 0,
            trackingUrl: 'https://myanimelist.net/manga/${media.id}',
          ),
        );
        items.add((track: track, status: '${status['status'] ?? ''}', media: media));
      }
      final next = (body['paging'] as Map?)?['next'];
      if (next == null || data.isEmpty || offset >= 20000) break;
      offset += data.length;
    }
    return items;
  }

  /// Every manga on the user's MyAnimeList list, for "Import from trackers" (iOS `MyAnimeListAPI.mangaList`): the list
  /// row (no manga yet), its `list_status.status` and the manga. Light novels and novels are left out.
  Future<List<({TrackRecord track, String status, TrackerMedia media})>> mangaList() async {
    final items = <({TrackRecord track, String status, TrackerMedia media})>[];
    var offset = 0;
    while (true) {
      final response = await _call((t) => _send('GET', '$apiBase/users/@me/mangalist',
          step: currentL10n().coreTrackStepLoadingMangaList('MyAnimeList'),
          token: t,
          query: {
            'fields': 'list_status,num_chapters,alternative_titles,media_type',
            'limit': '500',
            'offset': '$offset',
            'nsfw': 'true',
          }));
      final body = response.map;
      final data = body['data'] as List? ?? const [];
      for (final item in data) {
        final node = (item as Map)['node'];
        final status = item['list_status'];
        if (node is! Map || status is! Map) continue;
        final type = '${node['media_type'] ?? ''}';
        if (type == 'light_novel' || type == 'novel') continue;
        final media = parseManga(Map<String, dynamic>.from(node));
        final track = applyListStatus(
          status,
          TrackRecord(
            mangaId: 0,
            syncId: id.id,
            mediaId: media.id,
            title: media.title,
            totalChapters: media.chapters ?? 0,
            trackingUrl: 'https://myanimelist.net/manga/${media.id}',
          ),
        );
        items.add((track: track, status: '${status['status'] ?? ''}', media: media));
      }
      final next = (body['paging'] as Map?)?['next'];
      if (next == null || data.isEmpty || offset >= 20000) break;
      offset += data.length;
    }
    return items;
  }

  static TrackerMedia parseManga(Map<String, dynamic> m) {
    final mediaId = toInt(m['id']) ?? 0;
    final title = '${m['title'] ?? ''}';
    final alt = m['alternative_titles'] as Map? ?? const {};
    final picture = m['main_picture'] as Map?;
    final chapters = toInt(m['num_chapters']);
    final type = m['media_type'] as String?;
    final status = m['status'] as String?;
    return TrackerMedia(
      tracker: TrackerId.myAnimeList,
      id: mediaId,
      title: title,
      cover: (picture?['large'] ?? picture?['medium']) as String?,
      format: type == null ? null : capitalizedWords(type),
      status: status == null ? null : capitalizedWords(status),
      chapters: chapters != null && chapters > 0 ? chapters : null,
      summary: m['synopsis'] as String?,
      url: 'https://myanimelist.net/manga/$mediaId',
      year: int.tryParse(((m['start_date'] as String?) ?? '').padRight(4).substring(0, 4).trim()),
      altTitles: [
        for (final t in [alt['en'], alt['ja'], ...((alt['synonyms'] as List?) ?? const [])])
          if (t != null && '$t'.isNotEmpty && '$t' != title) '$t',
      ],
    );
  }

  /// Copies a `my_list_status` onto [track]; a missing date only clears an unset one.
  static TrackRecord applyListStatus(Map status, TrackRecord track) {
    final started = millisFromIsoDay(status['start_date'] as String?);
    final finished = millisFromIsoDay(status['finish_date'] as String?);
    return track.copyWith(
      status: statusFromApi(status['status'] as String?, rereading: status['is_rereading'] == true),
      lastChapterRead: toDouble(status['num_chapters_read']) ?? 0,
      score: (toInt(status['score']) ?? 0).toDouble(),
      startDate: track.startDate <= 0 || started > 0 ? started : track.startDate,
      finishDate: track.finishDate <= 0 || finished > 0 ? finished : track.finishDate,
    );
  }

  Future<({int total, Map? entry, String title})> _listEntry(int mediaId) async {
    final response = await _call((t) => _send('GET', '$apiBase/manga/$mediaId',
        step: currentL10n().coreTrackStepLoadingList('MyAnimeList'),
        token: t,
        query: {'fields': 'num_chapters,my_list_status{start_date,finish_date}'}));
    final map = response.map;
    return (
      total: toInt(map['num_chapters']) ?? 0,
      entry: map['my_list_status'] is Map ? map['my_list_status'] as Map : null,
      title: '${map['title'] ?? ''}',
    );
  }

  Future<Map> _putEntry(TrackRecord t) async {
    final response = await _call((token) => _send('PUT', '$apiBase/manga/${t.mediaId}/my_list_status',
        step: currentL10n().coreTrackStepUpdating('MyAnimeList'),
        token: token,
        form: {
          'status': statusToApi(t.status),
          'is_rereading': t.status == 7 ? 'true' : 'false',
          'score': '${t.score.toInt()}',
          'num_chapters_read': '${t.lastChapterRead.toInt()}',
          'start_date': isoDayFromMillis(t.startDate),
          'finish_date': isoDayFromMillis(t.finishDate),
        }));
    return response.map;
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final found = await _listEntry(media.id);
    final track = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      totalChapters: media.chapters ?? found.total,
      status: 1,
      trackingUrl: media.url,
    );
    if (found.entry != null) return applyListStatus(found.entry!, track);
    return applyListStatus(await _putEntry(track), track);
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) async {
    final found = await _listEntry(track.mediaId);
    final entry = found.entry;
    if (entry == null) return null;
    final base = found.total > 0 ? track.copyWith(totalChapters: found.total) : track;
    return applyListStatus(entry, base);
  }

  @override
  Future<TrackRecord> update(TrackRecord track) async => applyListStatus(await _putEntry(track), track);

  @override
  Future<void> remove(TrackRecord track) async {
    await _call((t) => _send('DELETE', '$apiBase/manga/${track.mediaId}/my_list_status', step: currentL10n().coreTrackStepUpdating('MyAnimeList'), token: t));
  }
}

/// MAL's OAuth tokens, as J2K's `OAuth`.
class _MalOAuth {
  const _MalOAuth({
    required this.refreshToken,
    required this.accessToken,
    required this.tokenType,
    required this.createdAt,
    required this.expiresIn,
  });

  factory _MalOAuth.fromJson(Map<String, dynamic> json) => _MalOAuth(
        refreshToken: '${json['refresh_token'] ?? ''}',
        accessToken: '${json['access_token']}',
        tokenType: '${json['token_type'] ?? 'Bearer'}',
        createdAt: toInt(json['created_at']) ?? nowMillis(),
        expiresIn: toInt(json['expires_in']) ?? 0,
      );

  final String refreshToken;
  final String accessToken;
  final String tokenType;

  /// Milliseconds since 1970 when the token was issued; MAL does not send it, so it is set on receipt.
  final Millis createdAt;
  final int expiresIn;

  bool isExpired({Millis? now}) => (now ?? nowMillis()) > createdAt + expiresIn * 1000;

  Map<String, dynamic> toJson() => {
        'refresh_token': refreshToken,
        'access_token': accessToken,
        'token_type': tokenType,
        'created_at': createdAt,
        'expires_in': expiresIn,
      };
}

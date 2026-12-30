/// Bangumi (bgm.tv): REST API with OAuth2 code login, ported from Android `BangumiApi.kt`. Books only (type 1).
library;

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import 'oauth_tokens.dart';
import '../../../l10n/l10n.dart';

class BangumiClient extends TrackerClient {
  BangumiClient(super.deps);

  static const apiUrl = 'https://api.bgm.tv';
  static const oauthUrl = 'https://bgm.tv/oauth/access_token';
  static const loginUrl = 'https://bgm.tv/oauth/authorize';

  /// Bangumi's collection `type`: 1 wish, 2 done, 3 doing, 4 on hold, 5 dropped, which are also the stored statuses
  /// (plan to read 1, completed 2, reading 3, on hold 4, dropped 5).
  static int statusToApi(int status) => status.clamp(1, 5);
  static int statusFromApi(int? type) => (type ?? 1).clamp(1, 5);

  @override
  TrackerId get id => TrackerId.bangumi;

  OAuthTokens? _tokens;
  String? _userName;
  Future<OAuthTokens>? _refreshing;

  String get _redirect => config.redirectUri('bangumi-auth');

  @override
  Future<void> load() async {
    final json = await readJson('oauth');
    _tokens = json == null ? null : OAuthTokens.fromJson(json);
    _userName = await readValue('user_name');
  }

  @override
  bool get isLoggedIn => _tokens != null && _userName != null;

  @override
  String? get accountName => _userName;

  @override
  Future<void> logOut() async {
    _tokens = null;
    _userName = null;
    await writeJson('oauth', null);
    await writeValue('user_name', null);
  }

  @override
  String? get loginProblem => config.bangumiClientId.isEmpty || config.bangumiClientSecret.isEmpty
      ? currentL10n().coreTrackerNoAppRegistration('Bangumi')
      : null;

  @override
  Uri authorizeUri() => Uri.parse(loginUrl).replace(queryParameters: {
        'client_id': config.bangumiClientId,
        'response_type': 'code',
        'redirect_uri': _redirect,
      });

  @override
  Future<void> completeOAuth(Uri callback) async {
    final code = callback.queryParameters['code'];
    if (code == null || code.isEmpty) throw TrackerException.api(currentL10n().coreTrackerNoAuthCode('Bangumi'));
    final tokens = await _token({
      'grant_type': 'authorization_code',
      'client_id': config.bangumiClientId,
      'client_secret': config.bangumiClientSecret,
      'code': code,
      'redirect_uri': _redirect,
    }, currentL10n().coreTrackStepExchangingCode('Bangumi'));
    final me = await _send('GET', '$apiUrl/v0/me', tokens.accessToken, step: currentL10n().coreTrackStepLoadingProfile('Bangumi'));
    final username = me.map['username'];
    if (username is! String) throw TrackerException.api(currentL10n().coreTrackerNoUserName('Bangumi'));
    _tokens = tokens;
    _userName = username;
    await writeJson('oauth', tokens.toJson());
    await writeValue('user_name', username);
  }

  Future<OAuthTokens> _token(Map<String, String> form, String step) async {
    final response = await http.send('POST', oauthUrl, step: step, form: form, retries: 1);
    checkResponse(response, id);
    final json = response.map;
    if (json['access_token'] == null) throw TrackerException.api(currentL10n().coreTrackerStepUnexpected(step, 'Bangumi'));
    return OAuthTokens.fromTokenResponse(json);
  }

  Future<OAuthTokens> _refresh(OAuthTokens old) {
    final running = _refreshing;
    if (running != null) return running;
    final refreshToken = old.refreshToken;
    if (refreshToken == null) expire();
    final task = () async {
      try {
        final fresh = await _token({
          'grant_type': 'refresh_token',
          'client_id': config.bangumiClientId,
          'client_secret': config.bangumiClientSecret,
          'refresh_token': refreshToken,
          'redirect_uri': _redirect,
        }, currentL10n().coreTrackStepRefreshingLogin('Bangumi'));
        _tokens = fresh;
        await writeJson('oauth', fresh.toJson());
        return fresh;
      } on TrackerUnauthorized {
        expire();
      }
    }();
    _refreshing = task;
    return task.whenComplete(() => _refreshing = null);
  }

  Future<T> _call<T>(Future<T> Function(String token) call) async {
    OAuthTokens tokens = _tokens ?? (throw TrackerException.notLoggedIn(id));
    if (tokens.isExpired()) tokens = await _refresh(tokens);
    try {
      return await call(tokens.accessToken);
    } on TrackerUnauthorized {
      tokens = await _refresh(tokens);
      try {
        return await call(tokens.accessToken);
      } on TrackerUnauthorized {
        expire();
      }
    }
  }

  Future<TrackerResponse> _send(String method, String url, String token,
      {required String step, Object? json, Set<int> allowing = const {}}) async {
    final response = await http.send(method, url,
        step: step, json: json, headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'}, retries: method == 'GET' ? 1 : 0);
    checkResponse(response, id, allowing: allowing);
    return response;
  }

  @override
  bool get supportsDates => false;

  // MARK: Entries

  static TrackerMedia? parseSubject(Map<String, dynamic> s) {
    final platform = s['platform'] as String?;
    if (platform != null && platform != '漫画') return null;
    final subjectId = toInt(s['id']);
    if (subjectId == null) return null;
    final nameCn = '${s['name_cn'] ?? ''}';
    final name = '${s['name'] ?? ''}';
    final summary = (s['summary'] as String?)?.trim() ?? '';
    final date = s['date'] as String?;
    final eps = toInt(s['eps']) ?? 0;
    return TrackerMedia(
      tracker: TrackerId.bangumi,
      id: subjectId,
      title: nameCn.trim().isEmpty ? name : nameCn,
      cover: (s['images'] as Map?)?['common'] as String?,
      format: platform,
      chapters: eps > 0 ? eps : null,
      summary: nameCn.trim().isEmpty ? summary : '作品原名：$name${summary.isEmpty ? '' : '\n$summary'}',
      url: 'https://bangumi.tv/subject/$subjectId',
      year: date != null && date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null,
    );
  }

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    final response = await _call((t) => _send('POST', '$apiUrl/v0/search/subjects?limit=20', t,
        step: currentL10n().coreTrackStepSearching('Bangumi'),
        json: {'keyword': query, 'sort': 'match', 'filter': {'type': [1]}}));
    return [
      for (final s in (response.map['data'] as List? ?? const []))
        ?parseSubject(Map<String, dynamic>.from(s as Map)),
    ];
  }

  Future<TrackRecord?> _status(TrackRecord base) async {
    final user = _userName;
    if (user == null) throw TrackerException.notLoggedIn(id);
    final response = await _call((t) => _send('GET', '$apiUrl/v0/users/$user/collections/${base.mediaId}', t,
        step: currentL10n().coreTrackStepLoadingCollection('Bangumi'), allowing: const {404}));
    if (response.status == 404) return null; // "subject is not collected by user"
    final map = response.map;
    return base.copyWith(
      status: statusFromApi(toInt(map['type'])),
      lastChapterRead: (toInt(map['ep_status']) ?? 0).toDouble(),
      score: (toInt(map['rate']) ?? 0).toDouble(),
      totalChapters: toInt((map['subject'] as Map?)?['eps']) ?? base.totalChapters,
      isPrivate: map['private'] == true,
    );
  }

  Map<String, Object?> _body(TrackRecord t) => {
        'type': statusToApi(t.status),
        'rate': t.score.toInt().clamp(0, 10),
        'ep_status': t.lastChapterRead.toInt(),
        'private': t.isPrivate,
      };

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final base = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      totalChapters: media.chapters ?? 0,
      status: 1,
      trackingUrl: media.url,
    );
    final found = await _status(base);
    if (found != null) return found;
    final added = base.copyWith(status: 3);
    await _call((t) => _send('POST', '$apiUrl/v0/users/-/collections/${media.id}', t, step: currentL10n().coreTrackStepUpdating('Bangumi'), json: _body(added)));
    return added;
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _status(track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    await _call((t) async {
      final r = await _send('PATCH', '$apiUrl/v0/users/-/collections/${track.mediaId}', t,
          step: currentL10n().coreTrackStepUpdating('Bangumi'), json: _body(track), allowing: const {404});
      // Not in the collection yet (removed on the site): add it.
      if (r.status == 404) {
        await _send('POST', '$apiUrl/v0/users/-/collections/${track.mediaId}', t, step: currentL10n().coreTrackStepUpdating('Bangumi'), json: _body(track));
      }
    });
    return track;
  }

  /// Bangumi has no call that takes a title off the collection; the link is only removed here.
  @override
  Future<void> remove(TrackRecord track) async {}
}

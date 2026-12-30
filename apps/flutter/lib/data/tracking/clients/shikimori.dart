/// Shikimori: GraphQL for search and reading a list entry, the v2 REST API for writing it, OAuth2 code login.
/// Ported from Android `ShikimoriApi.kt`; lists are manga only (novels are left out of search).
library;

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import 'oauth_tokens.dart';
import '../../../l10n/l10n.dart';

class ShikimoriClient extends TrackerClient {
  ShikimoriClient(super.deps);

  static const baseUrl = 'https://shikimori.io';
  static const apiUrl = '$baseUrl/api';

  static const _apiNames = {
    1: 'watching',
    2: 'completed',
    3: 'on_hold',
    4: 'dropped',
    5: 'planned',
    6: 'rewatching',
  };

  static String statusToApi(int status) => _apiNames[status] ?? 'watching';

  static int statusFromApi(String? name) {
    for (final e in _apiNames.entries) {
      if (e.value == name) return e.key;
    }
    return 1;
  }

  @override
  TrackerId get id => TrackerId.shikimori;

  OAuthTokens? _tokens;
  String? _userId;
  String? _userName;
  Future<OAuthTokens>? _refreshing;

  String get _redirect => config.redirectUri('shikimori-auth');

  @override
  Future<void> load() async {
    final json = await readJson('oauth');
    _tokens = json == null ? null : OAuthTokens.fromJson(json);
    _userId = await readValue('user_id');
    _userName = await readValue('user_name');
  }

  @override
  bool get isLoggedIn => _tokens != null && _userId != null;

  @override
  String? get accountName => _userName;

  @override
  Future<void> logOut() async {
    _tokens = null;
    _userId = null;
    _userName = null;
    await writeJson('oauth', null);
    await writeValue('user_id', null);
    await writeValue('user_name', null);
  }

  @override
  String? get loginProblem => config.shikimoriClientId.isEmpty || config.shikimoriClientSecret.isEmpty
      ? currentL10n().coreTrackerNoAppRegistration('Shikimori')
      : null;

  @override
  Uri authorizeUri() => Uri.parse('$baseUrl/oauth/authorize').replace(queryParameters: {
        'client_id': config.shikimoriClientId,
        'redirect_uri': _redirect,
        'response_type': 'code',
      });

  @override
  Future<void> completeOAuth(Uri callback) async {
    final code = callback.queryParameters['code'];
    if (code == null || code.isEmpty) throw TrackerException.api(currentL10n().coreTrackerNoAuthCode('Shikimori'));
    final tokens = await _token({
      'grant_type': 'authorization_code',
      'client_id': config.shikimoriClientId,
      'client_secret': config.shikimoriClientSecret,
      'code': code,
      'redirect_uri': _redirect,
    }, currentL10n().coreTrackStepExchangingCode('Shikimori'));
    final data = await _graphQl(_Queries.currentUser, {}, tokens.accessToken);
    final user = data['currentUser'];
    if (user is! Map || user['id'] == null) throw TrackerException.api(currentL10n().coreTrackerShikimoriNoUser);
    _tokens = tokens;
    _userId = '${user['id']}';
    _userName = '${user['nickname'] ?? ''}';
    await writeJson('oauth', tokens.toJson());
    await writeValue('user_id', _userId);
    await writeValue('user_name', _userName);
  }

  Future<OAuthTokens> _token(Map<String, String> form, String step) async {
    final response = await http.send('POST', '$baseUrl/oauth/token', step: step, form: form, retries: 1);
    checkResponse(response, id);
    final json = response.map;
    if (json['access_token'] == null) throw TrackerException.api(currentL10n().coreTrackerStepUnexpected(step, 'Shikimori'));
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
          'client_id': config.shikimoriClientId,
          'client_secret': config.shikimoriClientSecret,
          'refresh_token': refreshToken,
        }, currentL10n().coreTrackStepRefreshingLogin('Shikimori'));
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

  Future<Map<String, dynamic>> _graphQl(String query, Map<String, Object?> variables, String token) async {
    final response = await http.send('POST', '$apiUrl/graphql',
        step: currentL10n().coreTrackStepTalkingTo('Shikimori'),
        json: {'query': query, 'variables': variables},
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'});
    checkResponse(response, id);
    final data = response.map['data'];
    if (data is! Map) throw TrackerException.api(currentL10n().coreTrackerUnexpectedResponse('Shikimori'));
    return Map<String, dynamic>.from(data);
  }

  Future<Map<String, dynamic>> _rest(String method, String path, String token, {Object? json}) async {
    final response = await http.send(method, '$apiUrl/$path',
        step: currentL10n().coreTrackStepUpdating('Shikimori'), json: json, headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'});
    checkResponse(response, id);
    return response.map;
  }

  @override
  bool get supportsDates => false;

  // MARK: Entries

  static TrackerMedia parseManga(Map<String, dynamic> m) {
    final mangaId = toInt(m['id']) ?? 0;
    final chapters = toInt(m['chapters']);
    final kind = '${m['kind'] ?? ''}';
    final status = '${m['status'] ?? ''}';
    final aired = ((m['airedOn'] as Map?)?['date'] as String?) ?? '';
    return TrackerMedia(
      tracker: TrackerId.shikimori,
      id: mangaId,
      title: '${m['name'] ?? ''}',
      cover: (m['poster'] as Map?)?['mainUrl'] as String?,
      format: kind.isEmpty ? null : capitalizedWords(kind),
      status: status.isEmpty ? null : capitalizedWords(status),
      chapters: chapters != null && chapters > 0 ? chapters : null,
      summary: m['description'] as String?,
      url: (m['url'] as String?) ?? '$baseUrl/mangas/$mangaId',
      year: aired.length >= 4 ? int.tryParse(aired.substring(0, 4)) : null,
    );
  }

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    if (query.startsWith('id:')) {
      final mangaId = query.substring(3).trim();
      final data = await _call((t) => _graphQl(_Queries.details, {'query': mangaId}, t));
      return [for (final m in (data['mangas'] as List? ?? const [])) parseManga(Map<String, dynamic>.from(m as Map))];
    }
    final data = await _call((t) => _graphQl(_Queries.search, {'search': query}, t));
    return [for (final m in (data['mangas'] as List? ?? const [])) parseManga(Map<String, dynamic>.from(m as Map))];
  }

  Future<TrackRecord?> _find(int mediaId, int ownerId, {TrackRecord? base}) async {
    final data = await _call((t) => _graphQl(_Queries.libManga, {'remote_id': '$mediaId'}, t));
    final list = data['mangas'] as List? ?? const [];
    if (list.isEmpty || (list.first as Map)['userRate'] is! Map) return null;
    final m = list.first as Map;
    final rate = m['userRate'] as Map;
    return (base ?? TrackRecord(mangaId: ownerId, syncId: id.id, mediaId: mediaId, title: '')).copyWith(
      title: '${m['name'] ?? ''}',
      totalChapters: toInt(m['chapters']) ?? 0,
      trackingUrl: (m['url'] as String?) ?? '$baseUrl/mangas/$mediaId',
      libraryId: toInt(rate['id']),
      lastChapterRead: (toInt(rate['chapters']) ?? 0).toDouble(),
      score: (toInt(rate['score']) ?? 0).toDouble(),
      status: statusFromApi(rate['status'] as String?),
    );
  }

  Future<TrackRecord> _add(TrackRecord t) async {
    final userId = _userId;
    if (userId == null) throw TrackerException.notLoggedIn(id);
    final response = await _call((token) => _rest('POST', 'v2/user_rates', token, json: {
          'user_rate': {
            'user_id': userId,
            'target_id': t.mediaId,
            'target_type': 'Manga',
            'chapters': t.lastChapterRead.toInt(),
            'score': t.score.toInt(),
            'status': statusToApi(t.status),
          },
        }));
    return t.copyWith(libraryId: toInt(response['id']));
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final found = await _find(media.id, ownerId);
    if (found != null) return found;
    return _add(TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      totalChapters: media.chapters ?? 0,
      status: 1,
      trackingUrl: media.url,
    ));
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _find(track.mediaId, track.mangaId, base: track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    if (track.libraryId == null) return _add(track);
    await _call((t) => _rest('PUT', 'v2/user_rates/${track.libraryId}', t, json: {
          'user_rate': {
            'chapters': track.lastChapterRead.toInt(),
            'score': track.score.toInt(),
            'status': statusToApi(track.status),
          },
        }));
    return track;
  }

  @override
  Future<void> remove(TrackRecord track) async {
    if (track.libraryId == null) return;
    await _call((t) async {
      final response = await http.send('DELETE', '$apiUrl/v2/user_rates/${track.libraryId}',
          step: currentL10n().coreTrackStepUpdating('Shikimori'), headers: {'Authorization': 'Bearer $t'});
      checkResponse(response, id, allowing: const {404});
    });
  }
}

abstract final class _Queries {
  static const fragment = '''
fragment MangaFragment on Manga {
  id name chapters kind poster { mainUrl } score url status airedOn { date } description
}''';

  static const search = '''
query ShikimoriSearchManga(\$search: String!) {
  mangas(search: \$search, limit: 20, kind: "!light_novel,!novel") { ...MangaFragment }
}
$fragment''';

  static const details = '''
query ShikimoriGetMangaDetails(\$query: String!) {
  mangas(ids: \$query, limit: 1, kind: "!light_novel,!novel") { ...MangaFragment }
}
$fragment''';

  static const libManga = r'''
query ShikimoriGetLibManga($remote_id: String!) {
  mangas(ids: $remote_id, limit: 1) { id url name chapters userRate { id chapters status score } }
}''';

  static const currentUser = 'query ShikimoriGetCurrentUser { currentUser { id nickname } }';
}

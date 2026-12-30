/// MangaBaka (mangabaka.org), ported from Android `MangaBakaApi.kt`: OAuth2 code login with real PKCE (S256), a
/// REST library API. Scores are 0 to 100 in the step the user chose on the site (1, 5, 10, 20 or 25).
library;

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import 'oauth_tokens.dart';
import '../../../l10n/l10n.dart';

class MangaBakaClient extends TrackerClient {
  MangaBakaClient(super.deps);

  static const baseUrl = 'https://mangabaka.org';
  static const apiBase = 'https://api.mangabaka.org';
  static const libraryUrl = '$apiBase/v1/my/library';
  static const oauthUrl = '$baseUrl/auth/oauth2';
  static const scopes = 'library.read library.write offline_access openid';

  /// Stored: 1 reading, 2 completed, 3 paused, 4 dropped, 5 plan to read, 6 rereading, 7 considering.
  static const _apiNames = {
    1: 'reading',
    2: 'completed',
    3: 'paused',
    4: 'dropped',
    5: 'plan_to_read',
    6: 'rereading',
    7: 'considering',
  };

  static String statusToApi(int status) => _apiNames[status] ?? 'reading';

  static int statusFromApi(String? name) {
    for (final e in _apiNames.entries) {
      if (e.value == name) return e.key;
    }
    return 1;
  }

  @override
  TrackerId get id => TrackerId.mangaBaka;

  OAuthTokens? _tokens;
  String? _userName;
  int _step = 10;
  String? _verifier;
  String? _state;
  Future<OAuthTokens>? _refreshing;

  String get _redirect => config.redirectUri('mangabaka-auth');

  @override
  Future<void> load() async {
    final json = await readJson('oauth');
    _tokens = json == null ? null : OAuthTokens.fromJson(json);
    _userName = await readValue('user_name');
    _step = int.tryParse(await readValue('rating_step') ?? '') ?? 10;
  }

  @override
  bool get isLoggedIn => _tokens != null;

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
  String? get loginProblem => config.mangaBakaClientId.isEmpty ? currentL10n().coreTrackerNoClientId('MangaBaka') : null;

  @override
  Uri authorizeUri() {
    _verifier = randomUrlSafe(48);
    _state = randomUrlSafe(16);
    return Uri.parse('$oauthUrl/authorize').replace(queryParameters: {
      'client_id': config.mangaBakaClientId,
      'code_challenge': pkceS256(_verifier!),
      'code_challenge_method': 'S256',
      'response_type': 'code',
      'scope': scopes,
      'redirect_uri': _redirect,
      'state': _state!,
    });
  }

  @override
  Future<void> completeOAuth(Uri callback) async {
    final verifier = _verifier;
    if (verifier == null || callback.queryParameters['state'] != _state) {
      throw TrackerException.api(currentL10n().coreTrackerMangaBakaSession);
    }
    final code = callback.queryParameters['code'];
    if (code == null || code.isEmpty) throw TrackerException.api(currentL10n().coreTrackerNoAuthCode('MangaBaka'));
    final tokens = await _token({
      'client_id': config.mangaBakaClientId,
      'code': code,
      'code_verifier': verifier,
      'code_challenge_method': 'S256',
      'grant_type': 'authorization_code',
      'redirect_uri': _redirect,
      'scope': scopes,
    }, currentL10n().coreTrackStepExchangingCode('MangaBaka'));
    _verifier = null;
    _state = null;
    final profile = await _send('GET', '$apiBase/v1/my/profile', tokens.accessToken, step: currentL10n().coreTrackStepLoadingProfile('MangaBaka'));
    final data = profile.map['data'];
    if (data is! Map) throw TrackerException.api(currentL10n().coreTrackerNoProfile('MangaBaka'));
    final steps = toInt(data['rating_steps']) ?? 10;
    if (!const {1, 5, 10, 20, 25}.contains(steps)) throw TrackerException.api('Unknown MangaBaka score step size $steps.');
    _tokens = tokens;
    _step = steps;
    _userName = '${data['nickname'] ?? data['preferred_username'] ?? data['id'] ?? ''}';
    await writeJson('oauth', tokens.toJson());
    await writeValue('rating_step', '$steps');
    await writeValue('user_name', _userName);
  }

  Future<OAuthTokens> _token(Map<String, String> form, String step) async {
    final response = await http.send('POST', '$oauthUrl/token', step: step, form: form, retries: 1);
    checkResponse(response, id);
    final json = response.map;
    if (json['access_token'] == null) throw TrackerException.api(currentL10n().coreTrackerStepUnexpected(step, 'MangaBaka'));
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
          'client_id': config.mangaBakaClientId,
          'refresh_token': refreshToken,
          'redirect_uri': _redirect,
        }, currentL10n().coreTrackStepRefreshingLogin('MangaBaka'));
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
      {required String step, Object? json, Set<int> allowing = const {}, Map<String, String>? query}) async {
    final response = await http.send(method, url,
        step: step, json: json, query: query, headers: {'Authorization': 'Bearer $token'}, retries: method == 'GET' ? 1 : 0);
    checkResponse(response, id, allowing: allowing);
    return response;
  }

  // MARK: Scores

  List<int> get _scores => [for (var s = 0; s <= 100; s += _step) s];

  @override
  List<String> get scoreChoices => [for (final s in _scores) '$s'];

  @override
  int scoreIndex(double score) {
    final scores = _scores;
    var best = 0;
    for (var i = 0; i < scores.length; i++) {
      if ((scores[i] - score).abs() < (scores[best] - score).abs()) best = i;
    }
    return best;
  }

  @override
  double scoreForIndex(int index) => _scores[index.clamp(0, _scores.length - 1)].toDouble();

  @override
  String? get scoreFormatLabel => currentL10n().coreTrackerScoreSteps(_step);

  // MARK: Entries

  static String _bestTitle(Map<String, dynamic> item) {
    const priorities = ['en', 'ja-Latn', 'ja', 'ko-Latn', 'ko', 'zh-Latn', 'zh'];
    final titles = [for (final t in (item['titles'] as List? ?? const [])) if (t is Map) t];
    int rank(Map t) {
      if (t['is_primary'] == true) return 0;
      final traits = (t['traits'] as List? ?? const []).map((e) => '$e');
      if (traits.contains('official')) return 1;
      if (traits.contains('native')) return 2;
      return 3;
    }

    for (final language in priorities) {
      final candidates = titles.where((t) => t['language'] == language).toList()..sort((a, b) => rank(a).compareTo(rank(b)));
      if (candidates.isNotEmpty) return '${candidates.first['title']}';
    }
    if (titles.isNotEmpty) return '${titles.first['title']}';
    return 'ID: ${item['id']}';
  }

  static TrackerMedia parseItem(Map<String, dynamic> item) {
    final itemId = toInt(item['id']) ?? 0;
    final type = item['type'] as String?;
    final status = item['status'] as String?;
    final start = (item['published'] as Map?)?['start_date'] as String?;
    return TrackerMedia(
      tracker: TrackerId.mangaBaka,
      id: itemId,
      title: _bestTitle(item),
      cover: (((item['cover'] as Map?)?['x250']) as Map?)?['x1'] as String?,
      format: type == null || type.isEmpty ? null : type[0].toUpperCase() + type.substring(1),
      status: status == null ? null : capitalizedWords(status),
      summary: (item['description'] as String?)?.trim(),
      url: '$baseUrl/$itemId',
      year: start != null && start.length >= 4 ? int.tryParse(start.substring(0, 4)) : null,
    );
  }

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    if (query.startsWith('id:')) {
      final itemId = int.tryParse(query.substring(3).trim());
      if (itemId != null) {
        final response = await _call((t) => _send('GET', '$apiBase/v1/series/$itemId', t, step: currentL10n().coreTrackStepSearching('MangaBaka'), allowing: const {404}));
        final data = response.map['data'];
        return response.status == 404 || data is! Map ? const [] : [parseItem(Map<String, dynamic>.from(data))];
      }
    }
    final response = await http.send('GET', '$apiBase/v1/series/search',
        step: currentL10n().coreTrackStepSearching('MangaBaka'), query: {'q': query, 'type_not': 'novel'}, retries: 1);
    checkResponse(response, id);
    return [
      for (final i in (response.map['data'] as List? ?? const [])) parseItem(Map<String, dynamic>.from(i as Map)),
    ];
  }

  static Millis _day(String? iso) => millisFromIsoDay(iso?.split('T').first);

  static Map<String, Object?> _body(TrackRecord t) => {
        'state': statusToApi(t.status),
        'is_private': t.isPrivate,
        'progress_chapter': t.lastChapterRead > 0 ? t.lastChapterRead : null,
        'rating': t.score > 0 ? t.score.toInt().clamp(0, 100) : null,
        'start_date': t.startDate > 0 ? isoDayFromMillis(t.startDate) : null,
        'finish_date': t.finishDate > 0 ? isoDayFromMillis(t.finishDate) : null,
      };

  Future<TrackRecord?> _find(TrackRecord base) async {
    final response = await _call((t) async {
      final entry = await _send('GET', '$libraryUrl/${base.mediaId}', t, step: currentL10n().coreTrackStepLoadingList('MangaBaka'), allowing: const {404});
      if (entry.status == 404) return (entry, null);
      final series = await _send('GET', '$apiBase/v1/series/${base.mediaId}', t, step: currentL10n().coreTrackStepLoadingList('MangaBaka'));
      return (entry, series);
    });
    final (entry, series) = response;
    if (entry.status == 404 || series == null) return null;
    final data = entry.map['data'];
    if (data is! Map) return null;
    final item = series.map['data'];
    return base.copyWith(
      title: item is Map ? _bestTitle(Map<String, dynamic>.from(item)) : base.title,
      status: statusFromApi(data['state'] as String?),
      score: (toInt(data['rating']) ?? 0).toDouble(),
      startDate: _day(data['start_date'] as String?),
      finishDate: _day(data['finish_date'] as String?),
      lastChapterRead: toDouble(data['progress_chapter']) ?? 0,
      isPrivate: data['is_private'] == true,
    );
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final base = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      status: 1,
      trackingUrl: media.url,
    );
    final found = await _find(base);
    if (found != null) return found;
    final added = base.copyWith(status: 5);
    await _call((t) => _send('POST', '$libraryUrl/${media.id}', t, step: currentL10n().coreTrackStepUpdating('MangaBaka'), json: _body(added)));
    return added;
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _find(track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    await _call((t) => _send('PUT', '$libraryUrl/${track.mediaId}', t, step: currentL10n().coreTrackStepUpdating('MangaBaka'), json: _body(track)));
    return track;
  }

  @override
  Future<void> remove(TrackRecord track) async {
    await _call((t) => _send('DELETE', '$libraryUrl/${track.mediaId}', t, step: currentL10n().coreTrackStepUpdating('MangaBaka'), allowing: const {404}));
  }
}

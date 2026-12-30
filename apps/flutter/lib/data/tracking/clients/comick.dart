/// Comick (comick.dev), ported from Android `Comick.kt` and `ComickApi.kt`: OAuth2 code login with S256 PKCE
/// through `app.mihon://comick-auth`, an integrations REST API. Titles are identified by an 8 character "hid" that
/// is stored as its 48-bit number, exactly as Android's `asHidToLong` does, so synced and imported tracks match.
library;

import 'dart:convert';

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import 'oauth_tokens.dart';
import '../../../l10n/l10n.dart';

class ComickClient extends TrackerClient {
  ComickClient(super.deps);

  /// Public client id of the Mihon-registered app (Android `ComickApi.CLIENT_ID`).
  static const clientId = 'SGrUojDvbgqfhSCQbwfCjUPIccYMJdBH';
  static const redirectUri = 'app.mihon://comick-auth';
  static const libraryWriteScope = 'library:write';
  static const scopes = 'library:read $libraryWriteScope offline_access';
  static const oauthUrl = 'https://comick.dev/api/auth/oauth2';
  static const resourceUrl = 'https://api.comick.dev/integrations/v1';

  /// 8 character url-safe base64 hid to the number stored in `remote_id`.
  static int hidToInt(String hid) {
    final bytes = base64Url.decode(base64Url.normalize(hid));
    var value = 0;
    for (final b in bytes) {
      value = (value << 8) | (b & 0xFF);
    }
    return value;
  }

  /// The number stored in `remote_id` back to the 8 character hid.
  static String intToHid(int value) =>
      base64Url.encode([for (var i = 0; i < 6; i++) (value >> (8 * (5 - i))) & 0xFF]);

  /// Comick's list status numbers are the stored ones: 1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read.
  static String _chapter(double value) {
    final text = value.toStringAsFixed(2);
    return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
  }

  @override
  TrackerId get id => TrackerId.comick;

  OAuthTokens? _tokens;
  String? _userName;
  String? _verifier;
  String? _state;
  Future<OAuthTokens>? _refreshing;

  @override
  bool get supportsDates => false;

  @override
  Future<void> load() async {
    final json = await readJson('oauth');
    _tokens = json == null ? null : OAuthTokens.fromJson(json);
    _userName = await readValue('user_name');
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
  Uri authorizeUri() {
    _verifier = randomUrlSafe(48);
    _state = randomUrlSafe(16);
    return Uri.parse('$oauthUrl/authorize').replace(queryParameters: {
      'response_type': 'code',
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'scope': scopes,
      'resource': resourceUrl,
      'state': _state!,
      'code_challenge': pkceS256(_verifier!),
      'code_challenge_method': 'S256',
    });
  }

  @override
  Future<void> completeOAuth(Uri callback) async {
    final verifier = _verifier;
    if (verifier == null || callback.queryParameters['state'] != _state) {
      throw TrackerException.api(currentL10n().coreTrackerComickSession);
    }
    final code = callback.queryParameters['code'];
    if (code == null || code.isEmpty) throw TrackerException.api(currentL10n().coreTrackerNoAuthCode('Comick'));
    final step = currentL10n().coreTrackStepExchangingCode('Comick');
    final response = await http.send('POST', '$oauthUrl/token', step: step, retries: 1, form: {
      'grant_type': 'authorization_code',
      'client_id': clientId,
      'code': code,
      'redirect_uri': redirectUri,
      'code_verifier': verifier,
      'resource': resourceUrl,
    });
    checkResponse(response, id);
    final json = response.map;
    if (json['refresh_token'] == null) throw TrackerException.api(currentL10n().coreTrackerComickScopeOffline);
    if (!'${json['scope'] ?? ''}'.split(' ').contains(libraryWriteScope)) {
      throw TrackerException.api(currentL10n().coreTrackerComickScopeWrite);
    }
    final tokens = OAuthTokens.fromTokenResponse(json);
    _verifier = null;
    _state = null;
    final me = await _send('GET', '$resourceUrl/me', tokens.accessToken, step: currentL10n().coreTrackStepLoadingProfile('Comick'));
    _tokens = tokens;
    _userName = '${me.map['username'] ?? me.map['id'] ?? ''}';
    await writeJson('oauth', tokens.toJson());
    await writeValue('user_name', _userName);
  }

  Future<OAuthTokens> _refresh(OAuthTokens old) {
    final running = _refreshing;
    if (running != null) return running;
    final refreshToken = old.refreshToken;
    if (refreshToken == null) expire();
    final task = () async {
      final response = await http.send('POST', '$oauthUrl/token',
          step: currentL10n().coreTrackStepRefreshingLogin('Comick'),
          retries: 1,
          headers: {'Accept': 'application/json'},
          form: {'grant_type': 'refresh_token', 'client_id': clientId, 'refresh_token': refreshToken, 'resource': resourceUrl});
      if (response.status == 400 || response.status == 401) expire();
      checkResponse(response, id);
      final fresh = OAuthTokens.fromTokenResponse(response.map);
      _tokens = fresh;
      await writeJson('oauth', fresh.toJson());
      return fresh;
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
        step: step,
        json: json,
        query: query,
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
        retries: method == 'GET' ? 1 : 0);
    checkResponse(response, id, allowing: allowing);
    return response;
  }

  // MARK: Entries

  static String _publishingStatus(int? status) => switch (status) {
        1 => 'Ongoing',
        2 => 'Completed',
        3 => 'Cancelled',
        4 => 'Hiatus',
        _ => '',
      };

  static TrackerMedia parseItem(Map<String, dynamic> item) {
    final hid = '${item['hid']}';
    final country = item['country'] as String?;
    return TrackerMedia(
      tracker: TrackerId.comick,
      id: hidToInt(hid),
      title: '${item['title']}',
      cover: item['cover_url'] as String?,
      format: switch (country) { 'kr' => 'Manhwa', 'cn' => 'Manhua', 'fr' => 'Manfra', _ => 'Manga' },
      status: _publishingStatus(toInt(item['status'])),
      summary: (item['description'] as String?)?.trim(),
      url: '${item['url'] ?? ''}',
      year: toInt(item['year']),
    );
  }

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    final step = currentL10n().coreTrackStepSearching('Comick');
    if (query.startsWith('id:')) {
      final hid = query.substring(3).trim();
      final response = await _call((t) => _send('GET', '$resourceUrl/titles/$hid', t, step: step, allowing: const {404}));
      final data = response.map['data'];
      return response.status == 404 || data is! Map ? const [] : [parseItem(Map<String, dynamic>.from(data))];
    }
    final response = await _call((t) => _send('GET', '$resourceUrl/titles', t,
        step: step, query: {'q': query.length > 100 ? query.substring(0, 100) : query, 'media_type': 'manga', 'limit': '20'}));
    return [for (final i in (response.map['data'] as List? ?? const [])) parseItem(Map<String, dynamic>.from(i as Map))];
  }

  Future<TrackRecord?> _find(TrackRecord base) async {
    final response = await _call((t) => _send('GET', '$resourceUrl/me/library/${intToHid(base.mediaId)}', t,
        step: currentL10n().coreTrackStepLoadingList('Comick'), allowing: const {404}));
    if (response.status == 404) return null;
    final data = response.map['data'];
    if (data is! Map) return null;
    final progress = data['progress'];
    return base.copyWith(
      title: '${data['title'] ?? base.title}',
      status: (toInt(data['status']) ?? 1).clamp(1, 5),
      lastChapterRead: progress is Map ? double.tryParse('${progress['number']}') ?? 0 : 0,
      score: (toInt(data['rating']) ?? 0).toDouble(),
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
    await _call((t) => _send('PUT', '$resourceUrl/me/library/${intToHid(media.id)}', t,
        step: currentL10n().coreTrackStepUpdating('Comick'),
        json: {
          'status': added.status,
          'progress': added.lastChapterRead > 0 ? {'number': _chapter(added.lastChapterRead)} : null,
        }));
    return added;
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _find(track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    await _call((t) => _send('PATCH', '$resourceUrl/me/library/${intToHid(track.mediaId)}', t,
        step: currentL10n().coreTrackStepUpdating('Comick'),
        json: {
          'rating': track.score.toInt() > 0 ? track.score.toInt() : null,
          'status': track.status,
          'progress': {'number': _chapter(track.lastChapterRead)},
        }));
    return track;
  }

  @override
  Future<void> remove(TrackRecord track) async {
    await _call((t) => _send('DELETE', '$resourceUrl/me/library/${intToHid(track.mediaId)}', t,
        step: currentL10n().coreTrackStepUpdating('Comick'), allowing: const {404}));
  }
}

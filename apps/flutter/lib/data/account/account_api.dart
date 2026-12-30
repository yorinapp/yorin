/// The Yorin account backend over plain HTTP (GoTrue, PostgREST, edge functions), as
/// `contracts/fixtures/sync/README.md` describes it (iOS `YorinAccount/AccountAPI.swift`). Holds the session,
/// refreshes it about a minute before it expires (and once on a 401), and keeps it in a [TokenStore]. No Flutter
/// imports.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'account_models.dart';
import 'account_session.dart';
import 'cloud_json.dart';
import 'cloud_row.dart';
import 'cloud_sync_engine.dart';
import 'continue_on.dart';
import 'setup/setup_row.dart';
import '../../l10n/l10n.dart';

class AccountApi implements CloudSyncRemote {
  AccountApi({required this.config, required TokenStore store, Dio? http, DateTime Function()? now})
    : _store = store, // ignore: prefer_initializing_formals
      // iOS's requests time out after 30 s (`timeoutInterval`), connecting included.
      _http = http ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 30))),
      _now = now ?? DateTime.now;

  final AccountConfig config;
  final TokenStore _store;
  final Dio _http;
  final DateTime Function() _now;
  AccountSession? _session;
  bool _loaded = false;
  Future<AccountSession>? _refreshing;

  /// Bumped by [clear], so a refresh that was in flight when the user signed out doesn't bring the session back.
  int _generation = 0;

  /// Called when the session ends on its own (the refresh token was revoked), so the app can show it.
  void Function()? onSignedOut;

  /// The saved session, read once from the store.
  Future<AccountSession?> loadSession() async {
    if (!_loaded) {
      _session = await _store.load();
      _loaded = true;
    }
    return _session;
  }

  AccountSession? get session => _session;

  // Sign in.

  /// The page to open in the system's web authentication session.
  Uri authorizeUrl(AccountProvider provider, Pkce pkce) => config.endpoint('auth/v1/authorize', {
    'provider': provider.name,
    'redirect_to': config.redirect,
    'code_challenge': pkce.challenge,
    'code_challenge_method': 's256',
  });

  /// Finishes an OAuth sign-in from the `yorin://auth-callback?code=…` it returned to.
  Future<AccountSession> completeSignIn(Uri callback, Pkce pkce) async {
    // GoTrue reports errors in the query, or in the fragment for implicit-style redirects.
    final items = <String, String>{...callback.queryParameters};
    if (callback.fragment.isNotEmpty) {
      items.addAll(Uri.splitQueryString(callback.fragment));
    }
    final message = items['error_description'] ?? items['error'];
    if (message != null) throw AccountHttpError(400, message.replaceAll('+', ' '));
    final code = items['code'];
    if (code == null) throw const AccountInvalidResponse();
    final data = await send(
      'auth/v1/token',
      method: 'POST',
      query: {'grant_type': 'pkce'},
      body: {'auth_code': code, 'code_verifier': pkce.verifier},
      authorized: false,
    );
    return _adopt(data);
  }

  /// Finishes a QR sign-in: the `token_hash` the phone's approval produced becomes this device's own session.
  Future<AccountSession> verifyMagicLink(String tokenHash) async {
    final data = await send(
      'auth/v1/verify',
      method: 'POST',
      body: {'type': 'magiclink', 'token_hash': tokenHash},
      authorized: false,
    );
    return _adopt(data);
  }

  /// Ends the session on the server (best effort) and forgets it here.
  Future<void> signOut() async {
    if (_session != null) {
      try {
        await send('auth/v1/logout', method: 'POST', body: {}, authorized: true, retry: false);
      } catch (_) {}
    }
    await clear();
  }

  /// Forgets the session without asking the server (after deleting the account).
  Future<void> clear() async {
    _session = null;
    _refreshing = null;
    _generation++;
    _loaded = true;
    await _store.save(null);
  }

  Future<AccountSession> _adopt(String data) async {
    final session = sessionFrom(data, _now());
    _session = session;
    _refreshing = null;
    _generation++;
    _loaded = true;
    await _store.save(session);
    return session;
  }

  static AccountSession sessionFrom(String data, DateTime now) {
    final json = Cj.object(_decode(data));
    final access = Cj.string(json?['access_token']);
    final refresh = Cj.string(json?['refresh_token']);
    final user = Cj.object(json?['user']);
    final userId = Cj.string(user?['id']);
    if (access == null || refresh == null || user == null || userId == null) throw const AccountInvalidResponse();
    final at = Cj.number(json!['expires_at']);
    final expiresAt = at != null
        ? DateTime.fromMillisecondsSinceEpoch((at * 1000).round())
        : now.add(Duration(milliseconds: ((Cj.number(json['expires_in']) ?? 3600) * 1000).round()));
    final metadata = Cj.object(user['user_metadata']) ?? const {};
    return AccountSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expiresAt,
      userId: userId,
      email: Cj.string(user['email']),
      providerName:
          Cj.string(metadata['full_name']) ?? Cj.string(metadata['name']) ?? Cj.string(metadata['user_name']),
      providerAvatar: Cj.string(metadata['avatar_url']) ?? Cj.string(metadata['picture']),
    );
  }

  // Tokens.

  /// A current access token, refreshed when it expires within a minute.
  Future<String> accessToken() async {
    final session = _session ?? await loadSession();
    if (session == null) throw const AccountSignedOut();
    if (session.expiresAt.difference(_now()).inSeconds > 60) return session.accessToken;
    return (await refresh()).accessToken;
  }

  /// Refreshes the session (one refresh at a time). A refused refresh token signs out.
  Future<AccountSession> refresh() {
    final running = _refreshing;
    if (running != null) return running;
    final current = _session;
    if (current == null) return Future.error(const AccountSignedOut());
    final task = _refresh(current);
    _refreshing = task;
    return task.whenComplete(() {
      if (identical(_refreshing, task)) _refreshing = null;
    });
  }

  Future<AccountSession> _refresh(AccountSession current) async {
    final generation = _generation;
    try {
      final data = await send(
        'auth/v1/token',
        method: 'POST',
        query: {'grant_type': 'refresh_token'},
        body: {'refresh_token': current.refreshToken},
        authorized: false,
      );
      var fresh = sessionFrom(data, _now());
      // The refresh response's user may lack the provider's metadata; keep what sign-in saw.
      fresh = fresh.withProvider(
        name: fresh.providerName ?? current.providerName,
        avatar: fresh.providerAvatar ?? current.providerAvatar,
      );
      // Signed out (or signed in again) while this refresh ran: its tokens belong to a session that is gone.
      if (generation != _generation) throw const AccountSignedOut();
      _session = fresh;
      await _store.save(fresh);
      return fresh;
    } on AccountHttpError catch (e) {
      if (e.status >= 400 && e.status <= 403) {
        if (generation != _generation) throw const AccountSignedOut();
        await clear();
        onSignedOut?.call();
        throw const AccountSignedOut();
      }
      rethrow;
    }
  }

  // Requests.

  /// Sends a request with the project's key and, when [authorized], the session's token; a 401 refreshes once and
  /// tries again. Returns the body of a 2xx answer as text.
  Future<String> send(
    String path, {
    String method = 'GET',
    Map<String, String> query = const {},
    JsonMap? body,
    Map<String, String> headers = const {},
    required bool authorized,
    bool retry = true,
  }) async {
    final url = config.endpoint(path, query);
    final requestHeaders = <String, Object>{'apikey': config.key, 'Accept': 'application/json'};
    if (authorized) requestHeaders['Authorization'] = 'Bearer ${await accessToken()}';
    String? payload;
    if (body != null) {
      requestHeaders['Content-Type'] = 'application/json';
      payload = Cj.encode(body);
    }
    requestHeaders.addAll(headers);
    final Response<List<int>> response;
    try {
      response = await _http.requestUri<List<int>>(
        url,
        data: payload == null ? null : Uint8List.fromList(utf8.encode(payload)),
        options: Options(
          method: method,
          headers: requestHeaders,
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
    } on DioException catch (e) {
      throw AccountHttpError(0, e.message ?? currentL10n().coreNetworkRequestFailed);
    }
    final status = response.statusCode ?? 0;
    final text = utf8.decode(response.data ?? const [], allowMalformed: true);
    if (status == 401 && authorized && retry && _session != null) {
      await refresh();
      return send(path, method: method, query: query, body: body, headers: headers, authorized: true, retry: false);
    }
    if (status < 200 || status >= 300) {
      if (status == 403) {
        final code = betaCode(text);
        if (code != null) throw code == 'beta_blocked' ? const AccountBetaBlocked() : const AccountWaitlist();
      }
      throw AccountHttpError(status, message(text));
    }
    return text;
  }

  static Object? _decode(String text) {
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  static String message(String data) {
    final json = Cj.object(_decode(data));
    if (json == null) return data.length > 200 ? data.substring(0, 200) : data;
    for (final key in const ['msg', 'message', 'error_description', 'error', 'hint']) {
      final text = Cj.string(json[key]);
      if (text != null && text.isNotEmpty) return human(text);
    }
    return '';
  }

  /// `quota_exceeded: this account …` → `This account …`.
  static String human(String text) {
    final index = text.indexOf(': ');
    if (index < 0) return text;
    final code = text.substring(0, index);
    if (code.isEmpty || !code.codeUnits.every((c) => c == 95 || (c >= 97 && c <= 122))) return text;
    final rest = text.substring(index + 2);
    if (rest.isEmpty) return rest;
    return rest[0].toUpperCase() + rest.substring(1);
  }

  /// `beta_waitlist` / `beta_blocked` from a PostgREST error (`details`, or the start of `message`).
  static String? betaCode(String data) {
    final json = Cj.object(_decode(data));
    if (json == null) return null;
    for (final key in const ['details', 'message']) {
      final text = Cj.string(json[key]);
      if (text == null) continue;
      for (final code in const ['beta_waitlist', 'beta_blocked']) {
        if (text.startsWith(code)) return code;
      }
    }
    return null;
  }

  Object? _json(String data) {
    if (data.isEmpty) return null;
    try {
      return jsonDecode(data);
    } on FormatException {
      throw const AccountInvalidResponse();
    }
  }

  String _userId() {
    final session = _session;
    if (session == null) throw const AccountSignedOut();
    return session.userId;
  }

  List<JsonMap> _rows(String data) => (Cj.array(_json(data)) ?? const []).map(Cj.object).whereType<JsonMap>().toList();

  // Profile, devices, account.

  Future<AccountProfile> profile() async {
    final id = _userId();
    final data = await send('rest/v1/profiles', query: {
      'user_id': 'eq.$id',
      'select': 'display_name,avatar_url,friend_code,share_activity',
    }, authorized: true);
    final rows = _rows(data);
    if (rows.isEmpty) throw const AccountInvalidResponse();
    return AccountProfile.fromJson(rows.first);
  }

  /// Changes the display name and/or the feed switch.
  Future<void> updateProfile({String? displayName, bool? shareActivity}) async {
    final id = _userId();
    final body = <String, Object?>{
      if (displayName != null) 'display_name': displayName.length > 40 ? displayName.substring(0, 40) : displayName,
      'share_activity': ?shareActivity,
    };
    if (body.isEmpty) return;
    await send('rest/v1/profiles',
        method: 'PATCH', query: {'user_id': 'eq.$id'}, body: body, headers: {'Prefer': 'return=minimal'}, authorized: true);
  }

  /// Registers (or refreshes) this install in the device list.
  Future<void> registerDevice({
    required String id,
    required String name,
    required AccountPlatform platform,
    required String appVersion,
  }) async {
    await send(
      'rest/v1/devices',
      method: 'POST',
      body: {
        'id': id,
        'name': name,
        'platform': platform.name,
        'app_version': appVersion,
        'last_seen': CloudTime.format(_now().millisecondsSinceEpoch),
      },
      headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'},
      authorized: true,
    );
  }

  Future<List<AccountDevice>> devices() async {
    final data = await send('rest/v1/devices',
        query: {'select': 'id,name,platform,app_version,last_seen', 'order': 'last_seen.desc'}, authorized: true);
    return _rows(data).map(AccountDevice.fromJson).whereType<AccountDevice>().toList();
  }

  Future<void> removeDevice(String id) async {
    await send('rest/v1/devices',
        method: 'DELETE', query: {'id': 'eq.$id'}, headers: {'Prefer': 'return=minimal'}, authorized: true);
  }

  /// Marks this install seen (after each successful sync).
  Future<void> touchDevice({required String id, required String appVersion}) async {
    await send('rest/v1/rpc/touch_device',
        method: 'POST', body: {'p_id': id, 'p_app_version': appVersion}, authorized: true);
  }

  /// Everything the account holds, as the server's JSON export.
  Future<String> exportAccount() => send('functions/v1/export-account', authorized: true);

  /// Deletes the account and everything in it on the server, then forgets the session.
  Future<void> deleteAccount() async {
    await send('functions/v1/delete-account', method: 'POST', body: {'confirm': 'DELETE'}, authorized: true);
    await clear();
  }

  // QR sign-in.

  /// New device: asks for a code to show as a QR.
  Future<DeviceLoginStart> startDeviceLogin({required String deviceName, required AccountPlatform platform}) async {
    final data = await send(
      'functions/v1/device-login',
      method: 'POST',
      body: {'action': 'start', 'device_name': deviceName, 'platform': platform.name},
      authorized: false,
    );
    final answer = Cj.object(_json(data));
    final code = Cj.string(answer?['code']);
    final pair = Cj.string(answer?['pair_code']);
    if (code == null || pair == null) throw const AccountInvalidResponse();
    final expires = CloudTime.parse(Cj.string(answer!['expires_at']) ?? '');
    return DeviceLoginStart(
      code: code,
      pairCode: pair,
      expiresAt: expires == null
          ? _now().add(const Duration(minutes: 5))
          : DateTime.fromMillisecondsSinceEpoch(expires),
    );
  }

  /// New device: whether the phone approved yet.
  Future<DeviceLoginPoll> pollDeviceLogin(String code) async {
    final data = await send('functions/v1/device-login',
        method: 'POST', body: {'action': 'poll', 'code': code}, authorized: false);
    final answer = Cj.object(_json(data));
    switch (Cj.string(answer?['status'])) {
      case 'approved':
        final hash = Cj.string(answer!['token_hash']);
        if (hash == null) throw const AccountInvalidResponse();
        return DeviceLoginApproved(hash);
      case 'expired':
        return const DeviceLoginExpired();
      default:
        return const DeviceLoginPending();
    }
  }

  /// Phone: approves the code it scanned, with its own session (its tokens never leave it).
  Future<DeviceLoginApproval> approveDeviceLogin(String code) async {
    try {
      final data = await send('functions/v1/device-login',
          method: 'POST', body: {'action': 'approve', 'code': code}, authorized: true);
      final answer = Cj.object(_json(data)) ?? const {};
      return DeviceLoginApproval(
        deviceName: Cj.string(answer['device_name']) ?? '',
        platform: Cj.string(answer['platform']) ?? '',
        pairCode: Cj.string(answer['pair_code']),
      );
    } on AccountHttpError catch (e) {
      if (e.status == 410) throw const AccountCodeExpired();
      if (e.status == 409) throw const AccountCodeUsed();
      rethrow;
    }
  }

  // Sync.

  /// One page of `sync_pull` after [cursor].
  @override
  Future<CloudPullPage> pull({required int cursor, required int limit}) async {
    final data = await send('rest/v1/rpc/sync_pull',
        method: 'POST', body: {'p_cursor': cursor, 'p_limit': limit}, authorized: true);
    return CloudPullPage.fromJson(_json(data));
  }

  /// `sync_push` of at most 2000 rows; returns how many rows changed on the server.
  @override
  Future<int> push(List<CloudRow> rows) async {
    if (rows.length > CloudSyncEngine.maxPushRows) throw ArgumentError('sync_push takes at most 2000 rows');
    final changes = <String, Object?>{
      for (final table in CloudTable.values)
        table.name: [for (final row in rows) if (row.table == table) row.toJson()],
    };
    final data = await send('rest/v1/rpc/sync_push', method: 'POST', body: {'p_changes': changes}, authorized: true);
    return (Cj.number(_json(data)) ?? 0).truncate();
  }

  /// `sync_push` of setup rows only (at most 2000).
  @override
  Future<void> pushSetup(List<SetupRow> rows) async {
    if (rows.length > CloudSyncEngine.maxPushRows) throw ArgumentError('sync_push takes at most 2000 rows');
    await send('rest/v1/rpc/sync_push',
        method: 'POST',
        body: {
          'p_changes': {'setup': [for (final row in rows) row.toJson()]},
        },
        authorized: true);
  }

  /// One page of `setup_pull` after [cursor]: only `setup` rows, paged like `sync_pull`.
  @override
  Future<CloudPullPage> setupPull({required int cursor, required int limit}) async {
    final data = await send('rest/v1/rpc/setup_pull',
        method: 'POST', body: {'p_cursor': cursor, 'p_limit': limit}, authorized: true);
    return CloudPullPage.fromJson(_json(data));
  }

  // Continue on.

  /// Writes this device's now-playing row (`now_playing_set`); the server stamps `at`.
  Future<void> nowPlayingSet({required String device, required NowPlayingRecord record}) async {
    await send('rest/v1/rpc/now_playing_set',
        method: 'POST', body: {'p_device': device, 'p_data': record.dataJson}, authorized: true);
  }

  /// Deletes this device's now-playing row.
  Future<void> nowPlayingClear(String device) async {
    await send('rest/v1/rpc/now_playing_clear', method: 'POST', body: {'p_device': device}, authorized: true);
  }

  /// Every device's row (own-only by RLS).
  Future<List<NowPlayingRow>> nowPlaying() async {
    final data = await send('rest/v1/now_playing', query: {'select': 'device_id,data,at'}, authorized: true);
    return _rows(data).map(NowPlayingRow.fromRest).whereType<NowPlayingRow>().toList();
  }

  // Closed beta.

  Future<BetaStatus> betaStatus() async {
    final data = await send('rest/v1/rpc/beta_status', method: 'POST', body: {}, authorized: true);
    return BetaStatus.fromName(Cj.string(_json(data))) ?? BetaStatus.waitlist;
  }

  /// Codes are matched without case, spaces or dashes.
  Future<InviteResult> redeemInvite(String code) async {
    final cleaned = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (cleaned.length < 6) return InviteResult.invalid;
    final data = await send('rest/v1/rpc/redeem_invite', method: 'POST', body: {'p_code': cleaned}, authorized: true);
    return InviteResult.fromRaw(Cj.string(_json(data))) ?? InviteResult.invalid;
  }

  // Friends.

  Future<FriendRequestResult> requestFriend(String code) async {
    final cleaned = code.toUpperCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final data = await send('rest/v1/rpc/request_friend', method: 'POST', body: {'p_code': cleaned}, authorized: true);
    final result = FriendRequestResult.fromRaw(Cj.string(_json(data)));
    if (result == null) throw const AccountInvalidResponse();
    return result;
  }

  Future<List<AccountFriend>> friendList() async {
    final data = await send('rest/v1/rpc/friend_list', method: 'POST', body: {}, authorized: true);
    return _rows(data).map(AccountFriend.fromJson).whereType<AccountFriend>().toList();
  }

  Future<void> acceptFriend(String userId) async {
    await send('rest/v1/rpc/accept_friend', method: 'POST', body: {'p_user': userId}, authorized: true);
  }

  /// Removes a friend, declines their request or withdraws mine.
  Future<void> removeFriend(String other) async {
    final me = _userId();
    await send(
      'rest/v1/friendships',
      method: 'DELETE',
      query: {'or': '(and(requester.eq.$me,addressee.eq.$other),and(requester.eq.$other,addressee.eq.$me))'},
      headers: {'Prefer': 'return=minimal'},
      authorized: true,
    );
  }

  Future<void> recommend({required String to, required String kind, required SharedTitle item, required String note}) async {
    await send(
      'rest/v1/recommendations',
      method: 'POST',
      body: {
        'recipient': to,
        'kind': kind,
        'item': item.toJson(),
        'note': note.length > 280 ? note.substring(0, 280) : note,
      },
      headers: {'Prefer': 'return=minimal'},
      authorized: true,
    );
  }

  /// Recommendations sent to me, newest first.
  Future<List<AccountRecommendation>> inbox() async {
    final me = _userId();
    final data = await send('rest/v1/recommendations',
        query: {'recipient': 'eq.$me', 'order': 'created_at.desc', 'limit': '50'}, authorized: true);
    return _rows(data).map(AccountRecommendation.fromJson).whereType<AccountRecommendation>().toList();
  }

  Future<void> markSeen(String id) async {
    await send('rest/v1/recommendations',
        method: 'PATCH',
        query: {'id': 'eq.$id'},
        body: {'seen': true},
        headers: {'Prefer': 'return=minimal'},
        authorized: true);
  }

  /// My events and friends' who share, newest first.
  Future<List<AccountActivity>> feed() async {
    final data = await send('rest/v1/activity', query: {'order': 'created_at.desc', 'limit': '50'}, authorized: true);
    return _rows(data).map(AccountActivity.fromJson).whereType<AccountActivity>().toList();
  }

  /// Posts to the feed; the server refuses unless `share_activity` is on.
  Future<void> postActivity({required String kind, required SharedTitle item}) async {
    await send('rest/v1/activity',
        method: 'POST', body: {'kind': kind, 'item': item.toJson()}, headers: {'Prefer': 'return=minimal'}, authorized: true);
  }
}

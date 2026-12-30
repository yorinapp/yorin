/// A client for one Jellyfin or Emby account over [MediaHttp] (port of `MediaCore/Jellyfin/JellyfinClient.swift`).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/media/media_http.dart';
import '../../l10n/l10n.dart';
import 'jellyfin_models.dart';

sealed class JellyfinError implements Exception {
  const JellyfinError();

  /// 401/403: wrong username or password, or the token was revoked.
  static const unauthorized = JellyfinUnauthorized();

  /// The address answered, but not as a Jellyfin or Emby server.
  static const notAServer = JellyfinNotAServer();
  static const invalidAddress = JellyfinInvalidAddress();

  String get message;

  @override
  String toString() => message;
}

class JellyfinUnauthorized extends JellyfinError {
  const JellyfinUnauthorized();
  @override
  String get message => currentL10n().serversWrongLogin;
}

class JellyfinNotAServer extends JellyfinError {
  const JellyfinNotAServer();
  @override
  String get message => currentL10n().serversNotAServer;
}

class JellyfinInvalidAddress extends JellyfinError {
  const JellyfinInvalidAddress();
  @override
  String get message => currentL10n().serversBadAddress;
}

class JellyfinHttpError extends JellyfinError {
  const JellyfinHttpError(this.status);
  final int status;
  @override
  String get message => status == 404 ? currentL10n().serversNotFound : currentL10n().serversHttpStatus(status);
}

/// A client for one server account. `token` and `userId` are empty before sign-in. The token only travels in a
/// request header, and [toString] never prints it.
class JellyfinClient {
  const JellyfinClient({
    required this._http,
    required this.base,
    required this.kind,
    required this.info,
    this._token,
    this.userId = '',
  });

  final MediaHttp _http;
  final String base;
  final JellyfinServerKind kind;
  final JellyfinClientInfo info;
  final String? _token;
  final String userId;

  @override
  String toString() => 'JellyfinClient($base, ${kind.name}, user $userId)';

  /// The client for a signed-in account.
  JellyfinClient signedIn({required String token, required String userId}) =>
      JellyfinClient(http: _http, base: base, kind: kind, info: info, token: token, userId: userId);

  /// The auth headers, for requests and for the player.
  Map<String, String> get headers => info.headers(kind, _token);

  Future<List<int>> _call(MediaHttpMethod method, String path, {Map<String, Object?>? body}) async {
    final headers = {...this.headers, 'Accept': 'application/json'};
    Uint8List? data;
    if (body != null) {
      headers['Content-Type'] = 'application/json';
      data = Uint8List.fromList(utf8.encode(jsonEncode(body)));
    }
    final response = await _http.send(method, base + path, headers: headers, body: data);
    final status = response.status;
    if (status >= 200 && status < 300) return response.body;
    if (status == 401 || status == 403) throw JellyfinError.unauthorized;
    throw JellyfinHttpError(status);
  }

  Future<Object> _get(String path) async {
    final json = JellyfinJson.parse(await _call(MediaHttpMethod.get, path));
    if (json == null) throw JellyfinError.notAServer;
    return json;
  }

  /// `GET /System/Info/Public`: is it a server, which kind, its name and id.
  Future<JellyfinServerInfo> systemInfo() async {
    Object json;
    try {
      json = await _get(JellyfinPaths.systemInfo);
    } on JellyfinHttpError catch (e) {
      if (e.status == 404) throw JellyfinError.notAServer;
      rethrow;
    }
    final info = json is Map ? JellyfinServerInfo.fromJson(json.cast<String, Object?>()) : null;
    if (info == null) throw JellyfinError.notAServer;
    return info;
  }

  /// Signs in with a username and password (used once, never stored).
  Future<JellyfinAuthResult> authenticate({required String username, required String password}) async {
    final data = await _call(MediaHttpMethod.post, JellyfinPaths.authenticate, body: {'Username': username, 'Pw': password});
    final json = JellyfinJson.parse(data);
    final result = json is Map ? JellyfinMapping.authResult(json.cast<String, Object?>()) : null;
    if (result == null) throw JellyfinError.notAServer;
    return result;
  }

  /// Ends this device's session on the server (best effort).
  Future<void> logout() async {
    try {
      await _call(MediaHttpMethod.post, JellyfinPaths.logout);
    } on Object {
      // best effort
    }
  }

  Future<List<JellyfinLibrary>> libraries() async => JellyfinMapping.libraries(await _get(JellyfinPaths.views(userId)));

  /// A page of a library ([start] = how many were loaded) and the library's total count.
  Future<({List<JellyfinCard> cards, int total})> library(String parent, {required int start, List<String>? types}) async {
    final json = await _get(types == null
        ? JellyfinPaths.library(userId, parent, start)
        : JellyfinPaths.items(userId, parent, types, start));
    final total = json is Map ? (JellyfinJson.int_(json.cast<String, Object?>(), 'TotalRecordCount') ?? 0) : 0;
    return (cards: JellyfinMapping.cards(base, json), total: total);
  }

  /// Movie and show counts (`/Items/Counts`, one cheap call), or null when the answer has neither.
  Future<JellyfinCounts?> counts() async => JellyfinCounts.fromJson(await _get(JellyfinPaths.counts(userId)));

  Future<List<JellyfinCard>> latest(String parent) async =>
      JellyfinMapping.cards(base, await _get(JellyfinPaths.latest(userId, parent)));

  Future<List<JellyfinCard>> resume() async => JellyfinMapping.cards(base, await _get(JellyfinPaths.resume(userId)));

  Future<List<JellyfinCard>> nextUp() async => JellyfinMapping.cards(base, await _get(JellyfinPaths.nextUp(userId)));

  Future<List<JellyfinCard>> search(String query) async {
    if (query.trim().isEmpty) return const [];
    return JellyfinMapping.cards(base, await _get(JellyfinPaths.search(userId, query)));
  }

  /// A title as the server describes it (details, movies' media sources and watch state).
  Future<Map<String, Object?>> item(String id) async {
    final json = await _get(JellyfinPaths.item(userId, id));
    if (json is! Map) throw JellyfinError.notAServer;
    return json.cast<String, Object?>();
  }

  Future<List<JellyfinEpisode>> episodes(String series) async =>
      JellyfinMapping.episodes(base, await _get(JellyfinPaths.episodes(userId, series)));

  Future<JellyfinPlaybackInfo> playbackInfo(String item) async {
    final json = await _get(JellyfinPaths.playbackInfo(userId, item));
    return JellyfinMapping.playbackInfo(base, item, json is Map ? json.cast<String, Object?>() : const {});
  }

  /// `POST /Items/{id}/PlaybackInfo` with a device profile: the server decides per source what can direct play and
  /// what needs a transcode (and gives that transcode's URL). The raw answer, for the stream resolver.
  Future<Map<String, Object?>> playbackInfoFor(String item, Map<String, Object?> body, {int? maxStreamingBitrate}) async {
    final bitrate = maxStreamingBitrate == null ? '' : '&MaxStreamingBitrate=$maxStreamingBitrate';
    final data = await _call(
      MediaHttpMethod.post,
      '/Items/$item/PlaybackInfo?UserId=$userId&StartTimeTicks=0&AutoOpenLiveStream=false$bitrate',
      body: body,
    );
    final json = JellyfinJson.parse(data);
    return json is Map ? json.cast<String, Object?>() : const {};
  }

  Future<void> reportPlaying(JellyfinReport report) => _call(MediaHttpMethod.post, JellyfinPaths.playing, body: report.playing);

  Future<void> reportProgress(JellyfinReport report, {required bool paused}) =>
      _call(MediaHttpMethod.post, JellyfinPaths.progress, body: report.progress(paused: paused));

  Future<void> reportStopped(JellyfinReport report) =>
      _call(MediaHttpMethod.post, JellyfinPaths.stopped, body: report.stopped);

  /// Marks an item watched (or not) on the server.
  Future<void> setPlayed(String item, {required bool played}) =>
      _call(played ? MediaHttpMethod.post : MediaHttpMethod.delete, JellyfinPaths.played(userId, item));
}

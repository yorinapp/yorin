import 'dart:convert';

import '../source_ids.dart';

/// The client side of Yorin Server, pure (`contracts/fixtures/yorin-server`, `docs/yorin-server.md`). A port of
/// MangaKit's `YorinServerRules` (the reference is Android's `YorinServerRules.kt`); every fixture case must pass.
abstract final class YorinServerRules {
  static const defaultPort = 4610;
  static const supportedApiVersion = 1;
  static const defaultName = 'Yorin Server';
  static const addonKeyScheme = 'yorin-server://';

  static const mihon = 'mihon';
  static const suwayomi = 'suwayomi';
  static const cloudstream = 'cloudstream';

  /// CloudStream's anime `TvType`s. The add-on serves them as `series` and `movie`, so the app reads the extension's
  /// types to list it under Anime too.
  static const animeTvTypes = {'Anime', 'AnimeMovie', 'OVA'};

  /// How an extension belongs to Anime: `only` (every type is anime: its search results go under Anime) or `also`
  /// (it shows in Anime's sources as well); null when it has no anime type. iOS `YorinServerRules.animeKind`.
  static String? animeKind(List<String> tvTypes) {
    final anime = tvTypes.where(animeTvTypes.contains).length;
    if (anime == 0) return null;
    return anime == tvTypes.length ? 'only' : 'also';
  }

  /// Engines this client knows, in display order.
  static const engineIds = [mihon, suwayomi, cloudstream];

  /// The engine whose request checks the token, first usable in this order.
  static const _probeOrder = [cloudstream, suwayomi, mihon];
  static const _statuses = {'off', 'downloading', 'starting', 'running', 'failed'};

  // Pairing

  static String serverIdKey(String baseUrl) => 'yorin/$baseUrl';

  static int serverId(String baseUrl) => md5SourceId(serverIdKey(baseUrl));

  /// The trimmed access key, or null when it isn't one.
  static String? token(String input) {
    final trimmed = input.trim();
    return _isToken(trimmed) ? trimmed : null;
  }

  static bool _isToken(String s) =>
      s.length == 43 && utf8.encode(s).length == 43 && utf8.encode(s).every((b) => _isAlnum(b) || b == 0x2D || b == 0x5F);

  static bool _isAlnum(int b) => (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A);

  /// What the user scanned (`yorin://server?url=…&token=…&id=…`), pasted or typed.
  static Pairing parsePairing(String input) {
    try {
      return _parse(input.trim());
    } on _Failure catch (failure) {
      return PairingInvalid(failure.error);
    }
  }

  static Pairing _parse(String raw) {
    if (raw.isEmpty) throw const _Failure(PairingError.empty);
    if (raw.toLowerCase().startsWith('yorin://')) {
      final rest = _before(raw.substring('yorin://'.length), '#');
      var path = _before(rest, '?');
      while (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
      if (path.toLowerCase() != 'server') throw const _Failure(PairingError.notServerLink);
      final params = queryParams(_after(rest, '?'));
      final url = (params['url'] ?? '').trim();
      if (url.isEmpty) throw const _Failure(PairingError.missingUrl);
      final (base, _) = _address(url, allowPath: false);
      final token = (params['token'] ?? '').trim();
      if (token.isEmpty) throw const _Failure(PairingError.missingToken);
      if (!_isToken(token)) throw const _Failure(PairingError.badToken);
      final id = params['id']?.trim();
      return PairingAddress(baseUrl: base, token: token, remoteId: id == null || id.isEmpty ? null : id);
    }
    final (base, segments) = _address(raw, allowPath: true);
    final first = segments.firstOrNull;
    String? token;
    if (first == null || first == 'yorin.json') {
      token = null;
    } else if (_isToken(first)) {
      token = first;
    } else {
      throw const _Failure(PairingError.badToken);
    }
    return PairingAddress(baseUrl: base, token: token);
  }

  static String _before(String s, String marks) {
    for (var i = 0; i < s.length; i++) {
      if (marks.contains(s[i])) return s.substring(0, i);
    }
    return s;
  }

  static String _after(String s, String mark) {
    final index = s.indexOf(mark);
    return index < 0 ? '' : s.substring(index + 1);
  }

  /// `scheme://host[:port]` and the path's non-empty segments.
  static (String, List<String>) _address(String raw, {required bool allowPath}) {
    String? scheme;
    var rest = raw;
    final schemeEnd = raw.indexOf('://');
    if (schemeEnd >= 0) {
      final name = raw.substring(0, schemeEnd).toLowerCase();
      scheme = name;
      rest = raw.substring(schemeEnd + 3);
      if (name != 'http' && name != 'https') throw const _Failure(PairingError.badScheme);
    }
    rest = _before(rest, '?#');
    final slash = rest.indexOf('/');
    final authorityFull = slash < 0 ? rest : rest.substring(0, slash);
    final authority = authorityFull.split('@').last;
    final path = slash < 0 ? '' : rest.substring(slash);
    final whitespace = RegExp(r'\s');
    if (authority.isEmpty || authority.contains(whitespace) || path.contains(whitespace)) {
      throw const _Failure(PairingError.badUrl);
    }
    String host;
    String? port;
    if (authority.startsWith('[')) {
      final end = authority.indexOf(']');
      if (end < 0) throw const _Failure(PairingError.badUrl);
      final literal = authority.substring(1, end).toLowerCase();
      if (literal.isEmpty || !_isIPv6(literal) || !literal.contains(':')) throw const _Failure(PairingError.badUrl);
      final tail = authority.substring(end + 1);
      if (tail.isEmpty) {
        port = null;
      } else if (tail.startsWith(':')) {
        port = tail.substring(1);
      } else {
        throw const _Failure(PairingError.badUrl);
      }
      host = '[$literal]';
    } else if (':'.allMatches(authority).length >= 2) {
      final literal = authority.toLowerCase();
      if (!_isIPv6(literal)) throw const _Failure(PairingError.badUrl);
      host = '[$literal]';
    } else {
      final name = _before(authority, ':').toLowerCase();
      port = authority.contains(':') ? _after(authority, ':') : null;
      if (name.isEmpty || !_isHostName(name) || name.startsWith('.') || name.startsWith('-')) {
        throw const _Failure(PairingError.badUrl);
      }
      host = name;
    }
    int? portNumber;
    if (port != null) {
      final digits = utf8.encode(port);
      final n = int.tryParse(port);
      if (digits.length > 5 || port.isEmpty || !digits.every((b) => b >= 0x30 && b <= 0x39) || n == null ||
          n < 1 || n > 65535) {
        throw const _Failure(PairingError.badPort);
      }
      portNumber = n;
    } else if (scheme == null) {
      portNumber = defaultPort;
    }
    final base = '${scheme ?? 'http'}://$host${portNumber == null ? '' : ':$portNumber'}';
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (!allowPath && segments.isNotEmpty) throw const _Failure(PairingError.badUrl);
    return (base, segments);
  }

  static bool _isIPv6(String s) =>
      s.isNotEmpty && utf8.encode(s).every((b) => (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x66) || b == 0x3A || b == 0x2E);

  static bool _isHostName(String s) =>
      s.isNotEmpty && utf8.encode(s).every((b) => (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x7A) || b == 0x2E || b == 0x2D);

  /// Query parameters, percent-decoded (`+` stays `+`); the first of a repeated name wins.
  static Map<String, String> queryParams(String query) {
    final out = <String, String>{};
    for (final part in query.split('&').where((p) => p.isNotEmpty)) {
      final name = _percentDecode(_before(part, '='));
      out.putIfAbsent(name, () => _percentDecode(_after(part, '=')));
    }
    return out;
  }

  static String _percentDecode(String s) {
    if (!s.contains('%')) return s;
    final input = utf8.encode(s);
    final bytes = <int>[];
    var i = 0;
    while (i < input.length) {
      final hi = i + 2 < input.length ? _hex(input[i + 1]) : null;
      final lo = i + 2 < input.length ? _hex(input[i + 2]) : null;
      if (input[i] == 0x25 && hi != null && lo != null) {
        bytes.add(hi * 16 + lo);
        i += 3;
      } else {
        bytes.add(input[i]);
        i += 1;
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static int? _hex(int b) => b >= 0x30 && b <= 0x39
      ? b - 0x30
      : b >= 0x41 && b <= 0x46
          ? b - 0x41 + 10
          : b >= 0x61 && b <= 0x66
              ? b - 0x61 + 10
              : null;

  // yorin.json

  /// The body of `GET /yorin.json` answered with 200; null when it isn't a Yorin server.
  static ServerInfo? parseInfo(String body) {
    final root = _parseJson(body);
    if (root is! Map) return null;
    final apiVersion = _count(root['apiVersion']);
    if (apiVersion == null || apiVersion < 1) return null;
    final remoteId = _nonEmpty((root['serverId'] is String ? root['serverId'] as String : null)?.trim());
    final name = _nonEmpty((root['name'] is String ? root['name'] as String : null)?.trim()) ?? defaultName;
    final version = root['version'] is String ? root['version'] as String : null;
    if (apiVersion > supportedApiVersion) {
      return ServerInfo(remoteId: remoteId, name: name, version: version, apiVersion: apiVersion, engines: const []);
    }
    final byId = <String, Engine>{};
    for (final e in (root['engines'] is List ? root['engines'] as List : const []).whereType<Map>()) {
      final id = e['id'];
      if (id is! String || !engineIds.contains(id) || byId.containsKey(id)) continue;
      final status = e['status'];
      byId[id] = Engine(
        id: id,
        status: status is String && _statuses.contains(status) ? status : 'unknown',
        extensions: id == cloudstream ? _count(e['extensions']) : null,
        version: id == suwayomi && e['version'] is String ? e['version'] as String : null,
        downloadBytes: id == suwayomi ? _count(e['downloadBytes']) : null,
        error: e['error'] is String ? e['error'] as String : null,
      );
    }
    return ServerInfo(
      remoteId: remoteId,
      name: name,
      version: version,
      apiVersion: apiVersion,
      engines: [for (final id in engineIds) ?byId[id]],
    );
  }

  static Object? _parseJson(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  static String? _nonEmpty(String? s) => s == null || s.isEmpty ? null : s;

  /// A JSON whole number >= 0 (not a string, boolean or fraction).
  static int? _count(Object? value) => value is int && value >= 0 ? value : null;

  static String addonKey(int serverId, String internalName) => '$addonKeyScheme$serverId/$internalName';

  static String pathSegment(String s) {
    final out = StringBuffer();
    for (final b in utf8.encode(s)) {
      if (_isAlnum(b) || b == 0x2D || b == 0x2E || b == 0x5F || b == 0x7E) {
        out.writeCharCode(b);
      } else {
        out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  // Connection state

  /// The engine whose request checks the token, or null when none is usable.
  static String? probeEngine(ServerInfo info) {
    final usable = [for (final e in info.engines) if (e.usable) e.id];
    for (final id in _probeOrder) {
      if (usable.contains(id)) return id;
    }
    return null;
  }

  /// The engines usable once connected.
  static List<String> readyEngines(ServerInfo info) => [for (final e in info.engines) if (e.usable) e.id];

  /// Where the check of `GET /yorin.json` ([info]) and, when one was sent, the token probe ([probe]) ends.
  static ServerState state({String? savedRemoteId, required bool hasToken, required Answer info, Answer? probe}) {
    final infoStatus = info.status;
    if (infoStatus == null) return ServerState.unreachable;
    final read = infoStatus == 200 ? parseInfo(info.body) : null;
    if (read == null) return ServerState.notYorinServer;
    if (read.needsUpdate) return ServerState.updateYorin;
    if (savedRemoteId != null && read.remoteId != null && savedRemoteId != read.remoteId) {
      return ServerState.differentServer;
    }
    if (!hasToken) return ServerState.needsToken;
    if (probeEngine(read) == null) {
      return read.engines.any((e) => e.status == 'downloading' || e.status == 'starting')
          ? ServerState.starting
          : ServerState.engineOff;
    }
    final status = probe?.status;
    if (status == null) return ServerState.unreachable;
    if (status >= 200 && status <= 299) return ServerState.connected;
    if (status == 404) return ServerState.wrongToken;
    if (status == 503) return ServerState.engineOff;
    return ServerState.serverError;
  }

  // Repository links

  static const _mihonLinks = ['tachiyomi://add-repo', 'mihon://extension-store'];

  /// What a pasted link is for the server, from its text alone.
  static RepoLink classifyLink(String link) {
    final raw = link.trim();
    final lower = raw.toLowerCase();
    const csPrefix = 'cloudstreamrepo://';
    if (lower.startsWith(csPrefix)) {
      final rest = raw.substring(csPrefix.length);
      final lowerRest = rest.toLowerCase();
      final url = lowerRest.startsWith('http://') || lowerRest.startsWith('https://') ? rest : 'https://$rest';
      return RepoLink(RepoKind.cloudstream, url);
    }
    for (final prefix in _mihonLinks) {
      if (!lower.startsWith(prefix)) continue;
      final next = lower.length > prefix.length ? lower[prefix.length] : null;
      if (next == null || next == '/' || next == '?') {
        final url = (queryParams(_after(raw, '?'))['url'] ?? '').trim();
        return url.isEmpty ? const RepoLink(RepoKind.none, null) : RepoLink(RepoKind.mihon, url);
      }
    }
    if (_isHttpLink(raw)) return RepoLink(RepoKind.needsBody, raw);
    return const RepoLink(RepoKind.none, null);
  }

  static bool _isHttpLink(String raw) {
    final lower = raw.toLowerCase();
    final scheme = lower.startsWith('https://')
        ? 'https://'
        : lower.startsWith('http://')
            ? 'http://'
            : null;
    if (scheme == null) return false;
    final tail = raw.substring(scheme.length);
    return tail.isNotEmpty && !tail.contains(RegExp(r'\s'));
  }

  /// What [url] answered ([body]); for a `repo.json` with plugin lists, [pluginList] is its first list once read.
  static RepoLink classifyBody({required String url, required String body, String? pluginList}) {
    final root = _parseJson(body);
    if (root == null) return const RepoLink(RepoKind.none, null);
    if (root is List) {
      final objects = root.whereType<Map>();
      if (objects.any((o) => o['pkg'] != null && o['apk'] != null)) return const RepoLink(RepoKind.mihon, null);
      if (objects.any(_isCloudStreamEntry)) return const RepoLink(RepoKind.cloudstream, null);
      return const RepoLink(RepoKind.none, null);
    }
    if (root is! Map) return const RepoLink(RepoKind.none, null);
    final meta = root['meta'];
    final legacy = meta is Map && meta['signingKeyFingerprint'] is String;
    final store =
        root['signingKey'] is String && (root['extensionList'] != null || root['extensionListUrl'] != null);
    if (legacy || store) return const RepoLink(RepoKind.mihon, null);
    final lists = root['pluginLists'];
    if (lists is! List) return const RepoLink(RepoKind.none, null);
    final first = lists.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).firstOrNull;
    if (first == null) return const RepoLink(RepoKind.none, null);
    if (pluginList == null) {
      final base = Uri.tryParse(url);
      String resolved;
      try {
        resolved = base == null ? first : base.resolve(first).toString();
      } on FormatException {
        resolved = first;
      }
      return RepoLink(RepoKind.needsPluginList, resolved);
    }
    final list = _parseJson(pluginList);
    if (list is! List) return const RepoLink(RepoKind.none, null);
    final isCs = list.whereType<Map>().any(_isCloudStreamEntry);
    return RepoLink(isCs ? RepoKind.cloudstream : RepoKind.none, null);
  }

  static bool _isCloudStreamEntry(Map<Object?, Object?> o) {
    if (o['internalName'] != null) return true;
    final url = o['url'];
    if (url is! String) return false;
    return _before(url, '?#').toLowerCase().endsWith('.cs3');
  }
}

enum PairingError { empty, notServerLink, missingUrl, missingToken, badToken, badScheme, badUrl, badPort }

class _Failure implements Exception {
  const _Failure(this.error);
  final PairingError error;
}

sealed class Pairing {
  const Pairing();

  int? get serverId => switch (this) {
        PairingAddress(:final baseUrl) => YorinServerRules.serverId(baseUrl),
        PairingInvalid() => null,
      };
}

/// [token] null: the access key is typed next. [remoteId]: the server's own id from a QR link.
class PairingAddress extends Pairing {
  const PairingAddress({required this.baseUrl, this.token, this.remoteId});
  final String baseUrl;
  final String? token;
  final String? remoteId;
}

class PairingInvalid extends Pairing {
  const PairingInvalid(this.error);
  final PairingError error;
}

/// One engine of `yorin.json`.
class Engine {
  const Engine({required this.id, required this.status, this.extensions, this.version, this.downloadBytes, this.error});
  final String id;
  final String status;
  final int? extensions;
  final String? version;
  final int? downloadBytes;
  final String? error;

  bool get usable => status == 'running';

  String get label => id == YorinServerRules.cloudstream ? 'CloudStream' : 'Mihon';

  String get messageKey {
    if (!usable) return 'yorinServer.engine.$status';
    return switch (id) {
      YorinServerRules.cloudstream => 'yorinServer.engine.extensions',
      YorinServerRules.suwayomi => 'yorinServer.engine.suwayomiVersion',
      _ => 'yorinServer.engine.running',
    };
  }
}

class ServerInfo {
  const ServerInfo({this.remoteId, required this.name, this.version, required this.apiVersion, required this.engines});
  final String? remoteId;
  final String name;
  final String? version;
  final int apiVersion;

  /// Empty when [needsUpdate].
  final List<Engine> engines;

  bool get needsUpdate => apiVersion > YorinServerRules.supportedApiVersion;

  List<String> get engineLabels {
    final seen = <String>[];
    for (final label in engines.map((e) => e.label)) {
      if (!seen.contains(label)) seen.add(label);
    }
    return seen;
  }
}

/// The URLs and ids of a server at [baseUrl] reached with [token].
class ServerUrls {
  ServerUrls({required String baseUrl, required this.token}) : baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');

  final String baseUrl;
  final String token;

  String get _tokenBase => '$baseUrl/$token';
  int get serverId => YorinServerRules.serverId(baseUrl);
  String get serverIdKey => YorinServerRules.serverIdKey(baseUrl);
  String get info => '$baseUrl/yorin.json';
  String get bridgeStatus => '$_tokenBase/status';
  String get bridgeRepos => '$_tokenBase/repos';
  String get bridgeAddons => '$_tokenBase/addons';
  String get suwayomiBase => '$_tokenBase/suwayomi';
  String get suwayomiGraphql => '$suwayomiBase/api/graphql';
  String get mihonCall => '$_tokenBase/mihon/call';

  /// The Suwayomi record's server id key, from the token-free base so a token reset keeps its source ids.
  String get suwayomiServerIdKey => 'suwayomi/$baseUrl/suwayomi/';
  int get suwayomiServerId => md5SourceId(suwayomiServerIdKey);

  String manifestUrl(String internalName) => '$_tokenBase/x/${YorinServerRules.pathSegment(internalName)}/manifest.json';

  /// `DELETE` target of an installed CloudStream extension.
  String extensionUrl(String internalName) => '$_tokenBase/extensions/${YorinServerRules.pathSegment(internalName)}';

  String addonKey(String internalName) => YorinServerRules.addonKey(serverId, internalName);
}

enum ServerState {
  connected,
  unreachable,
  notYorinServer,
  updateYorin,
  differentServer,
  needsToken,
  wrongToken,
  engineOff,
  starting,
  serverError;

  String get messageKey => 'yorinServer.state.$name';

  /// The server's sources and add-ons stay and show as Paused.
  bool get paused => this != ServerState.connected;
}

/// An HTTP answer; null [status] when none came (refused, timeout, no route).
class Answer {
  const Answer(this.status, [this.body = '']);
  static const unreachable = Answer(null);
  final int? status;
  final String body;
}

enum RepoKind { mihon, cloudstream, needsBody, needsPluginList, none }

class RepoLink {
  const RepoLink(this.kind, this.repoUrl);
  final RepoKind kind;
  final String? repoUrl;
}

/// The CloudStream engine on this iPhone listens on a port per app (Yorin 46104, Yorin Friends 46105, Yorin Dev
/// 46106). Records saved before that change hold 46104, so they are moved to the running app's address (native
/// `YorinServerEnginePort`).
abstract final class YorinServerEnginePort {
  static const first = 46104;
  static const last = 46107;

  /// The engine's port for an app's bundle id.
  static int forBundle(String? bundleId) => switch (bundleId) {
        'app.yorin.ios.friends' => 46105,
        'app.yorin.ios.nightly' => 46107,
        final id? when id.startsWith('app.yorin.ios.dev') => 46106,
        _ => first,
      };

  /// `http://127.0.0.1:46104` or `http://localhost:46105`, with or without a path: an on-iPhone engine address,
  /// whichever app's it is. A LAN server on port 4610 is not.
  static bool isEngineLoopback(String url) => _split(url) != null;

  /// [url] moved to [current] (the running app's engine base), keeping any path, or null when [url] isn't an engine
  /// address or already is [current].
  static String? retarget(String url, String current) {
    final rest = _split(url);
    if (rest == null) return null;
    var base = current;
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final moved = base + rest;
    return moved == url ? null : moved;
  }

  /// A managed add-on map after the server's id changed: keys `yorin-server://<old>/<name>` become `<new>`.
  static Map<String, String> rekeyAddons(Map<String, String> map, {required int from, required int to}) {
    final oldPrefix = '${YorinServerRules.addonKeyScheme}$from/';
    final newPrefix = '${YorinServerRules.addonKeyScheme}$to/';
    return {
      for (final MapEntry(:key, :value) in map.entries)
        key.startsWith(oldPrefix) ? newPrefix + key.substring(oldPrefix.length) : key: value,
    };
  }

  /// The path after the authority when [url] is an engine address, else null.
  static String? _split(String url) {
    final scheme = url.indexOf('://');
    if (scheme < 0 || url.substring(0, scheme).toLowerCase() != 'http') return null;
    final after = url.substring(scheme + 3);
    final end = after.indexOf(RegExp('[/?#]'));
    final authority = (end < 0 ? after : after.substring(0, end)).toLowerCase();
    final parts = authority.split(':');
    if (parts.length != 2 || (parts[0] != '127.0.0.1' && parts[0] != 'localhost')) return null;
    final port = int.tryParse(parts[1]);
    if (port == null || port < first || port > last) return null;
    return end < 0 ? '' : after.substring(end);
  }
}

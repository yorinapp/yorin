import 'dart:convert';

import '../cookie_store.dart';
import '../http_client.dart';
import 'yorin_server_other_titles.dart';
import 'yorin_server_rules.dart';
import '../../../l10n/l10n.dart';

export 'yorin_server_rules.dart';

/// The one HTTP call Yorin Server's client makes; tests answer it with a fake.
abstract interface class YorinServerHttp {
  /// The answer, or [Answer.unreachable] when none came (refused, timeout, no route).
  Future<Answer> send(SourceHttpRequest request);
}

/// Plain HTTP with a short timeout, no cookies: the server is the user's own (no network guard).
class DioYorinServerHttp implements YorinServerHttp {
  DioYorinServerHttp({Duration timeout = const Duration(seconds: 8)})
      : _client = SourceHttpClient(cookies: CookieStore.memory(), timeout: timeout * 2);

  final SourceHttpClient _client;

  @override
  Future<Answer> send(SourceHttpRequest request) async {
    try {
      final response = await _client.perform(request);
      return Answer(response.status, utf8.decode(response.bytes, allowMalformed: true));
    } catch (_) {
      return Answer.unreachable;
    }
  }
}

/// A CloudStream extension the server runs, as `GET addons` lists it.
class YorinServerAddon {
  const YorinServerAddon({required this.internalName, required this.name, this.manifestUrl, this.useForOtherTitles});
  final String internalName;
  final String name;

  /// Whether it also answers streams for titles from search and other sources; null when the engine is too old to say.
  final bool? useForOtherTitles;

  /// The server's own manifest link: CloudStream extensions are under `x/<name>/`, Aniyomi ones (`aniyomi:<pkg>`)
  /// under `aniyomi/<pkg>/`, so the client takes the server's link instead of building one.
  final String? manifestUrl;
}

/// A CloudStream repository on the server, as `GET repos` lists it.
class YorinServerRepo {
  const YorinServerRepo({required this.url, required this.name, required this.extensions});
  final String url;
  final String name;
  final List<YorinServerExtension> extensions;
  int get extensionCount => extensions.length;

  /// The saved form (iOS `Codable`), for the repositories remembered between launches.
  Map<String, Object?> toJson() => {'url': url, 'name': name, 'extensions': [for (final e in extensions) e.toJson()]};

  static YorinServerRepo? fromJson(Object? json) {
    if (json is! Map || json['url'] is! String || json['name'] is! String) return null;
    return YorinServerRepo(
      url: json['url'] as String,
      name: json['name'] as String,
      extensions: [for (final e in (json['extensions'] as List?) ?? const []) ?YorinServerExtension.fromJson(e)],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is YorinServerRepo && other.url == url && other.name == name && _listEquals(other.extensions, extensions);

  @override
  int get hashCode => Object.hash(url, name, Object.hashAll(extensions));
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A CloudStream extension a repository offers; [installedVersion] is null until it is installed on the server.
class YorinServerExtension {
  const YorinServerExtension({
    required this.internalName,
    required this.name,
    this.version,
    this.installedVersion,
    this.error,
    this.tvTypes = const [],
    this.iconUrl,
    this.language,
    this.hasSettings = false,
    this.useForOtherTitles,
  });

  final String internalName;
  final String name;
  final String? version;
  final String? installedVersion;
  final String? error;

  /// CloudStream's `TvType` names (`Anime`, `Movie`, `TvSeries`, ...).
  final List<String> tvTypes;

  /// What the repository's index says about the extension, when it does.
  final String? iconUrl;
  final String? language;

  /// The extension has a screen of its own (the CloudStream add-on opens it).
  final bool hasSettings;

  /// Installed only: whether it also looks for streams of titles from search and other sources. Null when the engine
  /// doesn't report it (an older engine, or not installed): the setting is then not offered.
  final bool? useForOtherTitles;

  YorinServerExtension withUseForOtherTitles(bool? value) => YorinServerExtension(
        internalName: internalName,
        name: name,
        version: version,
        installedVersion: installedVersion,
        error: error,
        tvTypes: tvTypes,
        iconUrl: iconUrl,
        language: language,
        hasSettings: hasSettings,
        useForOtherTitles: value,
      );

  String get id => internalName;
  bool get isInstalled => installedVersion != null;

  Map<String, Object?> toJson() => {
        'internalName': internalName,
        'name': name,
        'version': ?version,
        'installedVersion': ?installedVersion,
        'error': ?error,
        'iconURL': ?iconUrl,
        'language': ?language,
        'types': tvTypes,
        if (hasSettings) 'hasSettings': true,
        'useForOtherTitles': ?useForOtherTitles,
      };

  static YorinServerExtension? fromJson(Object? json) {
    if (json is! Map || json['internalName'] is! String || json['name'] is! String) return null;
    return YorinServerExtension(
      internalName: json['internalName'] as String,
      name: json['name'] as String,
      version: json['version'] as String?,
      installedVersion: json['installedVersion'] as String?,
      error: json['error'] as String?,
      iconUrl: json['iconURL'] as String?,
      language: json['language'] as String?,
      tvTypes: [...((json['types'] as List?) ?? const []).whereType<String>()],
      hasSettings: json['hasSettings'] == true,
      useForOtherTitles: json['useForOtherTitles'] as bool?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is YorinServerExtension &&
      other.internalName == internalName &&
      other.name == name &&
      other.version == version &&
      other.installedVersion == installedVersion &&
      other.error == error &&
      other.iconUrl == iconUrl &&
      other.language == language &&
      other.hasSettings == hasSettings &&
      other.useForOtherTitles == useForOtherTitles &&
      _listEquals(other.tvTypes, tvTypes);

  @override
  int get hashCode => Object.hash(internalName, name, version, installedVersion, error, iconUrl, language, hasSettings, useForOtherTitles, Object.hashAll(tvTypes));
}

class YorinServerException implements Exception {
  const YorinServerException({this.status, this.message});
  final int? status;
  final String? message;

  @override
  String toString() =>
      message ?? (status == null ? currentL10n().coreServerDidNotAnswer : currentL10n().coreServerAnsweredStatus(status!));
}

/// What one check of a server found.
class YorinServerCheck {
  const YorinServerCheck({required this.state, this.info, this.probeEngine, this.readyEngines = const []});
  final ServerState state;

  /// Read from `yorin.json`; null when the server isn't reachable or isn't a Yorin server.
  final ServerInfo? info;
  final String? probeEngine;
  final List<String> readyEngines;
}

/// Checks a Yorin server and reads what it runs. No state: the app keeps the record and the token.
class YorinServerClient {
  YorinServerClient({YorinServerHttp? http}) : _http = http ?? DioYorinServerHttp();

  final YorinServerHttp _http;

  /// `GET yorin.json`, then, with a token and a usable engine, the one request that checks the token.
  Future<YorinServerCheck> check({required String baseUrl, String? token, String? savedRemoteId}) async {
    final urls = ServerUrls(baseUrl: baseUrl, token: token ?? '');
    final infoRequest = _request(urls.info);
    if (infoRequest == null) return const YorinServerCheck(state: ServerState.notYorinServer);
    final answer = await _http.send(infoRequest);
    final info = answer.status == 200 ? YorinServerRules.parseInfo(answer.body) : null;
    String? engine;
    Answer? probe;
    final otherServer = savedRemoteId != null && info?.remoteId != null && savedRemoteId != info?.remoteId;
    final chosen = info == null ? null : YorinServerRules.probeEngine(info);
    if (info != null && !info.needsUpdate && !otherServer && token != null && chosen != null) {
      engine = chosen;
      final request = _probeRequest(chosen, urls);
      probe = request == null ? Answer.unreachable : await _http.send(request);
    }
    final state = YorinServerRules.state(savedRemoteId: savedRemoteId, hasToken: token != null, info: answer, probe: probe);
    return YorinServerCheck(
      state: state,
      info: info,
      probeEngine: engine,
      readyEngines: state == ServerState.connected && info != null ? YorinServerRules.readyEngines(info) : const [],
    );
  }

  SourceHttpRequest? _probeRequest(String engine, ServerUrls urls) => switch (engine) {
        YorinServerRules.cloudstream => _request(urls.bridgeStatus),
        YorinServerRules.suwayomi => _request(urls.suwayomiGraphql, post: '{"query":"{ aboutServer { version } }"}'),
        _ => _request(urls.mihonCall, post: '{"method":"installed","args":{}}'),
      };

  SourceHttpRequest? _request(String url, {String? post, bool delete = false}) {
    final target = Uri.tryParse(url);
    if (target == null || target.host.isEmpty) return null;
    return SourceHttpRequest(
      url: target,
      method: delete ? 'DELETE' : (post == null ? 'GET' : 'POST'),
      headers: {'Accept': 'application/json', if (post != null) 'Content-Type': 'application/json'},
      body: post == null ? null : utf8.encode(post),
    );
  }

  Future<Object?> _json(String url, {String? post, bool delete = false}) async {
    final request = _request(url, post: post, delete: delete);
    if (request == null) throw const YorinServerException();
    final answer = await _http.send(request);
    final status = answer.status;
    if (status == null) throw const YorinServerException();
    Object? parsed;
    try {
      parsed = jsonDecode(answer.body);
    } on FormatException {
      parsed = null;
    }
    if (status < 200 || status > 299) {
      if (parsed is Map && parsed['error'] is String) throw YorinServerException(message: parsed['error'] as String);
      throw YorinServerException(status: status);
    }
    if (parsed == null) throw YorinServerException(status: status);
    return parsed;
  }

  /// The CloudStream extensions that loaded (`GET addons`).
  Future<List<YorinServerAddon>> addons(ServerUrls urls) async {
    final list = await _json(urls.bridgeAddons);
    if (list is! List) throw const YorinServerException(status: 200);
    return [
      for (final o in list.whereType<Map>())
        if (o['internalName'] is String && (o['internalName'] as String).isNotEmpty)
          YorinServerAddon(
            internalName: o['internalName'] as String,
            name: (o['name'] as String?) ?? o['internalName'] as String,
            manifestUrl: o['manifestUrl'] is String && (o['manifestUrl'] as String).startsWith('http')
                ? o['manifestUrl'] as String
                : null,
            useForOtherTitles: o['useForOtherTitles'] as bool?,
          ),
    ];
  }

  /// The CloudStream repositories (`GET repos`).
  Future<List<YorinServerRepo>> repos(ServerUrls urls) async {
    final list = await _json(urls.bridgeRepos);
    if (list is! List) throw const YorinServerException(status: 200);
    return [for (final item in list) ?_repo(item)];
  }

  /// Adds a CloudStream repository (`POST repos`); the server refuses anything else with a message.
  Future<YorinServerRepo> addRepo(ServerUrls urls, String url) async {
    final repo = _repo(await _json(urls.bridgeRepos, post: jsonEncode({'url': url})));
    if (repo == null) throw const YorinServerException(status: 200);
    return repo;
  }

  /// Installs or updates one extension (`POST extensions/install`, `extensions/update`).
  Future<void> install(ServerUrls urls, {required String repoUrl, required String internalName, bool update = false}) =>
      _json(
        '${urls.baseUrl}/${urls.token}/${update ? 'extensions/update' : 'extensions/install'}',
        post: jsonEncode({'repoUrl': repoUrl, 'internalName': internalName}),
      );

  /// Removes a CloudStream repository and the extensions installed from it (`DELETE repos?url=`).
  Future<void> removeRepo(ServerUrls urls, String url) =>
      _json('${urls.bridgeRepos}?url=${Uri.encodeComponent(url)}', delete: true);

  /// Sets "Use for other titles" for an installed extension (`POST extensions/<internalName>/settings`; null goes back
  /// to the engine's default). Answers what the engine now has; an engine without the setting answers an error.
  Future<OtherTitlesSettings> setUseForOtherTitles(ServerUrls urls, String internalName, bool? value) async {
    final answer = await _json('${urls.extensionUrl(internalName)}/settings', post: jsonEncode({'useForOtherTitles': value}));
    final settings = YorinServerOtherTitles.settings(answer);
    if (settings == null) throw const YorinServerException(status: 200);
    return settings;
  }

  /// Removes an installed extension (`DELETE extensions/<internalName>`).
  Future<void> uninstall(ServerUrls urls, String internalName) =>
      _json(urls.extensionUrl(internalName), delete: true);

  static YorinServerRepo? _repo(Object? item) {
    if (item is! Map || item['url'] is! String) return null;
    final url = item['url'] as String;
    return YorinServerRepo(
      url: url,
      name: (item['name'] as String?) ?? url,
      extensions: [
        for (final e in ((item['extensions'] as List?) ?? const []).whereType<Map>())
          if (e['internalName'] is String)
            YorinServerExtension(
              internalName: e['internalName'] as String,
              name: (e['name'] as String?) ?? e['internalName'] as String,
              version: _version(e['version']),
              installedVersion: _version(e['installedVersion']),
              error: e['error'] as String?,
              tvTypes: [...((e['tvTypes'] as List?) ?? (e['types'] as List?) ?? const []).whereType<String>()],
              iconUrl: (e['iconUrl'] as String?) ?? (e['icon'] as String?),
              language: e['language'] as String?,
              hasSettings: e['hasSettings'] == true,
              useForOtherTitles: e['useForOtherTitles'] as bool?,
            ),
      ],
    );
  }

  /// The server sends CloudStream's versions as numbers (`"version": 4`); older fixtures as text.
  static String? _version(Object? value) => switch (value) {
        final String text => text,
        final num number => '$number',
        _ => null,
      };
}

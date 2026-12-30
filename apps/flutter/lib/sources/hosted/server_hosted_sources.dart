/// Kotatsu, Shosetsu and IReader extensions installed on a connected Yorin server (`hosted.install` through
/// `mihon/call`), as sources of this app: Kotatsu ones in Manga, the others in Novels, like the ones installed on the
/// device. The list is the server's `installed` answer, remembered per server so the sources are there at launch before
/// the server answers. Port of `HostedServerHub.swift`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../features/servers/server_store.dart';
import '../../features/servers/yorin_server_hub.dart';
import '../mihon/mihon_models.dart';
import '../runtime/cookie_store.dart';
import '../runtime/runtime_providers.dart';
import '../runtime/yorin_server/yorin_server_rules.dart';
import 'hosted_sources.dart';

/// The server's `mihon/call` as an [ExtensionHost]: `POST <server>/<token>/mihon/call {"method","args"}` answering
/// `{"result"}` or `{"error":{code,message,http}}`, even with an HTTP error status. The host does its own HTTP, so a
/// passed Cloudflare check's cookies are sent to it (`cookies` with `set`) before the next call.
class ServerMihonHost implements ExtensionHost {
  ServerMihonHost(this.url, {Dio? dio, this.cookies, this.sites = const []})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 120),
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ));

  final Uri url;
  final Dio _dio;

  /// The app's shared cookies (a check passed in the WebView puts its clearance here).
  final CookieStore? cookies;

  /// The sites of the sources this host serves, whose cookies are passed on.
  final List<Uri> sites;
  final _pushed = <String, String>{};

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    if (method != 'cookies') await _passCookies();
    final Response<Object?> response;
    try {
      // A large library (Kotatsu parsers) takes over a minute to convert and load the first time.
      final slow = method == 'install' || method == 'hosted.install';
      response = await _dio.postUri(
        url,
        data: jsonEncode({'method': method, 'args': args}),
        options: Options(headers: {'Content-Type': 'application/json'}, receiveTimeout: slow ? const Duration(seconds: 300) : null),
      );
    } on DioException catch (e) {
      throw ExtensionHostException('network', e.message ?? 'The server did not answer');
    }
    final decoded = jsonDecode('${response.data}');
    if (decoded is! Map) throw const ExtensionHostException('failed', 'The extension host gave no answer');
    final object = decoded.cast<String, Object?>();
    final error = object['error'];
    if (error is Map) {
      final http = error['http'] ?? error['details'];
      throw ExtensionHostException(
        (error['code'] as String?) ?? 'failed',
        (error['message'] as String?) ?? 'The extension failed',
        details: http is Map ? http.cast<String, Object?>() : null,
      );
    }
    return {'result': object['result']};
  }

  Future<void> _passCookies() async {
    final store = cookies;
    if (store == null) return;
    for (final site in sites) {
      final header = store.header(site);
      if (header.isEmpty || _pushed[site.host] == header) continue;
      _pushed[site.host] = header;
      try {
        // The server's `cookies` call takes a Cookie header string (`name=value; …`) or cookie objects.
        await call('cookies', {'url': site.toString(), 'set': header});
      } on ExtensionHostException {
        // The next call tries again.
        _pushed.remove(site.host);
      }
    }
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

/// A hosted extension installed on a server.
class ServerHostedExtension {
  const ServerHostedExtension({required this.serverId, required this.extension});

  factory ServerHostedExtension.fromJson(Map<String, Object?> json) => ServerHostedExtension(
        serverId: (json['serverId'] as num).toInt(),
        extension: MihonInstalledExtension.fromJson((json['extension'] as Map).cast<String, Object?>()),
      );

  final int serverId;
  final MihonInstalledExtension extension;

  Map<String, Object?> toJson() => {'serverId': serverId, 'extension': extension.toJson()};
}

/// The hosted extensions of an `installed` answer; Mihon ones are listed through Suwayomi, Aniyomi ones are anime.
List<MihonInstalledExtension> hostedOnly(List<MihonInstalledExtension> list) => [
      for (final e in list)
        if (e.family != MihonFamily.anime && (HostedFormats.all.contains(e.format) || e.sources.any((s) => HostedFormats.all.contains(s.format)))) e,
    ];

/// Package names that have a newer version in `entries`: installed here and a different version in the repository.
Set<String> hostedUpdates(List<MihonInstalledExtension> installed, List<HostedRepoEntry> entries) {
  final names = {for (final e in installed) e.pkgName};
  return {
    for (final e in entries)
      if (names.contains(e.pkg) && e.installed && e.version.isNotEmpty && e.installedVersion != null && e.installedVersion != e.version) e.pkg,
  };
}

/// What each connected server has installed of the hosted formats, remembered between launches.
class ServerHosted {
  const ServerHosted({this.extensions = const [], this.updates = const {}});

  final List<ServerHostedExtension> extensions;

  /// Package names whose repository lists a newer version.
  final Set<String> updates;
}

const _storeKey = 'yorin.hostedServer.installed';

final serverHostedProvider = NotifierProvider<ServerHostedNotifier, ServerHosted>(ServerHostedNotifier.new);

class ServerHostedNotifier extends Notifier<ServerHosted> {
  @override
  ServerHosted build() {
    final raw = _prefs()?.read(_storeKey);
    var list = <ServerHostedExtension>[];
    if (raw != null) {
      try {
        list = [
          for (final e in jsonDecode(raw) as List) ServerHostedExtension.fromJson((e as Map).cast<String, Object?>()),
        ];
      } on Object {
        list = [];
      }
    }
    return ServerHosted(extensions: list);
  }

  /// The server lists' storage, or null where it isn't set up (tests and screens without servers): then there is
  /// nothing listed and nothing saved.
  ServerPrefs? _prefs() {
    try {
      return ref.read(serverPrefsProvider);
    } on Object {
      return null;
    }
  }

  /// A server's `mihon/call` as a host, or null when it is not connected or has no key.
  ServerMihonHost? host(int serverId, {List<MihonSourceInfo> sources = const []}) {
    final hub = ref.read(yorinServerHubProvider.notifier);
    final record = hub.server(serverId);
    if (record == null || record.isOnThisIPhone) return null;
    final urls = hub.urls(record);
    if (urls == null) return null;
    return ServerMihonHost(
      Uri.parse(urls.mihonCall),
      cookies: ref.read(cookieStoreProvider).value,
      sites: [for (final s in sources) ?Uri.tryParse(s.baseUrl ?? '')],
    );
  }

  int? serverOf(String pkg) {
    for (final e in state.extensions) {
      if (e.extension.pkgName == pkg) return e.serverId;
    }
    return null;
  }

  /// Reads `installed` from every connected server that runs the engine, then the updates its repositories show.
  Future<void> refresh() async {
    final hub = ref.read(yorinServerHubProvider.notifier);
    var next = [...state.extensions];
    for (final record in hub.state.records) {
      if (record.isOnThisIPhone || record.parsedState != ServerState.connected || !record.engines.contains(YorinServerRules.mihon)) continue;
      final host = this.host(record.serverId);
      if (host == null) continue;
      try {
        final list = hostedOnly([for (final e in mihonObjects(await host.result('installed'))) MihonInstalledExtension.fromJson(e)]);
        next = [
          for (final e in next)
            if (e.serverId != record.serverId) e,
          for (final e in list) ServerHostedExtension(serverId: record.serverId, extension: e),
        ];
      } on ExtensionHostException {
        // The server keeps its last list.
      }
    }
    _apply(next);
    await checkUpdates();
  }

  /// A server was removed: its sources go with it.
  void forget(int serverId) => _apply([
        for (final e in state.extensions)
          if (e.serverId != serverId) e,
      ]);

  void _apply(List<ServerHostedExtension> next) {
    if (!ref.mounted) return;
    state = ServerHosted(extensions: next, updates: state.updates);
    final prefs = _prefs();
    if (prefs == null) return;
    unawaited(prefs.write(_storeKey, jsonEncode([for (final e in next) e.toJson()])));
  }

  /// Asks each server to read the repositories the person added (`hosted.repo`) for versions newer than installed.
  Future<void> checkUpdates() async {
    final found = <String>{};
    final repos = ref.read(hostedRepoRefsProvider);
    final serverIds = {for (final e in state.extensions) e.serverId};
    for (final serverId in serverIds) {
      final host = this.host(serverId);
      if (host == null) continue;
      final installed = [for (final e in state.extensions) if (e.serverId == serverId) e.extension];
      for (final repo in repos) {
        if (repo.format == HostedFormats.kotatsu) continue;
        try {
          final listing = HostedRepoListing.fromJson(mihonObject(await host.result('hosted.repo', {'format': repo.format, 'url': repo.url})));
          found.addAll(hostedUpdates(installed, listing.entries));
        } on ExtensionHostException {
          continue;
        }
      }
    }
    if (ref.mounted) state = ServerHosted(extensions: state.extensions, updates: found);
  }

  Future<void> uninstall(String pkg) async {
    final serverId = serverOf(pkg);
    final host = serverId == null ? null : this.host(serverId);
    if (host == null) return;
    try {
      await host.result('uninstall', {'pkgName': pkg});
    } on ExtensionHostException catch (e) {
      if (e.code != 'notInstalled') rethrow;
    }
    _apply([
      for (final e in state.extensions)
        if (e.extension.pkgName != pkg) e,
    ]);
  }
}

/// The sources of the hosted extensions on servers, each with the host that runs it.
final serverHostedSourcesProvider = Provider<List<({MihonSourceInfo info, ExtensionHost host})>>((ref) {
  final hosted = ref.watch(serverHostedProvider);
  // Nothing installed on a server: no need for the server list (which tests and server-less setups don't provide).
  if (hosted.extensions.isEmpty) return const [];
  final notifier = ref.read(serverHostedProvider.notifier);
  // A server whose record is gone has no host: its sources are not listed.
  ref.watch(yorinServerHubProvider);
  return [
    for (final e in hosted.extensions)
      if (notifier.host(e.serverId, sources: e.extension.sources) case final host?)
        for (final info in e.extension.sources) (info: info, host: host),
  ];
});

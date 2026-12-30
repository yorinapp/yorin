/// Yorin Server connections (`docs/yorin-server.md`): one record per server, the Suwayomi source list it runs (the
/// Suwayomi client, base `<url>/<token>/suwayomi`) and each CloudStream extension as a managed add-on. A server that
/// stops answering keeps its sources and add-ons, shown as Paused. Port of `YorinServerHub.swift`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, FileMode;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show TargetPlatform, debugPrint, defaultTargetPlatform, kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart' show ExtensionHostResult;

import '../../l10n/l10n.dart';
import '../sources/mihon_store_index.dart';
import '../../sources/mihon/local_runtime.dart';
import '../../sources/mihon/mihon_sources.dart';
import '../../sources/runtime/runtime_providers.dart';
import '../../sources/runtime/yorin_server/cloudstream_repo_logic.dart';
import '../../sources/runtime/yorin_server/yorin_server_client.dart';
import '../../sources/hosted/server_hosted_sources.dart' show serverHostedProvider;
import 'server_records.dart';
import 'server_store.dart';
import 'suwayomi_hub.dart';
import 'yorin_server_text.dart';

/// Yorin Server's CloudStream engine in this iPhone's own extension runtime (iOS `LocalExtensionsHub.startCloudStream`,
/// `restartCloudStream`): bound to 127.0.0.1, so the app connects to it like to any Yorin Server ("This iPhone").
abstract interface class ThisIPhoneEngine {
  /// Starts the engine (a no-op when it runs); null when the runtime is off, can't start or has no CloudStream engine.
  Future<({String url, String token})?> start();

  /// Stops it and starts it again.
  Future<({String url, String token})?> restart();

  /// Why the last start failed.
  String? get error;
}

class RuntimeThisIPhoneEngine implements ThisIPhoneEngine {
  RuntimeThisIPhoneEngine(this.ref);

  final Ref ref;

  @override
  String? error;

  @override
  Future<({String url, String token})?> start() async {
    final actions = ref.read(localRuntimeActionsProvider);
    // The runtime's files first (a download on a first use); waits for it like the native engine start does.
    await actions.start();
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    while (ref.read(localRuntimeInfoProvider).download.isBusy && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    try {
      final answer = await ref.read(extensionHostProvider).result('server.start', const {});
      if (answer is Map && answer['url'] is String && answer['token'] is String) {
        error = null;
        return (url: answer['url'] as String, token: answer['token'] as String);
      }
      throw StateError('CloudStream gave no address');
    } on Object catch (e) {
      error = '$e';
      return null;
    }
  }

  @override
  Future<({String url, String token})?> restart() async {
    try {
      await ref.read(extensionHostProvider).result('server.stop', const {});
    } on Object {
      // Best effort: an older runtime may not know it.
    }
    return start();
  }
}

/// The engine on this iPhone, or null where there is none (not iOS, extensions off, or no runtime in the build).
/// Tests override it.
final thisIPhoneEngineProvider = Provider<ThisIPhoneEngine?>((ref) {
  if (defaultTargetPlatform != TargetPlatform.iOS) return null;
  if (!ref.watch(mihonEnabledProvider)) return null;
  return RuntimeThisIPhoneEngine(ref);
});

/// An address with its access key, ready to connect.
class YorinServerPairing {
  const YorinServerPairing({required this.baseUrl, required this.token, this.remoteId});
  final String baseUrl;
  final String token;
  final String? remoteId;
}

/// Why a connection didn't start: a state the server answered with, or an address that didn't parse.
class YorinServerConnectError implements Exception {
  const YorinServerConnectError.state(ServerState this.state) : pairing = null;
  const YorinServerConnectError.pairing(PairingError this.pairing) : state = null;

  final ServerState? state;
  final PairingError? pairing;

  String get message => state != null ? YorinServerText.state(state!) : YorinServerText.pairing(pairing!);

  @override
  bool operator ==(Object other) => other is YorinServerConnectError && other.state == state && other.pairing == pairing;

  @override
  int get hashCode => Object.hash(state, pairing);

  @override
  String toString() => message;
}

/// A CloudStream extension the app took in as an add-on.
class ManagedAddon {
  const ManagedAddon({required this.rowKey, required this.name});
  final String rowKey;
  final String name;
}

/// Where a Yorin server's CloudStream extensions go as add-ons (iOS: managed Stremio add-ons through `StremioHub`).
/// The app's add-on store overrides [managedAddonSinkProvider]; without it the extensions are listed but not installed.
abstract interface class ManagedAddonSink {
  /// Installs the add-on whose manifest is at [manifestUrl]; null when it can't be installed.
  Future<ManagedAddon?> install(String manifestUrl);

  /// Removes the add-on stored under [rowKey].
  Future<void> remove(String rowKey);
}

class NoManagedAddons implements ManagedAddonSink {
  const NoManagedAddons();

  @override
  Future<ManagedAddon?> install(String manifestUrl) async => null;

  @override
  Future<void> remove(String rowKey) async {}
}

final managedAddonSinkProvider = Provider<ManagedAddonSink>((ref) => const NoManagedAddons());

/// The CloudStream add-on on this phone (Android, docs/cloudstream-companion.md), as the repository page and the Add
/// sheet see it: a connection like a server's, kept apart from the user's servers ([YorinServerHub.companionRecord]).
/// Its calls go to the add-on's local server, whose port and token change on every start, so each one renews the
/// handshake when it fails; the app's [CloudStreamCompanionHub] implements this.
abstract interface class CompanionBackend {
  /// Checks the add-on again (handshake, repositories, add-ons).
  Future<void> check();
  Future<List<YorinServerRepo>> repos();
  Future<void> install(String repoUrl, YorinServerExtension extension);
  Future<void> uninstall(YorinServerExtension extension);
  Future<void> removeRepo(String url);
  Future<void> syncAddons();
}

/// A Yorin server found on the local network (`_yorin._tcp`).
class FoundYorinServer {
  const FoundYorinServer({required this.name, required this.id});
  final String name;
  final String id;
}

/// "Found on your network". The app overrides [yorinDiscoveryProvider] with an mDNS implementation (`multicast_dns`
/// or `nsd`); without one the section stays empty.
abstract interface class YorinServerDiscovery {
  /// The servers advertising `_yorin._tcp`, updated as they appear and go.
  Stream<List<FoundYorinServer>> search();

  /// The service's `http://ip:port` (IPv4, so the address can be typed again), or null when it can't be resolved.
  Future<String?> address(FoundYorinServer server);
}

class NoYorinDiscovery implements YorinServerDiscovery {
  const NoYorinDiscovery();

  @override
  Stream<List<FoundYorinServer>> search() => const Stream.empty();

  @override
  Future<String?> address(FoundYorinServer server) async => null;
}

final yorinDiscoveryProvider = Provider<YorinServerDiscovery>((ref) => const NoYorinDiscovery());

/// Scans a Yorin server's QR code (`yorin://server?url=…&token=…`). The app overrides [qrScannerProvider] with a camera
/// implementation (`mobile_scanner`); without one the Connect screen asks for the link to be pasted.
abstract interface class QrScanner {
  /// The scanned text, or null when the user cancelled.
  Future<String?> scan();
}

final qrScannerProvider = Provider<QrScanner?>((ref) => null);

/// A Mihon or CloudStream repository link and where it can be added.
class RepoOffer {
  const RepoOffer({required this.serverId, required this.serverName, required this.kind, required this.url});
  final int serverId;
  final String serverName;
  final RepoKind kind;
  final String url;
}

/// A pasted CloudStream repository's name, description and extension names, for the Add sheet's card.
class CloudStreamRepoPreview {
  const CloudStreamRepoPreview({required this.name, this.description, this.extensions = const []});
  final String name;
  final String? description;
  final List<String> extensions;

  /// iOS `cloudStreamPreview`: `repo.json` and up to eight of its plugin lists.
  static CloudStreamRepoPreview? parse(String url, String body, List<String?> pluginLists) {
    Object? repo;
    try {
      repo = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (repo is! Map) return null;
    final names = <String>[
      for (final text in pluginLists)
        if (text != null)
          ...() {
            try {
              final plugins = jsonDecode(text);
              if (plugins is! List) return const <String>[];
              return [
                for (final p in plugins.whereType<Map>())
                  if ((p['name'] ?? p['internalName']) case final String n) n,
              ];
            } on FormatException {
              return const <String>[];
            }
          }(),
    ];
    final declared = repo['name'];
    final host = Uri.tryParse(url)?.host;
    final name = declared is String && declared.isNotEmpty
        ? declared
        : (host != null && host.isNotEmpty ? host : currentL10n().serversCloudStreamRepo);
    final description = repo['description'];
    return CloudStreamRepoPreview(
      name: name,
      description: description is String && description.isNotEmpty ? description : null,
      extensions: names,
    );
  }

  /// "A, B, C, D and 3 more".
  String get namesLine {
    final shown = extensions.take(4).join(', ');
    return extensions.length > 4 ? currentL10n().serversNamesAndMore(shown, extensions.length - 4) : shown;
  }
}

/// A Mihon repository on the server: its link, a name and how many extensions it lists, as far as the link says.
class MihonRepoInfo {
  const MihonRepoInfo({required this.url, required this.name, this.count});
  final String url;
  final String name;
  final int? count;
}

final yorinServerHubProvider = NotifierProvider<YorinServerHub, ServerList<YorinServerRecord>>(YorinServerHub.new);

class YorinServerHub extends Notifier<ServerList<YorinServerRecord>> {
  /// Debug seeds and tests show a state without asking a server.
  bool frozen = false;

  /// The CloudStream repositories each server listed last, by server: Browse lists them, the repository page reads
  /// them before it asks again. Remembered between launches.
  final repoCache = <int, List<YorinServerRepo>>{};

  /// What each extension row is doing ([progressKey]), kept here so leaving the page doesn't lose an install.
  final _progress = <String, CloudStreamProgress>{};

  /// Servers being checked now, for "Starting extensions on this iPhone…".
  final checking = <int>{};

  /// The CloudStream add-on on this phone, and what talks to it. Not one of [servers]: it is never saved, listed under
  /// Yorin servers or disconnected, but the repository page, Browse and the add-on owner lookups treat it as one.
  YorinServerRecord? companionRecord;
  ServerUrls? companionUrls;
  CompanionBackend? companionBackend;

  /// The add-on's connection changed: its record (null when there is nothing to show), the address its calls use and
  /// the repositories it lists.
  void setCompanion({YorinServerRecord? record, ServerUrls? urls, List<YorinServerRepo>? repos, CompanionBackend? backend}) {
    companionRecord = record;
    companionUrls = urls;
    if (backend != null) companionBackend = backend;
    if (repos != null) repoCache[YorinServerRecord.companionId] = repos;
    if (record == null) repoCache.remove(YorinServerRecord.companionId);
    _touch();
  }

  /// The user's servers and the CloudStream add-on.
  List<YorinServerRecord> get allRecords => [...state.records, ?companionRecord];

  /// The short confirmation shown after an install, update or removal finishes.
  CloudStreamNotice? notice;
  var _noticeId = 0;

  void _touch() {
    if (ref.mounted) state = state.touched();
  }

  YorinServerClient get _client => ref.read(yorinServerClientProvider);

  @override
  ServerList<YorinServerRecord> build() {
    final records = loadRecords(ref.read(serverPrefsProvider), ServerKeys.yorin, YorinServerRecord.fromJson);
    repoCache
      ..clear()
      ..addAll(CloudStreamRepoLogic.decodeCache(ref.read(serverPrefsProvider).read(ServerKeys.yorinRepoCache)));
    final secrets = ref.read(serverSecretsProvider);
    Future(() async {
      await secrets.preload([for (final r in records) ServerKeys.yorinToken(r.serverId)]);
      if (!ref.mounted) return;
      state = state.touched();
      if (records.isNotEmpty) {
        // The on-iPhone engine answers only once the runtime runs it.
        if (records.any((r) => r.isOnThisIPhone)) await connectOnThisIPhone();
        await refreshAll();
      }
    });
    if (kDebugMode && _demo.isNotEmpty) unawaited(Future<void>.delayed(const Duration(seconds: 4), _runDemo));
    return ServerList(records);
  }

  /// Simulator check (native `-cloudstream-check <repository link>`): `--dart-define=YORIN_CS_DEMO=<link or 'engine'>`
  /// switches the extensions on, starts the engine on this iPhone, pairs with it and, with a link, adds that
  /// repository and lists its extensions, printing `[cs-demo]` lines.
  static const _demo = String.fromEnvironment('YORIN_CS_DEMO');

  Future<void> _runDemo() async {
    void log(String line) {
      debugPrint('[cs-demo] $line');
      File('${Directory.systemTemp.path}/cs-demo.txt').writeAsStringSync('$line\n', mode: FileMode.append);
    }

    try {
      final watch = Stopwatch()..start();
      await ref.read(localRuntimeActionsProvider).setEnabled(true);
      final record = await connectOnThisIPhone();
      if (record == null) {
        log('FAILED: engine did not start: ${ref.read(thisIPhoneEngineProvider)?.error}');
        return;
      }
      log('engine started, paired as ${record.name} (${record.url}), engines ${record.engines} (${watch.elapsedMilliseconds} ms)');
      if (_demo == 'engine') return;
      await addRepo(record, _demo);
      for (final repo in await repos(record)) {
        log('repository ${repo.name}: ${repo.extensions.length} extensions');
      }
    } on Object catch (error, stack) {
      log('failed: $error\n$stack');
    }
  }

  List<YorinServerRecord> get servers => state.records;

  String? token(int serverId) => serverId == YorinServerRecord.companionId ? companionUrls?.token : ref.read(serverSecretsProvider).get(ServerKeys.yorinToken(serverId));

  YorinServerRecord? server(int serverId) {
    for (final s in allRecords) {
      if (s.serverId == serverId) return s;
    }
    return null;
  }

  /// The connection a Suwayomi record belongs to, if any.
  YorinServerRecord? connectionForSuwayomi(int id) {
    for (final s in state.records) {
      if (s.suwayomiServerId == id) return s;
    }
    return null;
  }

  Future<void> _save() =>
      saveRecords(ref.read(serverPrefsProvider), ServerKeys.yorin, [for (final r in state.records) r.toJson()]);

  void _update(int serverId, YorinServerRecord Function(YorinServerRecord) change) {
    if (!ref.mounted) return;
    state = state.with_([
      for (final s in state.records)
        if (s.serverId == serverId) change(s) else s,
    ]);
    unawaited(_save());
  }

  static Map<String, String> _engineText(ServerInfo info) => {for (final e in info.engines) e.id: YorinServerText.engine(e)};

  // Checking

  /// Reads what the user scanned, pasted or typed, with the access key typed next to it when the address has none.
  static ({YorinServerPairing? pairing, YorinServerConnectError? error}) pairing({
    required String address,
    required String key,
  }) {
    switch (YorinServerRules.parsePairing(address)) {
      case PairingInvalid(:final error):
        return (pairing: null, error: YorinServerConnectError.pairing(error));
      case PairingAddress(:final baseUrl, :final token, :final remoteId):
        final typed = key.trim();
        if (token != null) {
          return (pairing: YorinServerPairing(baseUrl: baseUrl, token: token, remoteId: remoteId), error: null);
        }
        if (typed.isEmpty) return (pairing: null, error: const YorinServerConnectError.state(ServerState.needsToken));
        final valid = YorinServerRules.token(typed);
        if (valid == null) return (pairing: null, error: const YorinServerConnectError.pairing(PairingError.badToken));
        return (pairing: YorinServerPairing(baseUrl: baseUrl, token: valid, remoteId: remoteId), error: null);
    }
  }

  /// Checks the server and, when it answers right, saves the connection and adds what it runs.
  Future<YorinServerRecord> connect({required String baseUrl, required String token, String? remoteId}) async {
    final check = await _client.check(baseUrl: baseUrl, token: token, savedRemoteId: remoteId);
    final info = check.info;
    if (check.state != ServerState.connected || info == null) throw YorinServerConnectError.state(check.state);
    final urls = ServerUrls(baseUrl: baseUrl, token: token);
    await ref.read(serverSecretsProvider).set(ServerKeys.yorinToken(urls.serverId), token);
    final existing = server(urls.serverId);
    final record = YorinServerRecord(
      serverId: urls.serverId,
      remoteId: info.remoteId ?? remoteId,
      name: info.name,
      url: urls.baseUrl,
      addedAt: existing?.addedAt ?? recordNow(),
      version: info.version,
      state: check.state.name,
      engines: check.readyEngines,
      cloudStreamExtensions: info.engines.where((e) => e.id == YorinServerRules.cloudstream).firstOrNull?.extensions,
      engineText: _engineText(info),
      addons: existing?.addons ?? const {},
      addonNames: existing?.addonNames ?? const {},
      suwayomiServerId: existing?.suwayomiServerId,
    );
    final list = [...state.records];
    final index = list.indexWhere((s) => s.serverId == record.serverId);
    if (index >= 0) {
      list[index] = record;
    } else {
      list.add(record);
    }
    state = state.with_(list);
    await _save();
    await _syncEngines(record.serverId, urls, check.readyEngines);
    return server(record.serverId) ?? record;
  }

  /// Starts the CloudStream engine in this iPhone's runtime and pairs with it ("This iPhone"); null when it didn't
  /// come up (iOS `connectOnThisIPhone`).
  Future<YorinServerRecord?> connectOnThisIPhone() async {
    final engine = ref.read(thisIPhoneEngineProvider);
    if (engine == null) return null;
    final started = await engine.start();
    if (started == null) return null;
    try {
      return await connect(baseUrl: started.url, token: started.token);
    } on Object {
      return null;
    }
  }

  Future<void> refreshAll() async {
    for (final server in [...state.records]) {
      if (!ref.mounted) return;
      await refresh(server.serverId);
    }
  }

  /// Checks one server again; a server that doesn't answer keeps its sources and add-ons, shown as Paused.
  Future<void> refresh(int serverId) async {
    final record = server(serverId);
    if (frozen || record == null) return;
    if (record.isCompanion) {
      await companionBackend?.check();
      return;
    }
    checking.add(serverId);
    _touch();
    try {
      await _refresh(record);
    } finally {
      checking.remove(serverId);
      _touch();
    }
  }

  Future<void> _refresh(YorinServerRecord record) async {
    final serverId = record.serverId;
    final token = this.token(serverId);
    var check = await _client.check(baseUrl: record.url, token: token, savedRemoteId: record.remoteId);
    // The engine on this iPhone runs only while the app does: start it (a no-op when it runs) and ask again.
    final engine = record.isOnThisIPhone ? ref.read(thisIPhoneEngineProvider) : null;
    if (check.state != ServerState.connected && engine != null) {
      await engine.start();
      for (final delay in const [0, 1, 2, 4]) {
        if (delay > 0) await Future<void>.delayed(Duration(seconds: delay));
        check = await _client.check(baseUrl: record.url, token: token, savedRemoteId: record.remoteId);
        if (check.state == ServerState.connected) break;
      }
    }
    final newState = token == null ? ServerState.needsToken : check.state;
    _update(serverId, (r) {
      final info = check.info;
      if (check.state == ServerState.connected && info != null) {
        return r.copyWith(
          state: newState.name,
          name: info.name,
          version: info.version,
          engines: check.readyEngines,
          remoteId: r.remoteId ?? info.remoteId,
          cloudStreamExtensions: info.engines.where((e) => e.id == YorinServerRules.cloudstream).firstOrNull?.extensions,
          engineText: _engineText(info),
        );
      }
      return r.copyWith(state: newState.name);
    });
    if (check.state != ServerState.connected || token == null) return;
    await _syncEngines(serverId, ServerUrls(baseUrl: record.url, token: token), check.readyEngines);
  }

  Future<void> _syncEngines(int serverId, ServerUrls urls, List<String> ready) async {
    if (ready.contains(YorinServerRules.suwayomi)) await _syncSuwayomi(serverId, urls);
    // Kotatsu, Shosetsu and IReader extensions installed on the server (`hosted.install`) are sources here.
    if (ready.contains(YorinServerRules.mihon)) unawaited(ref.read(serverHostedProvider.notifier).refresh());
    if (ready.contains(YorinServerRules.cloudstream)) {
      await syncAddons(serverId, urls);
      final record = server(serverId);
      if (record != null) {
        try {
          await repos(record);
        } on Object {
          // The repositories stay as they were last listed.
        }
      }
    }
  }

  // Mihon (through Suwayomi)

  Future<void> _syncSuwayomi(int serverId, ServerUrls urls) async {
    final record = server(serverId);
    if (record == null) return;
    final suwayomi = ref.read(suwayomiHubProvider.notifier);
    try {
      if (suwayomi.server(urls.suwayomiServerId) == null) {
        await suwayomi.addManaged(
          serverId: urls.suwayomiServerId,
          name: record.name,
          url: '${urls.baseUrl}/suwayomi',
          base: urls.suwayomiBase,
          managedBy: serverId,
        );
      } else {
        await suwayomi.refreshSources(urls.suwayomiServerId);
      }
      _update(serverId, (r) => r.copyWith(suwayomiServerId: urls.suwayomiServerId));
    } on Object {
      // Suwayomi on the server didn't answer: its sources stay as they were.
    }
  }

  // CloudStream (as add-ons)

  /// Each extension that loaded becomes a managed add-on; the ones the server no longer lists are removed.
  Future<void> syncAddons(int serverId, ServerUrls urls) async {
    final record = server(serverId);
    if (record == null) return;
    if (record.isCompanion) return companionBackend?.syncAddons();
    final sink = ref.read(managedAddonSinkProvider);
    final List<YorinServerAddon> list;
    try {
      list = await _client.addons(urls);
    } on Object {
      return;
    }
    final rows = {...record.addons};
    final names = {...record.addonNames};
    // Which extensions are anime, from their CloudStream types (the add-on serves them as series and movies).
    final kinds = <String, String>{};
    final types = <String, List<String>>{};
    try {
      for (final repo in await _client.repos(urls)) {
        for (final e in repo.extensions) {
          types.putIfAbsent(e.internalName, () => e.tvTypes);
        }
      }
    } on Object {
      // Without the list the add-ons still install; they just stay out of Anime.
    }
    for (final item in list) {
      final key = urls.addonKey(item.internalName);
      try {
        final manifestUrl = item.manifestUrl ?? urls.manifestUrl(item.internalName);
        final added = await sink.install(manifestUrl);
        if (added == null) continue;
        rows[key] = added.rowKey;
        names[key] = item.name;
        final kind = YorinServerRules.animeKind(types[item.internalName] ?? const []);
        if (kind != null) kinds[manifestUrl] = kind;
      } on Object {
        continue;
      }
    }
    final wanted = {for (final i in list) urls.addonKey(i.internalName)};
    for (final key in rows.keys.toList()) {
      if (wanted.contains(key)) continue;
      final rowKey = rows.remove(key);
      names.remove(key);
      if (rowKey != null) await sink.remove(rowKey);
    }
    _update(serverId, (r) => r.copyWith(addons: rows, addonNames: names, animeAddons: kinds));
  }

  // Removing

  /// Removes everything the connection added: its Suwayomi record, its add-ons and its access key.
  Future<void> disconnect(int serverId) async {
    final record = server(serverId);
    if (record == null) return;
    final sink = ref.read(managedAddonSinkProvider);
    for (final rowKey in record.addons.values) {
      await sink.remove(rowKey);
    }
    final suwayomi = ref.read(suwayomiHubProvider.notifier);
    final id = record.suwayomiServerId;
    final managed = id == null ? null : suwayomi.server(id);
    if (managed != null) await suwayomi.remove(managed);
    await ref.read(serverSecretsProvider).set(ServerKeys.yorinToken(serverId), null);
    ref.read(serverHostedProvider.notifier).forget(serverId);
    _setRepos(serverId, null);
    state = state.with_([
      for (final s in state.records)
        if (s.serverId != serverId) s,
    ]);
    await _save();
  }

  // Repositories and extensions (the CloudStream engine's Bridge)

  ServerUrls? urls(YorinServerRecord record) {
    if (record.isCompanion) return companionUrls;
    final token = this.token(record.serverId);
    return token == null ? null : ServerUrls(baseUrl: record.url, token: token);
  }

  ServerUrls _requireUrls(YorinServerRecord record) =>
      urls(record) ?? (throw const YorinServerConnectError.state(ServerState.needsToken));

  Future<List<YorinServerRepo>> repos(YorinServerRecord record) async {
    if (record.isCompanion) {
      final backend = companionBackend ?? (throw const YorinServerConnectError.state(ServerState.unreachable));
      return backend.repos();
    }
    final list = await _client.repos(_requireUrls(record));
    _setRepos(record.serverId, list);
    return list;
  }

  void _setRepos(int serverId, List<YorinServerRepo>? list) {
    if (list == null) {
      repoCache.remove(serverId);
    } else {
      repoCache[serverId] = list;
    }
    unawaited(ref.read(serverPrefsProvider).write(ServerKeys.yorinRepoCache, CloudStreamRepoLogic.encodeCache(repoCache)));
    _touch();
  }

  /// Removes a repository and, as the engine does, the extensions installed from it; their add-ons go with them.
  Future<void> removeRepo({required int serverId, required String url}) async {
    final record = server(serverId);
    if (record != null && record.isCompanion) {
      await companionBackend?.removeRepo(url);
      return;
    }
    final urls = record == null ? null : this.urls(record);
    if (record == null || urls == null) throw const YorinServerConnectError.state(ServerState.needsToken);
    await _client.removeRepo(urls, url);
    await syncAddons(serverId, urls);
    try {
      await repos(record);
    } on Object {
      // Listed again on the next check.
    }
  }

  // Routing and progress

  static String progressKey(int serverId, String internalName) => '$serverId|$internalName';

  CloudStreamProgress progress(int serverId, String internalName) =>
      _progress[progressKey(serverId, internalName)] ?? const CloudStreamIdle();

  /// The server that hosts a CloudStream repository link (this iPhone's engine when it has it).
  YorinServerRecord? serverHostingRepo(String url) {
    final hosts = [
      for (final s in allRecords)
        CloudStreamHost(
          serverId: s.serverId,
          isOnThisIPhone: s.isOnThisIPhone,
          isConnected: s.parsedState == ServerState.connected,
          repoUrls: [for (final r in repoCache[s.serverId] ?? const <YorinServerRepo>[]) r.url],
        ),
    ];
    final id = CloudStreamRepoLogic.serverHosting(url, hosts);
    return id == null ? null : server(id);
  }

  /// Installs, updates or removes one extension with its progress on the row; failures stay on the row.
  Future<void> run(CloudStreamAction action, {required int serverId, required String repoUrl, required YorinServerExtension extension}) async {
    final record = server(serverId);
    if (record == null) return;
    final key = progressKey(serverId, extension.internalName);
    _progress[key] = CloudStreamWorking(action);
    _touch();
    try {
      if (record.isOnThisIPhone) await ref.read(thisIPhoneEngineProvider)?.start();
      if (action == CloudStreamAction.remove) {
        await uninstall(record, extension);
      } else {
        await install(record, repoUrl: repoUrl, extension: extension);
      }
      _progress.remove(key);
      final addon = action == CloudStreamAction.remove ? null : addonKey(serverId: serverId, internalName: extension.internalName);
      notice = CloudStreamNotice(id: ++_noticeId, name: extension.name, action: action, addonKey: addon);
    } on Object catch (error) {
      _progress[key] = CloudStreamFailed('$error');
    }
    _touch();
    try {
      await repos(record);
    } on Object {
      // The row keeps its last state.
    }
  }

  /// Marks the row busy at once (before any await), so a second tap finds it busy, then runs the action.
  void start(CloudStreamAction action, {required int serverId, required String repoUrl, required YorinServerExtension extension}) {
    final key = progressKey(serverId, extension.internalName);
    if (_progress[key]?.workingText != null) return;
    _progress[key] = CloudStreamWorking(action);
    _touch();
    unawaited(run(action, serverId: serverId, repoUrl: repoUrl, extension: extension));
  }

  /// The installed extension behind a CloudStream add-on (by its add-on row key), with the server that runs it.
  ({YorinServerRecord server, String internalName})? _extensionOfAddon(String rowKey) {
    final owner = ownerOfAddon(rowKey);
    if (owner == null) return null;
    for (final entry in owner.addons.entries) {
      if (entry.value != rowKey) continue;
      final name = CloudStreamRepoLogic.internalNameOfKey(entry.key);
      return name == null ? null : (server: owner, internalName: name);
    }
    return null;
  }

  /// The repository an installed CloudStream add-on (by its add-on row key) comes from.
  String? repoNameForAddon(String rowKey) {
    final found = _extensionOfAddon(rowKey);
    if (found == null) return null;
    for (final repo in repoCache[found.server.serverId] ?? const <YorinServerRepo>[]) {
      if (repo.extensions.any((e) => e.internalName == found.internalName && e.isInstalled)) return repo.name;
    }
    return null;
  }

  /// The types (`tvTypes`) of the CloudStream extension behind an installed add-on (by its add-on row key).
  List<String>? extensionTypesForAddon(String rowKey) {
    final found = _extensionOfAddon(rowKey);
    if (found == null) return null;
    for (final repo in repoCache[found.server.serverId] ?? const <YorinServerRepo>[]) {
      final match = repo.extensions.where((e) => e.internalName == found.internalName).firstOrNull;
      if (match != null) return match.tvTypes;
    }
    return null;
  }

  /// The icon the repository lists for an installed CloudStream add-on (by its add-on row key).
  String? iconUrlForAddon(String rowKey) {
    final found = _extensionOfAddon(rowKey);
    if (found == null) return null;
    for (final repo in repoCache[found.server.serverId] ?? const <YorinServerRepo>[]) {
      final icon = repo.extensions.where((e) => e.internalName == found.internalName).firstOrNull?.iconUrl;
      if (icon != null && icon.isNotEmpty) return icon;
    }
    return null;
  }

  /// The add-on's key for a CloudStream extension installed on [serverId], for "Open" after an install.
  String? addonKey({required int serverId, required String internalName}) {
    final record = server(serverId);
    if (record == null) return null;
    for (final entry in record.addons.entries) {
      if (entry.key.endsWith('/$internalName')) return entry.value;
    }
    return null;
  }

  void clearNotice() {
    notice = null;
    _touch();
  }

  /// Clears a row's failure (Try again or leaving the page).
  void dismissFailure(int serverId, String internalName) {
    final key = progressKey(serverId, internalName);
    if (_progress[key] is CloudStreamFailed) {
      _progress.remove(key);
      _touch();
    }
  }

  Future<void> addRepo(YorinServerRecord record, String url) async {
    await _client.addRepo(_requireUrls(record), url);
  }

  Future<void> install(YorinServerRecord record, {required String repoUrl, required YorinServerExtension extension}) async {
    if (record.isCompanion) return (companionBackend ?? (throw const YorinServerConnectError.state(ServerState.unreachable))).install(repoUrl, extension);
    final urls = _requireUrls(record);
    await _client.install(urls, repoUrl: repoUrl, internalName: extension.internalName, update: extension.isInstalled);
    await syncAddons(record.serverId, urls);
  }

  /// Turns "Use for other titles" on or off for installed extensions (the main switch passes all of them). The cached
  /// repositories follow what the engine answered, so the switches show it at once.
  Future<void> setUseForOtherTitles(YorinServerRecord record, List<String> internalNames, {required bool on}) async {
    final urls = _requireUrls(record);
    for (final name in internalNames) {
      final applied = (await _client.setUseForOtherTitles(urls, name, on)).useForOtherTitles;
      final list = [
        for (final repo in repoCache[record.serverId] ?? const <YorinServerRepo>[])
          YorinServerRepo(
            url: repo.url,
            name: repo.name,
            extensions: [for (final e in repo.extensions) e.internalName == name ? e.withUseForOtherTitles(applied) : e],
          ),
      ];
      if (record.isCompanion) {
        repoCache[record.serverId] = list;
        _touch();
      } else {
        _setRepos(record.serverId, list);
      }
    }
  }

  Future<void> uninstall(YorinServerRecord record, YorinServerExtension extension) async {
    if (record.isCompanion) return (companionBackend ?? (throw const YorinServerConnectError.state(ServerState.unreachable))).uninstall(extension);
    final urls = _requireUrls(record);
    await _client.uninstall(urls, extension.internalName);
    await syncAddons(record.serverId, urls);
  }

  // Finding servers

  /// What a server at [baseUrl] says about itself (no access key needed), for the "Found on your network" rows.
  Future<ServerInfo?> info(String baseUrl) async => (await _client.check(baseUrl: baseUrl)).info;

  // Repositories

  /// Whether a pasted link is a Mihon or CloudStream repository ([YorinServerRules.classifyLink], then what the address
  /// answers), as the repository URL.
  Future<({RepoKind kind, String url})?> classifyRepository(String text) async {
    final link = YorinServerRules.classifyLink(text);
    switch (link.kind) {
      case RepoKind.mihon || RepoKind.cloudstream:
        final url = link.repoUrl;
        return url == null ? null : (kind: link.kind, url: url);
      case RepoKind.needsBody:
        final url = link.repoUrl;
        if (url == null) return null;
        final body = await fetch(url);
        if (body == null) {
          // Mihon's `index.pb` is a protobuf store index, not text.
          final path = url.toLowerCase().split('?').first;
          return path.endsWith('.pb') ? (kind: RepoKind.mihon, url: url) : null;
        }
        var result = YorinServerRules.classifyBody(url: url, body: body);
        if (result.kind == RepoKind.needsPluginList && result.repoUrl != null) {
          result = YorinServerRules.classifyBody(url: url, body: body, pluginList: await fetch(result.repoUrl!));
        }
        return result.kind == RepoKind.mihon || result.kind == RepoKind.cloudstream ? (kind: result.kind, url: url) : null;
      default:
        return null;
    }
  }

  /// Where a pasted repository link could be added: a connected server whose engine can take it.
  Future<RepoOffer?> offer(String text) async {
    final usable = [
      for (final s in state.records)
        if (s.parsedState == ServerState.connected) s,
    ];
    if (usable.isEmpty && ref.read(thisIPhoneEngineProvider) == null) return null;
    final found = await classifyRepository(text);
    if (found == null) return null;
    final engine = found.kind == RepoKind.mihon ? YorinServerRules.suwayomi : YorinServerRules.cloudstream;
    var server = usable.where((s) => s.engines.contains(engine)).firstOrNull;
    // No server runs CloudStream: this iPhone's extension runtime can.
    if (server == null && found.kind == RepoKind.cloudstream) server = await connectOnThisIPhone();
    if (server == null) return null;
    return RepoOffer(serverId: server.serverId, serverName: server.name, kind: found.kind, url: found.url);
  }

  /// Adds the repository to the server: Mihon through Suwayomi's settings (then its extension list is re-read),
  /// CloudStream through the Bridge.
  Future<void> add(RepoOffer offer) async {
    final record = server(offer.serverId);
    if (record == null) throw const YorinServerConnectError.state(ServerState.unreachable);
    if (offer.kind == RepoKind.mihon) {
      final suwayomi = ref.read(suwayomiHubProvider.notifier);
      final id = record.suwayomiServerId;
      final managed = id == null ? null : suwayomi.server(id);
      if (managed == null) throw const YorinServerConnectError.state(ServerState.engineOff);
      final client = suwayomi.client(managed);
      await client.addExtensionRepo(offer.url);
      try {
        await client.extensions(refresh: true);
      } on Object {
        // The list is read again when the extensions screen opens.
      }
    } else {
      await addRepo(record, offer.url);
      try {
        await repos(record);
      } on Object {
        // Listed on the next check.
      }
    }
  }

  /// The pasted CloudStream repository's name, description and extensions (iOS `cloudStreamPreview`).
  Future<CloudStreamRepoPreview?> cloudStreamPreview(String url) async {
    final body = await fetch(url);
    if (body == null) return null;
    final lists = <String?>[];
    try {
      final repo = jsonDecode(body);
      if (repo is Map && repo['pluginLists'] is List) {
        for (final list in (repo['pluginLists'] as List).whereType<String>().take(8)) {
          lists.add(await fetch(list));
        }
      }
    } on FormatException {
      return null;
    }
    return CloudStreamRepoPreview.parse(url, body, lists);
  }

  /// The Mihon repository links the server's Suwayomi reads.
  Future<List<String>> mihonRepos(YorinServerRecord record) async {
    final suwayomi = ref.read(suwayomiHubProvider.notifier);
    final id = record.suwayomiServerId;
    final managed = id == null ? null : suwayomi.server(id);
    if (managed == null) return const [];
    try {
      return await suwayomi.client(managed).extensionRepos();
    } on Object {
      return const [];
    }
  }

  /// A repository index as text; null when it can't be fetched.
  Future<String?> fetch(String link) async {
    final bytes = await fetchBytes(link);
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  /// A repository index as bytes (Mihon's protobuf `index.pb` is not text); null when it can't be fetched.
  Future<Uint8List?> fetchBytes(String link) async {
    try {
      final response = await ref
          .read(serverHttpProvider)
          .get(link, headers: const {'Accept': 'application/json, */*'})
          .timeout(const Duration(seconds: 12));
      if (response.status < 200 || response.status > 299 || response.body.length >= 8000000) return null;
      return response.body;
    } on Object {
      return null;
    }
  }

  /// A Mihon repository's name and size, read from its link (best effort).
  Future<MihonRepoInfo> describeMihonRepo(String link) async {
    var name = Uri.tryParse(link)?.host ?? link;
    int? count;
    final candidates = [link];
    final uri = Uri.tryParse(link);
    if (uri != null && uri.pathSegments.isNotEmpty && !uri.pathSegments.last.contains('index')) {
      candidates.add(uri.resolve('index.min.json').toString());
    }
    for (final candidate in candidates) {
      final bytes = await fetchBytes(candidate);
      if (bytes == null) continue;
      // Mihon's protobuf store index (`index.pb`, often the only index a repository publishes).
      final store = _mihonStore(bytes);
      if (store != null) {
        if (store.name.isNotEmpty) name = store.name;
        count ??= store.extensions?.length;
        continue;
      }
      Object? json;
      try {
        json = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      } on FormatException {
        continue;
      }
      if (json is List) {
        count ??= json.length;
      } else if (json is Map) {
        final meta = json['meta'];
        final title = meta is Map ? meta['name'] : null;
        if (title is String && title.isNotEmpty) name = title;
      }
    }
    return MihonRepoInfo(url: link, name: name, count: count);
  }

  /// How the server add-on at [manifestUrl] is anime (`only`, `also`), null for every other add-on.
  String? animeKind(String manifestUrl) {
    for (final s in allRecords) {
      final kind = s.animeAddons[manifestUrl];
      if (kind != null) return kind;
    }
    return null;
  }

  /// The connection that added the add-on stored under [rowKey], if one did.
  YorinServerRecord? ownerOfAddon(String rowKey) {
    for (final s in allRecords) {
      if (s.addons.values.contains(rowKey)) return s;
    }
    return null;
  }
}

/// [bytes] as a Mihon protobuf store index with a signing key; null for anything else.
MihonStoreIndex? _mihonStore(List<int> bytes) {
  try {
    final store = MihonStoreIndex.decode(bytes);
    return store.signingKey.isEmpty ? null : store;
  } on FormatException {
    return null;
  }
}

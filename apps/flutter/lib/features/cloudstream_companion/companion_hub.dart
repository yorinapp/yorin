/// Yorin's side of the CloudStream add-on (port of `CloudStreamCompanion.kt`, docs/cloudstream-companion.md): finds
/// it, installs it, keeps the repositories added here and the add-ons of its extensions in step, and holds a bind to
/// its service while the app is in use so its server stays up. The repository list lives in the app's preferences;
/// the add-on keeps the `.cs3` files.
///
/// The add-on shows to the rest of the app as a connection like a Yorin server's ([YorinServerHub.setCompanion]), so the
/// repository page, Browse and Settings › Sources list and run it with the code that does it for a server.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../sources/runtime/runtime_providers.dart' show yorinServerClientProvider;
import '../../sources/runtime/yorin_server/cloudstream_repo_logic.dart' show CloudStreamRepoLogic;
import '../../sources/runtime/yorin_server/yorin_server_client.dart';
import '../../l10n/l10n.dart';
import '../../data/backup/backup_merge.dart' show CloudStreamExtensionState, CloudStreamRepoState;
import '../../data/backup/backup_service.dart' show CloudStreamRepoStore;
import '../servers/server_records.dart';
import '../servers/server_store.dart';
import '../servers/yorin_server_hub.dart';
import '../stremio/data/stremio_hub.dart';
import 'companion_logic.dart';

/// The platform side of the add-on. Android overrides it with the channel; elsewhere there is none.
final cloudStreamPlatformProvider = Provider<CloudStreamPlatform>((ref) => const NoCloudStreamPlatform());

/// Where the add-on's own install stands.
enum CompanionInstall { idle, downloading, installing, failed }

class CompanionState {
  const CompanionState({
    this.installed = false,
    this.connected = false,
    this.repos = const [],
    this.install = CompanionInstall.idle,
    this.loaded = false,
    this.failure,
    this.versionCode,
    this.versionName = '',
    this.requiredVersionCode = CompanionRequirement.minimumVersionCode,
  });

  /// The add-on is installed on this device.
  final bool installed;

  /// It answered the last handshake.
  final bool connected;

  /// What the add-on said last (kept while it is away), with the repositories added here.
  final List<YorinServerRepo> repos;
  final CompanionInstall install;
  final bool loaded;

  /// Why the last install failed, while [install] is [CompanionInstall.failed].
  final CompanionFailure? failure;

  /// The installed add-on's version code (null when it isn't installed) and name.
  final int? versionCode;
  final String versionName;

  /// The version code Yorin needs.
  final int requiredVersionCode;

  /// The installed add-on is older than Yorin needs: every CloudStream entry point asks for the update first.
  bool get updateRequired => CompanionRequirement.updateRequired(versionCode, requiredVersionCode);

  /// Extensions of repositories added here that can't run without the add-on.
  int get paused => pausedExtensions(installed: installed, connected: connected, repos: repos);

  CompanionState copyWith({
    bool? installed,
    bool? connected,
    List<YorinServerRepo>? repos,
    CompanionInstall? install,
    bool? loaded,
    CompanionFailure? failure,
    bool clearFailure = false,
    int? versionCode,
    bool clearVersionCode = false,
    String? versionName,
    int? requiredVersionCode,
  }) =>
      CompanionState(
        installed: installed ?? this.installed,
        connected: connected ?? this.connected,
        repos: repos ?? this.repos,
        install: install ?? this.install,
        loaded: loaded ?? this.loaded,
        failure: clearFailure ? null : (failure ?? this.failure),
        versionCode: clearVersionCode ? null : (versionCode ?? this.versionCode),
        versionName: versionName ?? this.versionName,
        requiredVersionCode: requiredVersionCode ?? this.requiredVersionCode,
      );
}

/// The add-on refused or could not be reached.
class CompanionUnavailable implements Exception {
  const CompanionUnavailable([this.message = 'The CloudStream add-on is not available']);
  final String message;
  @override
  String toString() => message;
}

/// Reads a text file from the network (the release manifest); null when it can't be read. Tests replace it.
final companionFetchProvider = Provider<Future<String?> Function(String url)>(
  (ref) => (url) => ref.read(yorinServerHubProvider.notifier).fetch(url),
);

/// Tells the person the add-on was updated (a toast over the app); the app wires it, tests record it.
final companionNoticeProvider = Provider<void Function(String message)>((ref) => (_) {});

final cloudStreamCompanionProvider = NotifierProvider<CloudStreamCompanionHub, CompanionState>(CloudStreamCompanionHub.new);

class CloudStreamCompanionHub extends Notifier<CompanionState> implements CompanionBackend {
  /// How long the add-on stays bound after the app goes to the background (native `RELEASE_AFTER_MS`).
  static const releaseAfter = Duration(seconds: 30);

  CompanionHandshake? _shake;
  ServerUrls? _urls;
  Future<void> _tail = Future.value();
  Timer? _release;
  StreamSubscription<CompanionEvent>? _events;
  var _leases = 0;
  var _bound = false;
  var _started = false;
  var _nightly = false;
  var _fetchedThisRun = false;
  Future<bool>? _installRun;

  /// Repositories and extensions (`url#internalName`) removed here that the add-on may still have: it is told when it
  /// can be reached (native `removedRepos`, `removedExtensions`).
  final _removedRepos = <String>{};
  final _removedExtensions = <String>{};

  /// How long removing a repository waits for the add-on to be told.
  static const tellTimeout = Duration(seconds: 3);

  CloudStreamPlatform get _platform => ref.read(cloudStreamPlatformProvider);
  YorinServerClient get _client => ref.read(yorinServerClientProvider);
  ServerPrefs get _prefs => ref.read(serverPrefsProvider);

  /// Whether this device has an add-on at all (Android).
  bool get supported => _platform.supported;

  @override
  CompanionState build() {
    if (!_platform.supported) return const CompanionState(loaded: true);
    ref.onDispose(() {
      _release?.cancel();
      unawaited(_events?.cancel());
    });
    final saved = _load();
    // The record and the saved repositories reach the rest of the app once this notifier exists.
    Future.microtask(() => _publish());
    return CompanionState(repos: saved, requiredVersionCode: _requiredNow());
  }

  // Saved repositories

  List<YorinServerRepo> _load() {
    final text = _prefs.read(ServerKeys.cloudStreamCompanionRepos);
    if (text == null) return const [];
    try {
      final raw = jsonDecode(text);
      if (raw is! List) return const [];
      return [for (final r in raw) ?YorinServerRepo.fromJson(r)];
    } on FormatException {
      return const [];
    }
  }

  int? _pref(String key) => int.tryParse(_prefs.read(key) ?? '');

  int _requiredNow() => CompanionRequirement.required(
        nightly: _nightly,
        remote: _pref(ServerKeys.cloudStreamAddonRemoteCode),
      );

  Future<void> _save(List<YorinServerRepo> repos) =>
      _prefs.write(ServerKeys.cloudStreamCompanionRepos, jsonEncode([for (final r in repos) r.toJson()]));

  /// The repositories added here, as saved (for backups and restores).
  List<YorinServerRepo> get savedRepositories => _load();

  // Work is done one piece at a time, as the native mutex.
  Future<T> _serial<T>(Future<T> Function() work) {
    final run = _tail.then((_) => work());
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  // Lifecycle

  /// The app came to the front: look for the add-on, reconcile, and keep it bound.
  Future<void> onForeground() async {
    if (!_platform.supported) return;
    if (!_started) {
      _started = true;
      _events = _platform.events().listen(_onEvent);
    }
    _release?.cancel();
    await _refreshInstalled();
    await _bindIfWanted();
    await reconcile();
    final before = state.requiredVersionCode;
    await _refreshRequirement();
    await _refreshInstalled();
    if (ref.mounted && state.requiredVersionCode != before) await reconcile();
  }

  /// A call to one of the add-on's extensions was refused: bind it (which starts its server), take a fresh
  /// handshake and publish the new addresses.
  Future<void> wakeForCall() async {
    if (!_platform.supported || !state.installed) return;
    await _bindIfWanted();
    _urls = null;
    try {
      await syncAddons();
    } on Object {
      // Still away: the call fails with its own error.
    }
  }

  /// The app went to the background: the bind is let go after a while, so a short switch away keeps the server.
  void onBackground() {
    if (!_platform.supported) return;
    _release?.cancel();
    _release = Timer(releaseAfter, _unbind);
  }

  /// Holds the add-on's server up until [release]: for media from it that is open, outside the foreground.
  void acquire() {
    _leases++;
    unawaited(_bindIfWanted());
  }

  void release() {
    _leases = _leases > 0 ? _leases - 1 : 0;
    if (_leases == 0 && !(_release?.isActive ?? false)) unawaited(_unbind());
  }

  void _onEvent(CompanionEvent event) {
    switch (event) {
      case CompanionStage(:final stage):
        if (state.install == CompanionInstall.idle || state.install == CompanionInstall.failed) return;
        state = state.copyWith(
          install: stage == CompanionInstallStage.installing ? CompanionInstall.installing : CompanionInstall.downloading,
        );
      case CompanionPackageChange():
        unawaited(() async {
          await _refreshInstalled();
          await reconcile();
        }());
    }
  }

  Future<void> _bindIfWanted() async {
    if (_bound || !state.installed) return;
    _bound = true;
    await _platform.bind();
  }

  Future<void> _unbind() async {
    if (_leases > 0 || !_bound) return;
    _bound = false;
    await _platform.unbind();
  }

  // Detection and install

  Future<void> _refreshInstalled() async {
    final info = await _platform.info();
    if (!ref.mounted) return;
    _nightly = info.nightly;
    final required = _requiredNow();
    final code = info.installed ? info.versionCode : null;
    final outdated = CompanionRequirement.updateRequired(code, required);
    state = state.copyWith(
      installed: info.installed,
      connected: state.connected && info.installed && !outdated,
      versionCode: code,
      clearVersionCode: code == null,
      versionName: info.versionName ?? '',
      requiredVersionCode: required,
    );
    if (!info.installed) {
      _bound = false;
      _shake = null;
      _urls = null;
    }
    final awaiting = _prefs.read(ServerKeys.cloudStreamAddonAwaitingUpdate) == 'true';
    if (outdated) {
      if (!awaiting) await _prefs.write(ServerKeys.cloudStreamAddonAwaitingUpdate, 'true');
    } else if (info.installed && awaiting) {
      await _prefs.write(ServerKeys.cloudStreamAddonAwaitingUpdate, 'false');
      if (ref.mounted) ref.read(companionNoticeProvider)(currentL10n().browseCsUpdateDone(info.versionName ?? ''));
    }
  }

  /// Reads the release manifest's add-on version code at most once per app start and every six hours (not for Nightly,
  /// whose add-on has no remote field).
  Future<void> _refreshRequirement() async {
    if (_nightly || !ref.mounted) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!CompanionRequirement.shouldFetch(
      nowMs: now,
      fetchedAtMs: _pref(ServerKeys.cloudStreamAddonRemoteFetchedAt) ?? 0,
      fetchedThisRun: _fetchedThisRun,
    )) {
      return;
    }
    _fetchedThisRun = true;
    final body = await ref.read(companionFetchProvider)(CompanionRequirement.manifestUrl);
    if (body == null || !ref.mounted) return;
    await _prefs.write(ServerKeys.cloudStreamAddonRemoteFetchedAt, '$now');
    // A manifest without the field resets to the hardcoded minimum.
    await _prefs.write(ServerKeys.cloudStreamAddonRemoteCode, '${CompanionRequirement.parseManifest(body) ?? 0}');
  }

  /// Downloads the add-on (or updates an older one), checks it is signed with Yorin's own key and hands it to Android's
  /// installer like an extension. Returns whether it ended installed; the repositories waiting are added then. Runs
  /// once at a time: a second caller joins the run, and a sheet leaving the screen never cancels it.
  Future<bool> installCompanion() => _installRun ??= _runInstall().whenComplete(() => _installRun = null);

  Future<bool> _runInstall() async {
    final wasInstalled = state.installed;
    state = state.copyWith(install: CompanionInstall.downloading, clearFailure: true);
    CompanionInstallResult result;
    var threw = false;
    try {
      result = await _platform.install(requiredVersionCode: state.requiredVersionCode);
    } on Object {
      threw = true;
      result = const CompanionInstallResult(ok: false, error: 'install');
    }
    if (!ref.mounted) return false;
    await _refreshInstalled();
    if (!ref.mounted) return false;
    final ok = !threw &&
        CompanionRequirement.installSucceeded(
          wasInstalled: wasInstalled,
          installedNow: state.installed,
          finishedInstalled: result.ok,
          versionCode: state.versionCode,
          requiredVersionCode: state.requiredVersionCode,
        );
    state = state.copyWith(
      install: ok ? CompanionInstall.idle : CompanionInstall.failed,
      failure: ok ? null : CompanionFailure.resolve(recorded: CompanionFailure.ofCode(result.error), closedByUser: false, canInstall: true),
      clearFailure: ok,
    );
    if (ok) {
      await _bindIfWanted();
      await reconcile();
    }
    return ok;
  }

  /// Android's "Install unknown apps" page for Yorin.
  Future<bool> openInstallSettings() => _platform.openInstallSettings();

  /// The old add-on's uninstall prompt, or its app info when that can't open.
  Future<bool> openAddonRemoval() => _platform.openAddonRemoval();

  // The handshake

  /// Reads a fresh handshake; throws [CompanionUnavailable] when there is none.
  Future<ServerUrls> _renew() async {
    final shake = await _platform.handshake();
    if (!shake.isConnected) {
      throw CompanionUnavailable(switch (shake.state) {
        HandshakeState.denied => 'This build is not signed like the CloudStream add-on',
        _ => shake.message ?? 'The CloudStream add-on is not available',
      });
    }
    if (shake.apiVersion != 1) throw const CompanionUnavailable('The CloudStream add-on needs an update');
    _shake = shake;
    return _urls = ServerUrls(baseUrl: shake.baseUrl, token: shake.token);
  }

  /// A call to the add-on. The port and token change whenever it restarts: a refused connection or a 404 (the old
  /// token) asks for a new handshake and repeats the call once.
  Future<T> _send<T>(Future<T> Function(ServerUrls urls) call) async {
    if (state.updateRequired) throw const CompanionUnavailable('The CloudStream add-on needs an update');
    final first = _urls ?? await _renew();
    try {
      return await call(first);
    } on YorinServerException catch (e) {
      // The add-on answered with its own reason (a message), or with a status that isn't a stale token: no retry.
      if (e.message != null || (e.status != null && e.status != 404)) rethrow;
      final fresh = await _renew();
      if (e.status == 404 && fresh.baseUrl == first.baseUrl && fresh.token == first.token) rethrow;
      return call(fresh);
    }
  }

  // Repositories and extensions

  /// Makes the add-on's repositories the ones added here (adding what it lacks, taking what it has), refreshes the
  /// extension lists and the add-ons. Without the add-on the saved lists stay and the add-ons pause.
  Future<void> reconcile() => _serial(_reconcile);

  Future<void> _reconcile() async {
    if (!_platform.supported || !ref.mounted) return;
    final saved = [for (final r in _load()) if (!_removedRepos.contains(r.url)) r];
    if (!state.loaded) state = state.copyWith(repos: saved);
    if (!state.installed || state.updateRequired) {
      // Without the add-on, or with one that must be updated first, nothing is asked of it. The list shown follows
      // what was saved, so a repository removed here leaves the page at once.
      state = state.copyWith(connected: false, loaded: true, repos: _load());
      await _applyAddons(null);
      _publish();
      return;
    }
    try {
      await _renew();
      var remote = await _send(_client.repos);
      if (await _forgetRemoved(remote)) remote = await _send(_client.repos);
      final have = {for (final r in remote) r.url};
      final missing = [for (final r in saved) if (!have.contains(r.url)) r];
      for (final repo in missing) {
        try {
          await _send((urls) => _client.addRepo(urls, repo.url));
        } on YorinServerException {
          // The add-on did not take it; it stays in the saved list.
        }
      }
      if (missing.isNotEmpty) remote = await _send(_client.repos);
      final reinstall = CloudStreamAddonSync.toReinstall(saved, remote);
      for (final (repoUrl, internalName) in reinstall) {
        try {
          await _send((urls) => _client.install(urls, repoUrl: repoUrl, internalName: internalName));
        } on YorinServerException {
          // Installed again on the next reconcile.
        }
      }
      if (reinstall.isNotEmpty) remote = await _send(_client.repos);
      // Repositories only the add-on has are kept as added here.
      final savedUrls = {for (final r in saved) r.url};
      final merged = [
        for (final s in saved) remote.where((r) => r.url == s.url).firstOrNull ?? s,
        for (final r in remote) if (!savedUrls.contains(r.url) && !_removedRepos.contains(r.url)) r,
      ];
      await _save(merged);
      state = state.copyWith(connected: true, repos: merged, loaded: true);
      await _applyAddons(await _send(_client.addons).then(_asAddons));
    } on Object {
      if (!ref.mounted) return;
      state = state.copyWith(connected: false, loaded: true, repos: saved);
      await _applyAddons(null);
    }
    _publish();
  }

  /// Tells the add-on what was removed here while it couldn't be asked, best effort; true when it was told something.
  /// What it no longer has is forgotten.
  Future<bool> _forgetRemoved(List<YorinServerRepo> remote) async {
    final byUrl = {for (final r in remote) r.url: r};
    _removedRepos.retainAll(byUrl.keys);
    _removedExtensions.retainAll({
      for (final repo in remote)
        for (final e in repo.extensions)
          if (e.isInstalled) _stepKey(repo.url, e.internalName),
    });
    var told = false;
    for (final url in _removedRepos.toList()) {
      try {
        await _send((urls) => _client.removeRepo(urls, url));
        told = true;
      } on Object {
        // Told at the next reconcile.
      }
    }
    for (final key in _removedExtensions.toList()) {
      try {
        await _send((urls) => _client.uninstall(urls, key.substring(key.lastIndexOf('#') + 1)));
        told = true;
      } on Object {
        // Told at the next reconcile.
      }
    }
    return told;
  }

  static String _stepKey(String repoUrl, String internalName) => '$repoUrl#$internalName';

  List<CompanionAddon> _asAddons(List<YorinServerAddon> list) => [
        for (final a in list)
          if (a.manifestUrl != null) CompanionAddon(internalName: a.internalName, name: a.name, manifestUrl: a.manifestUrl!),
      ];

  /// The add-ons of the add-on's extensions, brought in line with [companion] (null while it isn't reachable: they
  /// stay, paused). Managed rows keep a stable key; only their address changes between starts.
  Future<void> _applyAddons(List<CompanionAddon>? companion) async {
    final hub = ref.read(stremioHubProvider.notifier);
    final urls = ref.read(cloudStreamUrlsProvider);
    await hub.start();
    if (companion == null) {
      urls.set(const {});
      await hub.reload();
      return;
    }
    urls.set({for (final a in companion) CloudStreamAddonSync.key(a.internalName): a.manifestUrl});
    final installed = ref.read(stremioHubProvider).addons;
    final plan = CloudStreamAddonSync.plan(companion, installed.map((a) => a.key));
    for (final key in plan.remove) {
      hub.removeManaged(key);
    }
    for (final addon in plan.add) {
      try {
        await hub.installManaged(CloudStreamAddonSync.key(addon.internalName), await hub.preview(addon.manifestUrl));
      } on Object {
        continue;
      }
    }
    for (final addon in plan.keep) {
      final row = installed.where((a) => a.key == CloudStreamAddonSync.key(addon.internalName)).firstOrNull;
      if (row == null) continue;
      try {
        final preview = await hub.preview(addon.manifestUrl);
        if (preview.manifest.raw != row.manifest.raw) await hub.installManaged(row.key, preview);
      } on Object {
        // Its last manifest stays.
      }
    }
    await hub.reload();
    _anime = {for (final addon in companion) addon.manifestUrl: ?_animeKind(addon.internalName)};
  }

  Map<String, String> _anime = const {};

  String? _animeKind(String internalName) {
    for (final repo in state.repos) {
      for (final e in repo.extensions) {
        if (e.internalName == internalName) return YorinServerRules.animeKind(e.tvTypes);
      }
    }
    return null;
  }

  /// Shows the add-on to the rest of the app as a connection: nothing while there is nothing to show.
  void _publish() {
    if (!ref.mounted) return;
    final hub = ref.read(yorinServerHubProvider.notifier);
    final rows = ref.read(stremioHubProvider).addons.where((a) => CloudStreamAddonSync.isManaged(a.key));
    final show = state.installed || state.repos.isNotEmpty || rows.isNotEmpty;
    if (!show) {
      hub.setCompanion(record: null, backend: this);
      return;
    }
    final connected = state.installed && state.connected;
    final shake = _shake;
    hub.setCompanion(
      record: YorinServerRecord(
        serverId: YorinServerRecord.companionId,
        name: currentL10n().browseCsAddonName,
        url: shake == null ? 'http://127.0.0.1:0' : shake.baseUrl,
        addedAt: 0,
        version: shake?.versionName,
        state: (connected ? ServerState.connected : ServerState.unreachable).name,
        engines: connected ? const [YorinServerRules.cloudstream] : const [],
        addons: {for (final a in rows) a.key: a.key},
        addonNames: {for (final a in rows) a.key: a.name},
        animeAddons: _anime,
      ),
      urls: _urls,
      repos: state.repos,
      backend: this,
    );
  }

  /// The repositories the add-on lists, kept and shown.
  @override
  Future<List<YorinServerRepo>> repos() async {
    final remote = await _send(_client.repos);
    final saved = _load();
    final savedUrls = {for (final r in saved) r.url};
    final merged = [
      for (final s in saved) remote.where((r) => r.url == s.url).firstOrNull ?? s,
      for (final r in remote) if (!savedUrls.contains(r.url)) r,
    ];
    await _save(merged);
    state = state.copyWith(repos: merged, connected: true);
    _publish();
    return merged;
  }

  @override
  Future<void> check() async {
    await _refreshInstalled();
    await reconcile();
  }

  @override
  Future<void> syncAddons() => _serial(() async {
        if (state.updateRequired) return;
        await _applyAddons(await _send(_client.addons).then(_asAddons));
        _publish();
      });

  /// A link's repository and what it lists, read over the network; null for anything else.
  Future<CloudStreamRepoInfo?> readLink(String link) async =>
      CloudStreamLinks.read(link, ref.read(yorinServerHubProvider.notifier).fetch);

  /// Adds the repository: remembered here at once; given to the add-on when it is installed (otherwise it waits for
  /// the install). Throws what the add-on says when it refuses the link.
  Future<void> addRepository(String link) async {
    final url = CloudStreamLinks.httpUrl(link);
    if (url == null) throw ArgumentError('Not a repository address');
    _removedRepos.remove(url);
    final saved = _load();
    if (saved.every((r) => r.url != url)) {
      final name = Uri.tryParse(url)?.host ?? url;
      await _save([...saved, YorinServerRepo(url: url, name: name, extensions: const [])]);
    }
    state = state.copyWith(repos: _load());
    if (!state.installed || state.updateRequired) {
      _publish();
      return;
    }
    try {
      await _send((urls) => _client.addRepo(urls, url));
    } on YorinServerException catch (e) {
      if (e.message == null && e.status == null) {
        // The add-on is not reachable: it takes the repository when it is.
      } else {
        // The add-on says it is not a CloudStream repository: forget it again.
        await _save(_load().where((r) => r.url != url).toList());
        await reconcile();
        rethrow;
      }
    } on CompanionUnavailable {
      // The add-on is not reachable: it takes the repository when it is.
    }
    await reconcile();
  }

  /// Remembers the repository, installs the add-on and gives it the repository; when the install doesn't happen the
  /// repository is forgotten again. Returns whether the add-on ended installed.
  Future<bool> installAndAdd(String link) async {
    final url = CloudStreamLinks.httpUrl(link);
    if (url == null) return false;
    await addRepository(url);
    if (await installCompanion()) return true;
    if (!state.installed) await removeRepo(url);
    return state.installed;
  }

  /// Removes the repository from Yorin's list and storage at once, whether or not the add-on is installed or running.
  /// The add-on is told afterwards, best effort and never waited on for long; when it can't be reached now, it is told
  /// at the next reconcile.
  @override
  Future<void> removeRepo(String url) async {
    _removedRepos.add(url);
    await _save(_load().where((r) => r.url != url).toList());
    state = state.copyWith(repos: [for (final r in state.repos) if (r.url != url) r]);
    _publish();
    unawaited(() async {
      if (state.installed && !state.updateRequired) {
        try {
          await _send((urls) => _client.removeRepo(urls, url)).timeout(tellTimeout);
          _removedRepos.remove(url);
        } on Object {
          // Told at the next reconcile.
        }
      }
      if (ref.mounted) await reconcile();
    }());
  }

  @override
  Future<void> install(String repoUrl, YorinServerExtension extension) async {
    if (state.updateRequired) return;
    await _send((urls) => _client.install(urls, repoUrl: repoUrl, internalName: extension.internalName, update: extension.isInstalled));
    // The saved list follows what the add-on has now, or the reconcile would install an extension it just removed.
    await repos();
    await reconcile();
  }

  /// Removes the extension. Without a running add-on it is marked as removed here at once (the add-on is told at the
  /// next reconcile), so it never shows an error for an add-on that isn't there.
  @override
  Future<void> uninstall(YorinServerExtension extension) async {
    if (state.installed && state.connected && !state.updateRequired) {
      await _send((urls) => _client.uninstall(urls, extension.internalName));
      await repos();
      await reconcile();
      return;
    }
    final updated = <YorinServerRepo>[];
    for (final repo in _load()) {
      if (repo.extensions.every((e) => e.internalName != extension.internalName)) {
        updated.add(repo);
        continue;
      }
      _removedExtensions.add(_stepKey(repo.url, extension.internalName));
      updated.add(
        YorinServerRepo(
          url: repo.url,
          name: repo.name,
          extensions: [
            for (final e in repo.extensions)
              if (e.internalName == extension.internalName) _notInstalled(e) else e,
          ],
        ),
      );
    }
    await _save(updated);
    state = state.copyWith(repos: updated);
    _publish();
    unawaited(reconcile());
  }

  static YorinServerExtension _notInstalled(YorinServerExtension e) => YorinServerExtension(
        internalName: e.internalName,
        name: e.name,
        version: e.version,
        error: e.error,
        tvTypes: e.tvTypes,
        iconUrl: e.iconUrl,
        language: e.language,
        hasSettings: e.hasSettings,
      );

  /// Updates every extension of [repoUrl] that has an update.
  Future<void> updateAll(String repoUrl) async {
    final repo = state.repos.where((r) => r.url == repoUrl).firstOrNull;
    if (repo == null || state.updateRequired) return;
    // A failure marks that extension and the rest still update (native `runUpdates`); the first one is reported last.
    Object? failed;
    for (final ext in repo.extensions.where(CloudStreamRepoLogic.hasUpdate)) {
      try {
        await _send((urls) => _client.install(urls, repoUrl: repoUrl, internalName: ext.internalName, update: true));
      } on Object catch (error) {
        failed ??= error;
      }
    }
    await repos();
    await reconcile();
    if (failed != null) throw failed;
  }

  /// The extension's own settings screen, in the add-on.
  Future<bool> openSettings(String internalName) => _platform.openSettings(internalName);

  // Backups (top-level 7705, docs/media-backup-format.md): a restore writes the saved list, then reconciles at once.

  /// Replaces the saved list with [repos] (already merged), then reconciles: the add-on is given the repositories and
  /// installs the extensions again. Without the add-on the list stays and the same reconcile runs when it appears.
  Future<void> restoreRepositories(List<YorinServerRepo> repos) async {
    await _save(repos);
    state = state.copyWith(repos: repos);
    await _refreshInstalled();
    await reconcile();
  }
}

/// The saved repositories as a backup's field 7705 reads and writes them (native `CloudStreamBackup`): a restore
/// writes the merged list, and [CloudStreamCompanionHub.restoreRepositories] reconciles at once.
class CompanionBackupStore implements CloudStreamRepoStore {
  CompanionBackupStore(this._hub);
  final CloudStreamCompanionHub _hub;

  @override
  List<CloudStreamRepoState> current() => [
        for (final repo in _hub.savedRepositories)
          CloudStreamRepoState(
            url: repo.url,
            name: repo.name,
            extensions: [
              for (final e in repo.extensions)
                CloudStreamExtensionState(internalName: e.internalName, name: e.name, installed: e.isInstalled),
            ],
          ),
      ];

  @override
  Future<void> save(List<CloudStreamRepoState> repos) => _hub.restoreRepositories([
        for (final repo in repos)
          YorinServerRepo(
            url: repo.url,
            name: repo.name.isEmpty ? (Uri.tryParse(repo.url)?.host ?? repo.url) : repo.name,
            extensions: [
              for (final e in repo.extensions)
                YorinServerExtension(
                  internalName: e.internalName,
                  name: e.name.isEmpty ? e.internalName : e.name,
                  // An installed extension is marked so the add-on installs it again (`toReinstall`).
                  installedVersion: e.installed ? '0' : null,
                ),
            ],
          ),
      ]);
}

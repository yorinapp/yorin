import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../sources/media/media_settings_store.dart';
import '../../sources/media/media_transport.dart';
import 'core/nuvio_manifest.dart';
import 'core/nuvio_streams.dart';
import 'core/skystream.dart';
import 'core/stremio_streams.dart';
import 'runtime/nuvio_host.dart';
import 'runtime/skystream_plugin.dart';
import '../../l10n/l10n.dart';

/// A provider's stored state: the user's switch and its downloaded script (by hash), or why the download failed.
class NuvioProviderState {
  NuvioProviderState({required this.id, required this.enabled, this.sha256, this.version, this.error});

  factory NuvioProviderState.fromJson(Map<String, Object?> json) => NuvioProviderState(
    id: json['id'] as String? ?? '',
    enabled: json['enabled'] as bool? ?? true,
    sha256: json['sha256'] as String?,
    version: json['version'] as String?,
    error: json['error'] as String?,
  );

  final String id;
  bool enabled;
  String? sha256;
  String? version;
  String? error;

  NuvioProviderState copy() => NuvioProviderState(id: id, enabled: enabled, sha256: sha256, version: version, error: error);

  Map<String, Object?> toJson() => {
    'id': id,
    'enabled': enabled,
    'sha256': ?sha256,
    'version': ?version,
    'error': ?error,
  };
}

/// A plugin repository as stored: the manifest text and its providers' states.
class NuvioRepoState {
  NuvioRepoState({
    required this.url,
    required this.manifestJson,
    required this.addedAt,
    required this.updatedAt,
    required this.providers,
  });

  factory NuvioRepoState.fromJson(Map<String, Object?> json) => NuvioRepoState(
    url: json['url'] as String? ?? '',
    manifestJson: json['manifestJSON'] as String? ?? '{}',
    addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ?? DateTime.now(),
    updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    providers: [
      for (final item in (json['providers'] as List? ?? const []))
        if (item is Map<String, Object?>) NuvioProviderState.fromJson(item),
    ],
  );

  final String url;
  final String manifestJson;
  final DateTime addedAt;
  final DateTime updatedAt;
  final List<NuvioProviderState> providers;

  String get id => url;

  Map<String, Object?> toJson() => {
    'url': url,
    'manifestJSON': manifestJson,
    'addedAt': addedAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'providers': [for (final p in providers) p.toJson()],
  };
}

/// A repository read from a link, before it is added.
class NuvioRepositoryPreview {
  const NuvioRepositoryPreview({required this.url, required this.manifest, required this.text});

  final String url;
  final NuvioManifest manifest;
  final String text;
}

/// One plugin's answer for the stream list.
class NuvioAnswer {
  const NuvioAnswer({required this.key, required this.name, required this.result});

  final String key;
  final String name;
  final NuvioRunResult result;
}

/// A plugin file that could not be downloaded or read.
class NuvioDownloadError implements Exception {
  const NuvioDownloadError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What a TMDB id lookup needs from the app: the build's own TMDB token first (when it has one), else the user's key.
typedef TmdbFindByImdb = Future<int?> Function({required String imdbId, required bool isTv});

/// The Movies & TV ids a title already has, and where a found TMDB id is stored (the `externalIDs` table).
abstract interface class ExternalIdStore {
  Future<Map<String, String>> externalIds(int mediaId);
  Future<void> setExternalIds(int mediaId, Map<String, String> ids);
}

/// Nuvio-format plugins (Extensions & Add-ons › Plugins, `docs/NUVIO_PLUGINS.md`): repositories whose `manifest.json`
/// lists JavaScript providers. Scripts are downloaded with the repository (and on Update), stored with their SHA-256
/// (checked before every run) and run by [NuvioHost] for movies and episodes with a TMDB id. SkyStream repositories
/// (`repo.json`, `docs/CLOUDSTREAM_SKYSTREAM.md`) are stored in their Yorin form, a Nuvio manifest whose providers
/// are `.sky` files: their `plugin.js` is what is stored, and it runs behind the adapter with the title to search
/// for. Plugins are third-party code the user chose to install: sandboxed, with the guarded network client only.
class NuvioPlugins {
  NuvioPlugins({
    required this.directory,
    required this.host,
    required this.transport,
    required this.secrets,
    this.tmdbFind,
    String? platform,
  }) : platform = platform ?? defaultPlatform {
    Directory(scriptsDirectory).createSync(recursive: true);
    final file = File(_stateFile);
    if (file.existsSync()) {
      try {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is List) {
          repos = [
            for (final item in decoded)
              if (item is Map<String, Object?>) NuvioRepoState.fromJson(item),
          ];
        }
      } on FormatException {
        // Unreadable state: start empty; the next save replaces it.
      }
    }
  }

  /// What `supportedPlatforms` / `disabledPlatforms` call this app.
  static String get defaultPlatform => Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : 'desktop');

  /// The user's own TMDB key (secure storage), passed to plugins as `TMDB_API_KEY` and used to find TMDB ids.
  static const tmdbKeyAccount = 'plugins.tmdb-key';
  static const resultTtl = Duration(minutes: 10);
  static const errorTtl = Duration(minutes: 1);

  final String directory;
  final NuvioHost host;
  final MediaHttpTransport transport;
  final MediaSecretStore secrets;
  final TmdbFindByImdb? tmdbFind;
  final String platform;

  List<NuvioRepoState> repos = [];
  final _manifests = <String, NuvioManifest?>{};
  final _cache = <String, (DateTime, NuvioRunResult)>{};
  final _changes = StreamController<void>.broadcast();
  String? _tmdbKey;

  String get _stateFile => p.join(directory, 'plugins.json');
  String get scriptsDirectory => p.join(directory, 'scripts');

  /// Fires after every change of [repos] or the TMDB key.
  Stream<void> get changes => _changes.stream;

  void dispose() => _changes.close();

  // MARK: Reading

  /// `plugin:<manifest URL>#<id>`: the provider's key (its `SCRAPER_ID` and its row in the stream list).
  static String key(String repoUrl, String id) => 'plugin:$repoUrl#$id';

  NuvioManifest? manifest(NuvioRepoState repo) {
    if (_manifests.containsKey(repo.url)) return _manifests[repo.url];
    NuvioManifest? parsed;
    try {
      parsed = NuvioManifest.parse(repo.manifestJson);
    } on NuvioManifestError {
      parsed = null;
    }
    return _manifests[repo.url] = parsed;
  }

  NuvioProviderState? state(NuvioRepoState repo, String id) {
    for (final s in repo.providers) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Whether the provider can run here: the repository has it on and doesn't exclude this platform.
  bool usable(NuvioProviderEntry entry) => entry.enabled && !entry.disabled(platform);

  /// Whether the user's switch is on (always off where the provider can't run).
  bool isEnabled(NuvioRepoState repo, NuvioProviderEntry entry) => usable(entry) && (state(repo, entry.id)?.enabled ?? true);

  /// The saved TMDB key; call [loadKey] once at start.
  String? get tmdbKey => (_tmdbKey?.isEmpty ?? true) ? null : _tmdbKey;

  Future<void> loadKey() async {
    _tmdbKey = (await secrets.secret(tmdbKeyAccount))?.trim();
    _changes.add(null);
  }

  Future<void> setTmdbKey(String? key) async {
    final trimmed = key?.trim();
    _tmdbKey = trimmed == null || trimmed.isEmpty ? null : trimmed;
    await secrets.setSecret(tmdbKeyAccount, _tmdbKey);
    _cache.clear();
    _changes.add(null);
  }

  /// Whether any plugin would run for [type].
  bool anyEnabled(NuvioMediaType type) => _runnable(type).isNotEmpty;

  List<({NuvioRepoState repo, NuvioProviderEntry entry})> _runnable(NuvioMediaType type) => [
    for (final repo in repos)
      for (final entry in manifest(repo)?.providers ?? const <NuvioProviderEntry>[])
        if (isEnabled(repo, entry) && entry.supports(type) && state(repo, entry.id)?.sha256 != null) (repo: repo, entry: entry),
  ];

  // MARK: Repositories

  /// Repository files (manifests, `repo.json`, plugin lists), at most 1 MB each.
  SkyFetch get _manifestFetch => (url) => _download(url, max: NuvioManifest.maxManifestBytes);

  /// The repository behind a link, before adding it: its URL, the manifest and the text to store. A CloudStream
  /// repository fails with its message.
  Future<NuvioRepositoryPreview> preview(String link) async {
    final repo = await SkyStream.loadRepository(link, _manifestFetch);
    return NuvioRepositoryPreview(url: repo.url, manifest: repo.manifest, text: repo.text);
  }

  /// Every repository behind a link (a bundle's repositories, the repository file of a GitHub repository page),
  /// before adding them; a bundled repository that can't be read is a failure in its place.
  Future<List<({String link, NuvioRepositoryPreview? preview, Object? error})>> previews(String link) async {
    final attempts = await SkyStream.loadRepositories(link, _manifestFetch);
    return [
      for (final a in attempts)
        (
          link: a.link,
          preview: a.repository == null
              ? null
              : NuvioRepositoryPreview(url: a.repository!.url, manifest: a.repository!.manifest, text: a.repository!.text),
          error: a.error,
        ),
    ];
  }

  /// Adds (or updates) the repository and downloads its providers.
  Future<void> add({required String url, required NuvioManifest manifest, required String text}) async {
    final now = DateTime.now();
    final index = repos.indexWhere((r) => r.url == url);
    final previous = index < 0 ? null : repos[index];
    final repo = NuvioRepoState(
      url: url,
      manifestJson: text,
      addedAt: previous?.addedAt ?? now,
      updatedAt: now,
      providers: [for (final s in previous?.providers ?? const <NuvioProviderState>[]) s.copy()],
    );
    final states = await _downloadScripts(repo, manifest);
    final stored = NuvioRepoState(
      url: url,
      manifestJson: text,
      addedAt: repo.addedAt,
      updatedAt: now,
      providers: states,
    );
    _manifests[url] = manifest;
    if (index >= 0) {
      repos[index] = stored;
    } else {
      repos.add(stored);
    }
    _cache.clear();
    _save();
  }

  /// Fetches the manifest again (a SkyStream repository's `repo.json` and its lists) and re-downloads every provider;
  /// the user's switches are kept.
  Future<void> update(String url) async {
    final data = await _download(url, max: NuvioManifest.maxManifestBytes);
    final repo = await SkyStream.readRepository(url, data, _manifestFetch);
    await add(url: url, manifest: repo.manifest, text: repo.text);
  }

  void remove(String url) {
    final index = repos.indexWhere((r) => r.url == url);
    if (index < 0) return;
    for (final provider in repos[index].providers) {
      try {
        File(_scriptFile(key(url, provider.id))).deleteSync();
      } on FileSystemException {
        // Already gone.
      }
    }
    repos.removeAt(index);
    _manifests.remove(url);
    _cache.clear();
    _save();
  }

  void setEnabled({required String repoUrl, required String id, required bool on}) {
    final r = repos.indexWhere((repo) => repo.url == repoUrl);
    if (r < 0) return;
    final existing = state(repos[r], id);
    if (existing != null) {
      existing.enabled = on;
    } else {
      repos[r].providers.add(NuvioProviderState(id: id, enabled: on));
    }
    _cache.clear();
    _save();
  }

  /// Every provider's script, six at a time (a SkyStream provider's `.sky` file, opened to its `plugin.js`). A provider
  /// whose download fails keeps its previous script and records why; providers the manifest no longer lists are
  /// dropped.
  Future<List<NuvioProviderState>> _downloadScripts(NuvioRepoState repo, NuvioManifest manifest) async {
    final jobs = [
      for (final entry in manifest.providers)
        (entry, NuvioManifest.providerUrl(manifestUrl: repo.url, filename: entry.filename)),
    ];
    final fetched = <String, Object>{};
    var next = 0;
    Future<void> worker() async {
      while (next < jobs.length) {
        final (entry, url) = jobs[next++];
        if (url == null) {
          fetched[entry.id] = NuvioDownloadError('${entry.filename} is not a usable file name');
          continue;
        }
        try {
          final data = await _download(url, max: entry.isSkyStream ? SkyStream.maxSkyBytes : NuvioManifest.maxProviderBytes);
          fetched[entry.id] = entry.isSkyStream ? Uint8List.fromList(utf8.encode(SkyStreamPlugin.pluginJs(data))) : data;
        } catch (e) {
          fetched[entry.id] = e;
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
    return [
      for (final entry in manifest.providers)
        () {
          final row = state(repo, entry.id)?.copy() ?? NuvioProviderState(id: entry.id, enabled: usable(entry));
          final result = fetched[entry.id];
          if (result is Uint8List) {
            try {
              File(_scriptFile(key(repo.url, entry.id))).writeAsBytesSync(result, flush: true);
              row.sha256 = sha256.convert(result).toString();
              row.version = entry.version;
              row.error = null;
            } on FileSystemException {
              row.error = currentL10n().mediaScriptNotSaved;
            }
          } else if (result != null) {
            row.error = SkyStream.errorText(result);
          } else {
            row.error = currentL10n().mediaNotDownloaded;
          }
          return row;
        }(),
    ];
  }

  Future<Uint8List> _download(String url, {required int max}) async {
    final MediaHttpExchange exchange;
    try {
      exchange = await transport.send(
        MediaHttpRequest(
          url: url,
          headers: const {'Accept': 'application/json, application/javascript, text/plain, */*'},
          timeoutMs: 20000,
        ),
      );
    } catch (e) {
      throw NuvioDownloadError(mediaBridgeMessage(e));
    }
    final host = Uri.tryParse(url)?.host ?? url;
    if (exchange.status < 200 || exchange.status >= 300) throw NuvioDownloadError('HTTP ${exchange.status} from $host');
    if (exchange.body.length > max) throw NuvioDownloadError('$host sent more than ${max ~/ 1024} KB');
    return Uint8List.fromList(exchange.body);
  }

  String _scriptFile(String key) => p.join(scriptsDirectory, '${sha256.convert(utf8.encode(key))}.js');

  void _save() {
    try {
      Directory(directory).createSync(recursive: true);
      final file = File(_stateFile);
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(jsonEncode([for (final r in repos) r.toJson()]), flush: true);
      temp.renameSync(file.path);
    } on FileSystemException {
      // Kept in memory; the next change tries again.
    }
    _changes.add(null);
  }

  // MARK: Streams

  /// The plugins that would run for [type], in order: their keys and names (the live stream list's rows).
  List<({String key, String name})> providers(NuvioMediaType type) => [
    for (final r in _runnable(type)) (key: key(r.repo.url, r.entry.id), name: r.entry.name),
  ];

  NuvioRunResult? _cached(String key, NuvioStreamRequest request) {
    final hit = _cache['$key|${request.cacheSuffix}'];
    if (hit == null) return null;
    final ttl = hit.$2.isSuccess ? resultTtl : errorTtl;
    return DateTime.now().difference(hit.$1) < ttl ? hit.$2 : null;
  }

  /// The provider and its stored script, or the error when the script changed since it was downloaded.
  (NuvioProvider?, NuvioRunError?) _provider(NuvioRepoState repo, NuvioProviderEntry entry, String key) {
    try {
      final file = File(_scriptFile(key));
      if (!file.existsSync()) throw const FileSystemException();
      final data = file.readAsBytesSync();
      if (sha256.convert(data).toString() != state(repo, entry.id)?.sha256) throw const FileSystemException();
      return (
        NuvioProvider.fromEntry(id: key, entry: entry, script: utf8.decode(data, allowMalformed: true), skyAdapter: host.scripts.skyAdapter),
        null,
      );
    } on FileSystemException {
      return (null, const NuvioLoadError('the script changed since it was downloaded: update the repository'));
    }
  }

  /// Every enabled plugin's streams for [request]: remembered answers first (10 min, errors 1 min), the rest run in
  /// parallel under the overall deadline. SkyStream plugins search for [title] (`YORIN_TITLE`); Nuvio ones don't get it.
  Future<List<NuvioAnswer>> answers(NuvioStreamRequest request, {SkyStreamTitle? title}) async {
    final list = _runnable(request.mediaType);
    if (list.isEmpty) return const [];
    final now = DateTime.now();
    _cache.removeWhere((_, v) => now.difference(v.$1) >= (v.$2.isSuccess ? resultTtl : errorTtl));
    final globals = NuvioRunGlobals(tmdbApiKey: tmdbKey);
    final done = <String, NuvioRunResult>{};
    final toRun = <(NuvioProvider, NuvioRunGlobals)>[];
    for (final (:repo, :entry) in list) {
      final k = key(repo.url, entry.id);
      final hit = _cached(k, request);
      if (hit != null) {
        done[k] = hit;
        continue;
      }
      final (provider, error) = _provider(repo, entry, k);
      if (provider == null) {
        done[k] = NuvioRunFailed(error!);
        continue;
      }
      toRun.add((provider, entry.isSkyStream ? globals.withTitle(title) : globals));
    }
    if (toRun.isNotEmpty) {
      for (final outcome in await host.runAll(toRun, request)) {
        _cache['${outcome.providerId}|${request.cacheSuffix}'] = (DateTime.now(), outcome.result);
        done[outcome.providerId] = outcome.result;
      }
    }
    return [
      for (final (:repo, :entry) in list)
        if (done[key(repo.url, entry.id)] case final result?) NuvioAnswer(key: key(repo.url, entry.id), name: entry.name, result: result),
    ];
  }

  /// One plugin's streams for [request], as an add-on result grouped under its name; remembered like [answers].
  /// Throws the plugin's error. [cancel] stops the run.
  Future<StremioStreamResult> streams(
    String providerKey,
    NuvioStreamRequest request, {
    SkyStreamTitle? title,
    Future<void>? cancel,
  }) async {
    final match = _runnable(request.mediaType).where((r) => key(r.repo.url, r.entry.id) == providerKey).firstOrNull;
    if (match == null) return const StremioStreamResult();
    NuvioRunResult result;
    final hit = _cached(providerKey, request);
    if (hit != null) {
      result = hit;
    } else {
      final (provider, error) = _provider(match.repo, match.entry, providerKey);
      if (provider == null) {
        result = NuvioRunFailed(error!);
      } else {
        var globals = NuvioRunGlobals(tmdbApiKey: tmdbKey);
        if (match.entry.isSkyStream) globals = globals.withTitle(title);
        result = await host.run(provider, request, globals: globals, cancel: cancel);
        if (result.error is NuvioCancelledError) throw const NuvioCancelled();
        _cache['$providerKey|${request.cacheSuffix}'] = (DateTime.now(), result);
      }
    }
    final failure = result.error;
    if (failure != null) throw failure;
    return NuvioStreams.result(result.streamsOrEmpty, providerName: match.entry.name);
  }

  /// The plugins' streams for the stream picker, as add-on results (grouped under each provider's name, torrents kept
  /// apart like add-on torrents), with a line for each provider that failed.
  Future<StremioStreamResult> streamResult(NuvioStreamRequest request, {SkyStreamTitle? title}) async {
    final results = <StremioStreamResult>[];
    final problems = <String>[];
    for (final answer in await answers(request, title: title)) {
      final failure = answer.result.error;
      if (failure != null) {
        problems.add('${answer.name}: ${failure.description}');
      } else {
        results.add(NuvioStreams.result(answer.result.streamsOrEmpty, providerName: answer.name));
      }
    }
    final merged = StremioStreams.merge(results);
    return merged.copyWith(problems: [...merged.problems, ...problems]);
  }

  // MARK: TMDB ids

  /// TMDB's id for an IMDb id: with the build's TMDB token when it has one, else the user's own key.
  Future<(String?, NuvioDownloadError?)> tmdbId({required String imdb, required NuvioMediaType type}) async {
    if (!imdb.startsWith('tt') || imdb.length < 3 || !RegExp(r'^\d+$').hasMatch(imdb.substring(2))) {
      return (null, NuvioDownloadError(currentL10n().mediaTitleNoTmdbId));
    }
    final built = tmdbFind;
    if (built != null) {
      final id = await built(imdbId: imdb, isTv: type == NuvioMediaType.tv);
      if (id != null) return ('$id', null);
    }
    final key = tmdbKey;
    if (key == null) {
      return (null, NuvioDownloadError(currentL10n().mediaTmdbAddKey));
    }
    final url = Uri.https('api.themoviedb.org', '/3/find/$imdb', {'api_key': key, 'external_source': 'imdb_id'}).toString();
    try {
      final exchange = await transport.send(MediaHttpRequest(url: url, timeoutMs: 8000));
      if (exchange.status == 401) return (null, NuvioDownloadError(currentL10n().mediaTmdbRefusedKey));
      final root = jsonDecode(utf8.decode(exchange.body, allowMalformed: true));
      final results = root is Map ? root[type == NuvioMediaType.tv ? 'tv_results' : 'movie_results'] : null;
      final first = results is List && results.isNotEmpty ? results.first : null;
      final id = first is Map && first['id'] is num ? (first['id'] as num).toInt() : null;
      if (id == null) return (null, NuvioDownloadError(currentL10n().mediaTmdbUnknownTitle));
      return ('$id', null);
    } catch (_) {
      return (null, NuvioDownloadError(currentL10n().mediaTmdbUnreachable));
    }
  }

  /// What to ask plugins for a Movies & TV title: its TMDB id (stored, Cinemeta's, else looked up from the IMDb id and
  /// stored), the type, and season/episode for TV. Null without enabled plugins; a failure says why.
  /// [stremioType] and [videoId] are the Stremio `type/id` (`movie`/`series`, `tt123` or `tt123:1:2`).
  Future<(NuvioStreamRequest?, NuvioDownloadError?)?> request({
    ExternalIdStore? ids,
    int? mediaId,
    int? cinemetaTmdb,
    required String stremioType,
    required String videoId,
    int? season,
    required double number,
  }) async {
    final type = stremioType == 'movie' ? NuvioMediaType.movie : NuvioMediaType.tv;
    if (!anyEnabled(type)) return null;
    final parts = videoId.split(':');
    var known = <String, String>{};
    if (mediaId != null && ids != null) {
      try {
        known = await ids.externalIds(mediaId);
      } catch (_) {
        known = {};
      }
    }
    final stored = known['tmdb']?.trim();
    var tmdb = stored != null && int.tryParse(stored) != null ? stored : cinemetaTmdb?.toString();
    if (tmdb == null) {
      final imdb = known['imdb'] ?? (parts.isNotEmpty && parts.first.startsWith('tt') ? parts.first : null);
      if (imdb == null) return (null, NuvioDownloadError(currentL10n().mediaNoTmdbOrImdb));
      final (id, error) = await tmdbId(imdb: imdb, type: type);
      if (id == null) return (null, error);
      tmdb = id;
      if (mediaId != null && ids != null) {
        try {
          await ids.setExternalIds(mediaId, {'tmdb': id});
        } catch (_) {
          // The id is still used this time.
        }
      }
    }
    switch (type) {
      case NuvioMediaType.movie:
        return (NuvioStreamRequest.movie(tmdb), null);
      case NuvioMediaType.tv:
        final s = parts.length > 1 ? int.tryParse(parts[1]) : null;
        final e = parts.length > 2 ? int.tryParse(parts[2]) : null;
        return (
          NuvioStreamRequest.episode(tmdb, season: s ?? math.max(1, season ?? 1), episode: e ?? math.max(1, number.toInt())),
          null,
        );
    }
  }
}

/// A run that was stopped on purpose (the other providers had answered); not a failure to show.
class NuvioCancelled implements Exception {
  const NuvioCancelled();
}

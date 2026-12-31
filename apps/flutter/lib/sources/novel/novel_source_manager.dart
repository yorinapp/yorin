import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import '../../data/db/novel_records.dart';
import '../js/js_engine.dart';
import '../media/source_shims.dart' show SourceShim;
import 'ireader_source.dart';
import 'mana_source.dart';
import 'novel_js_context.dart';
import 'novel_models.dart';
import 'novel_plugin.dart';
import 'novel_repo.dart';
import 'novel_settings.dart';
import 'novel_site.dart';
import 'novel_storage.dart';
import 'novel_transport.dart';

/// Where plugin repositories are remembered: the `novel_source_repo` table.
abstract interface class NovelRepoStore {
  Future<List<NovelSourceRepoRecord>> novelSourceRepos();
  Future<void> saveNovelSourceRepo(NovelSourceRepoRecord repo);
  Future<void> removeNovelSourceRepo(String url);
}

class InMemoryNovelRepoStore implements NovelRepoStore {
  final repos = <String, NovelSourceRepoRecord>{};

  @override
  Future<List<NovelSourceRepoRecord>> novelSourceRepos() async => repos.values.toList();

  @override
  Future<void> saveNovelSourceRepo(NovelSourceRepoRecord repo) async => repos[repo.url] = repo;

  @override
  Future<void> removeNovelSourceRepo(String url) async => repos.remove(url);
}

/// The bundled runtime scripts (`shared/novel-runtime/dist/`, the files iOS ships in `NovelRuntime/Resources`).
abstract final class NovelRuntimeAssets {
  static const directory = 'lib/sources/novel/resources';
  static const names = ['prelude.js', 'vendor.js', 'runtime.js'];

  /// Reads the three scripts and checks them against `SHA256SUMS`. Throws [StateError] when one differs.
  static Future<NovelScripts> load([AssetBundle? bundle]) async {
    final assets = bundle ?? rootBundle;
    final sums = <String, String>{
      for (final line in const LineSplitter().convert(await assets.loadString('$directory/SHA256SUMS')))
        if (line.trim().split(RegExp(r'\s+')) case [final hash, final name]) name.replaceFirst('*', ''): hash,
    };
    final texts = <String, String>{};
    for (final name in names) {
      final text = await assets.loadString('$directory/$name', cache: false);
      if (sha256.convert(utf8.encode(text)).toString() != sums[name]) {
        throw StateError('$name does not match its pinned SHA-256');
      }
      texts[name] = text;
    }
    return NovelScripts(
      prelude: texts['prelude.js']!,
      vendor: texts['vendor.js']!,
      runtime: texts['runtime.js']!,
      ireaderShim: await SourceShim.ireader.load(bundle),
      shimBase: await SourceShim.shimBase.load(bundle),
      manaShim: await SourceShim.mana.load(bundle),
    );
  }
}

/// Repositories, installs, updates and loaded plugins (MangaKit `NovelSourceManager`). Repositories are saved in
/// `novel_source_repo`; installed plugins live in the [NovelPluginStore]; a plugin's scope is created on first use
/// and kept.
class NovelSourceManager {
  NovelSourceManager({
    required this.store,
    required this.plugins,
    required this.engines,
    required this.scripts,
    required this.transport,
    required this.storage,
    NovelHttpTransport Function(String pluginId)? pluginTransport,
    this.log,
  }) : _pluginTransport = pluginTransport; // ignore: prefer_initializing_formals

  final NovelRepoStore store;
  final NovelPluginStore plugins;
  final JsEngines engines;
  final NovelScripts scripts;

  /// Plugin requests and repository downloads (guarded: plugins choose their own addresses).
  final NovelHttpTransport transport;
  final NovelPluginStorage storage;

  /// Browser mode per plugin (the in-app browser's transport); null sends everything through [transport].
  final NovelHttpTransport Function(String pluginId)? _pluginTransport;
  final void Function(String level, String message)? log;
  final _loaded = <int, NovelPlugin>{};
  var _external = <({InstalledNovelPlugin record, NovelPlugin plugin})>[];
  final _changes = StreamController<void>.broadcast();

  /// Fires after every repository change, install and uninstall.
  Stream<void> get changes => _changes.stream;

  // Repositories

  Future<List<NovelSourceRepoRecord>> repositories() => store.novelSourceRepos();

  /// Fetches [url] and remembers it when it is a plugin index. A repository behind a browser check is still added:
  /// its row offers the check, and the list fills in once the user passed it.
  Future<NovelRepoIndex> addRepository(Uri url) async {
    final NovelRepoIndex index;
    try {
      index = await fetchIndex(url);
    } on NovelRuntimeException catch (e) {
      if (e.failure == NovelFailure.challenge) {
        final saved = [for (final r in await store.novelSourceRepos()) if (r.url == url.toString()) r.kind];
        await store.saveNovelSourceRepo(
          NovelSourceRepoRecord(
            url: url.toString(),
            kind: saved.isEmpty ? 'lnreader' : saved.first,
            addedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        _changes.add(null);
      }
      rethrow;
    }
    await store.saveNovelSourceRepo(NovelSourceRepoRecord(
      url: url.toString(),
      name: index.name,
      kind: index.ireader ? 'ireader' : 'lnreader',
      addedAt: DateTime.now().millisecondsSinceEpoch,
    ));
    _changes.add(null);
    return index;
  }

  Future<void> removeRepository(Uri url) async {
    await store.removeNovelSourceRepo(url.toString());
    _changes.add(null);
  }

  Future<NovelRepoIndex> fetchIndex(Uri url) async => NovelRepoParser.parse(await _get(url), url);

  /// The entries of every saved repository; one that cannot be fetched is skipped and its error returned.
  Future<({List<NovelRepoIndex> indexes, Map<Uri, String> failures})> allIndexes() async {
    final indexes = <NovelRepoIndex>[];
    final failures = <Uri, String>{};
    for (final repo in await repositories()) {
      final url = Uri.tryParse(repo.url);
      if (url == null) continue;
      try {
        final index = await fetchIndex(url);
        // An IReader index restored with the LNReader repos (an older backup's field 6) is kept as one from now on,
        // so the next backup writes it in `mangaRepos` (`contracts/fixtures/backup/repo_layout_cases.json`).
        if (index.ireader && repo.kind != 'ireader') {
          await store.saveNovelSourceRepo(NovelSourceRepoRecord(
            id: repo.id,
            url: repo.url,
            name: repo.name,
            kind: 'ireader',
            addedAt: repo.addedAt,
            position: repo.position,
          ));
        }
        indexes.add(index);
      } catch (e) {
        failures[url] = '$e';
      }
    }
    return (indexes: indexes, failures: failures);
  }

  // Installed plugins

  /// Installed plugins whose files still match their hashes, and those that do not.
  ({List<InstalledNovelPlugin> valid, List<InstalledNovelPlugin> corrupt}) installed() {
    final scan = plugins.scan();
    if (_external.isEmpty) return scan;
    return (valid: [...scan.valid, for (final e in _external) e.record], corrupt: scan.corrupt);
  }

  /// The novel sources of installed extensions (Tsundoku), listed with the plugins; replaced whenever the extensions
  /// change.
  void setExternal(List<({InstalledNovelPlugin record, NovelPlugin plugin})> sources) {
    _external = sources;
    _changes.add(null);
  }

  /// Downloads, test-loads and keeps a plugin.
  Future<InstalledNovelPlugin> install(NovelRepoEntry entry) async {
    final why = entry.unsupportedReason;
    if (why != null) throw NovelRuntimeException(NovelFailure.load, why);
    var script = await _get(entry.scriptUrl);
    if (entry.ireaderEntry != null) {
      // An IReader JS source keeps its entry, the shared runtime and its bundle together.
      final runtime = entry.runtimeUrl;
      script = utf8.encode(IReaderEnvelope.encode(
        entry: entry.ireaderEntry!,
        runtime: runtime == null ? '' : utf8.decode(await _get(runtime), allowMalformed: true),
        code: utf8.decode(script, allowMalformed: true),
      ));
    } else if (entry.manaEntry != null) {
      script = utf8.encode(ManaEnvelope.encode(entry: entry.manaEntry!, code: utf8.decode(script, allowMalformed: true)));
    }
    // The plugin must load before it is kept.
    _load(utf8.decode(script, allowMalformed: true), entry.pluginId).dispose();
    final record = plugins.install(entry, script);
    _loaded.remove(record.id)?.dispose();
    _changes.add(null);
    return record;
  }

  /// Test-loads and keeps a Mana book source whose [code] is already downloaded ([NovelRepoEntry.manaEntry] set).
  Future<InstalledNovelPlugin> installManaBook(NovelRepoEntry entry, String code) async {
    final script = utf8.encode(ManaEnvelope.encode(entry: entry.manaEntry ?? '{}', code: code));
    _load(utf8.decode(script), entry.pluginId).dispose();
    final record = plugins.install(entry, script);
    _loaded.remove(record.id)?.dispose();
    _changes.add(null);
    return record;
  }

  void uninstall(InstalledNovelPlugin plugin) {
    // A Tsundoku source goes with its extension (Extensions), not from Novels.
    if (plugin.isExternal) return;
    _loaded.remove(plugin.id)?.dispose();
    plugins.remove(plugin);
    storage.clear(plugin: plugin.pluginId);
    _changes.add(null);
  }

  Future<List<({InstalledNovelPlugin installed, NovelRepoEntry available})>> updates() async =>
      NovelPluginStore.updates(plugins.installed(), (await allIndexes()).indexes);

  /// The saved setting values of an installed plugin.
  NovelPluginSettingsStore settings(String pluginId) => NovelPluginSettingsStore(pluginId, storage);

  /// Drops the running plugin so the next call loads it again and reads its settings afresh.
  void reloadPlugin(int sourceId) => _loaded.remove(sourceId)?.dispose();

  ({InstalledNovelPlugin record, NovelPlugin plugin})? _legacy(int sourceId) =>
      _external.where((e) => e.plugin.legacyIds.contains(sourceId)).firstOrNull;

  /// The source that was listed under [sourceId] before, for an id no source has now.
  InstalledNovelPlugin? legacyRecord(int sourceId) => _legacy(sourceId)?.record;

  /// The running plugin for a source id; throws `notInstalled`, `integrity` or a load error.
  NovelPlugin plugin(int sourceId) {
    final loaded = _loaded[sourceId];
    if (loaded != null) return loaded;
    final external = _external.where((e) => e.record.id == sourceId).firstOrNull;
    if (external != null) return external.plugin;
    final scan = plugins.scan();
    final record = scan.valid.where((p) => p.id == sourceId).firstOrNull;
    if (record == null) {
      // A saved novel not yet moved to its source's new id still opens.
      final legacy = _legacy(sourceId);
      if (legacy != null) return legacy.plugin;
      final corrupt = scan.corrupt.where((p) => p.id == sourceId).firstOrNull;
      if (corrupt != null) throw NovelRuntimeException(NovelFailure.integrity, corrupt.pluginId);
      throw NovelRuntimeException(NovelFailure.notInstalled, '$sourceId');
    }
    return _loaded[sourceId] = _load(plugins.script(record), record.pluginId);
  }

  NovelPlugin _load(String source, String pluginId) => NovelPlugin.load(
        engines: engines,
        scripts: scripts,
        source: source,
        pluginId: pluginId,
        transport: _pluginTransport?.call(pluginId) ?? transport,
        storage: storage,
        log: log,
      );

  Future<List<int>> _get(Uri url) async {
    final response = await transport.send(NovelHttpRequest(url: url.toString()));
    if (response.status < 200 || response.status >= 300) {
      final error = novelCheckError(
        status: response.status,
        headers: response.headers,
        body: response.body,
        address: Uri.tryParse(response.url) ?? url,
      );
      if (error != null) throw error;
      throw NovelRuntimeException(
        NovelFailure.repository,
        '${url.host.isEmpty ? url : url.host} answered ${response.status}.',
      );
    }
    return response.body;
  }

  void dispose() {
    for (final plugin in _loaded.values) {
      plugin.dispose();
    }
    _loaded.clear();
    _changes.close();
  }
}

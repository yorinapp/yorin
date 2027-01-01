import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../data/db/media_records.dart';
import '../js/js_engine.dart';
import '../js/js_shim_scripts.dart';
import '../runtime/http_client.dart';
import 'media_errors.dart';
import 'media_js_context.dart';
import 'media_json.dart';
import 'media_models.dart';
import 'media_prelude.dart';
import 'media_repo.dart';
import 'media_settings_store.dart';
import 'media_source_host.dart';
import 'media_transport.dart';
import 'shim_formats.dart';
import 'shim_repos.dart';
import 'source_shims.dart';

/// Where media repositories are remembered: the `media_source_repo` table.
abstract interface class MediaRepoStore {
  Future<List<MediaSourceRepoRecord>> mediaSourceRepos();
  Future<void> saveMediaSourceRepo(MediaSourceRepoRecord repo);
  Future<void> removeMediaSourceRepo(String url);
}

class InMemoryMediaRepoStore implements MediaRepoStore {
  final repos = <String, MediaSourceRepoRecord>{};

  @override
  Future<List<MediaSourceRepoRecord>> mediaSourceRepos() async => repos.values.toList();

  @override
  Future<void> saveMediaSourceRepo(MediaSourceRepoRecord repo) async => repos[repo.url] = repo;

  @override
  Future<void> removeMediaSourceRepo(String url) async => repos.remove(url);
}

/// An installed, loaded source.
class InstalledMediaSource {
  const InstalledMediaSource({required this.entry, required this.sha256, required this.host});
  final MediaRepoEntry entry;

  /// SHA-256 of the installed script: the repository's (ours) or the one trusted on first use (Zangetsu).
  final String sha256;
  final MediaSourceHost host;

  int get id => entry.id;
  bool get isVerified => entry.isVerified;
  MediaSourceDescription get description => host.description;
}

/// Installed but not loadable (a changed file, an app downgrade), so the user can remove it.
class BrokenMediaSource {
  const BrokenMediaSource({required this.id, required this.name, required this.reason});
  final int id;
  final String name;
  final String reason;
}

/// A source a repository offers, with what is installed of it.
class AvailableMediaSource {
  const AvailableMediaSource({required this.entry, this.installed});
  final MediaRepoEntry entry;
  final MediaRepoEntry? installed;

  int get id => entry.id;
  bool get hasUpdate => installed != null && entry.isNewerThan(installed!);
}

/// Everything the repositories offer, and the repositories that could not be read.
class MediaCatalog {
  const MediaCatalog({required this.available, required this.failures});
  final List<AvailableMediaSource> available;
  final List<({Uri repository, String message})> failures;

  List<AvailableMediaSource> get updates => available.where((a) => a.hasUpdate).toList();
}

/// Media repositories and installed media sources (MangaKit `MediaSourceManager`): add and remove repositories, list
/// what they offer, install, update and remove sources, keep installed ones loaded, and their settings. Installed
/// sources live in `directory/<source id>/` as `source.js` plus `source.json` (the entry and the script's SHA-256),
/// the same layout as iOS.
class MediaSourceManager {
  MediaSourceManager({
    required this.directory,
    required this.store,
    required this.engines,
    required this.prelude,
    required this.transport,
    MediaSettingsStore? settings,
    SourceHttpClient? downloads,
    this.hostConfiguration = const MediaHostConfiguration(),
    this.shims,
    this.shimScripts,
    this.mangaShims,
    this.mediaLookup,
    this.log,
  })  : settings = settings ?? MediaSettingsStore.memory(),
        _downloads = downloads ?? SourceHttpClient();

  static const _scriptFile = 'source.js';
  static const _manifestFile = 'source.json';

  final Directory directory;
  final MediaRepoStore store;
  final JsEngines engines;

  /// The media prelude's text ([MediaPrelude.load]).
  final String prelude;
  final MediaHttpTransport transport;
  final MediaSettingsStore settings;
  final MediaHostConfiguration hostConfiguration;

  /// The verified Sora and Hayase shims ([SourceShims.load]); without them those formats say so instead of loading.
  final SourceShims? shims;

  /// The verified scripts of the step-3 formats (the shims, the novel runtime's prelude and vendor): Seanime's media
  /// providers load with them, and a Seanime manifest is read by its shim.
  final JsShimScripts? shimScripts;

  /// Installs a manga source of a shim format (Paperback, Mana, Suwatte, a Seanime manga provider) as a JS manga
  /// extension: [entry] and its downloaded code. Those sources are listed by the JS extension manager, not here.
  final Future<void> Function(MediaRepoEntry entry, String code)? mangaShims;
  final void Function(String level, String message)? log;

  /// AniList's entry for a searched title, for the Seanime providers ([MediaSourceHost.mediaLookup]).
  final MediaSearchLookup? mediaLookup;

  /// Repository indexes and scripts: addresses the user added, so not guarded (as on iOS).
  final SourceHttpClient _downloads;
  final _installed = <int, InstalledMediaSource>{};
  final _broken = <int, BrokenMediaSource>{};
  final _changes = StreamController<void>.broadcast();

  /// Fires after every install, uninstall and reload.
  Stream<void> get changes => _changes.stream;

  /// [url] with `v=<token>` added, so caches treat it as a new file (GitHub's CDN keeps raw files for 5 minutes).
  static Uri cacheBusting(Uri url, String token) =>
      url.replace(queryParameters: {...url.queryParametersAll, 'v': token});

  // Repositories

  Future<List<MediaSourceRepoRecord>> repositories() => store.mediaSourceRepos();

  /// Fetches [url], detects its format and remembers it; throws when it is neither format.
  Future<MediaRepoIndex> addRepository(Uri url) async {
    final index = await fetchIndex(url, reload: true);
    await store.saveMediaSourceRepo(MediaSourceRepoRecord(url: url.toString(), name: index.name, kind: index.format.name));
    _changes.add(null);
    return index;
  }

  /// Forgets a repository. Its installed sources stay installed (and keep their ids).
  Future<void> removeRepository(Uri url) async {
    await store.removeMediaSourceRepo(url.toString());
    _changes.add(null);
  }

  /// The sources a repository offers; [reload] skips every cache.
  Future<MediaRepoIndex> fetchIndex(Uri repository, {bool reload = false}) async {
    final target = reload ? cacheBusting(repository, '${DateTime.now().millisecondsSinceEpoch ~/ 1000}') : repository;
    final data = await _download(target, repository);
    final text = utf8.decode(data, allowMalformed: true);
    final json = ShimFormats.tryJson(text);
    if (ShimFormats.isHayaseManifest(json)) return hayaseIndex(text, repository);
    final shimIndex = await _shimIndex(json, repository);
    if (shimIndex != null) return shimIndex;
    // A Paperback repository is its folder: `versioning.json` is in it.
    if (json == null && !repository.path.toLowerCase().endsWith('.json')) {
      final file = repository.replace(path: '${repository.path.endsWith('/') ? repository.path : '${repository.path}/'}versioning.json');
      try {
        final body = ShimFormats.tryJson(utf8.decode(await _download(reload ? cacheBusting(file, '${DateTime.now().millisecondsSinceEpoch ~/ 1000}') : file, file), allowMalformed: true));
        if (ShimRepos.isPaperback(body)) return ShimRepos.paperback((body! as Map).cast(), repository);
      } on MediaRuntimeException {
        // Not a Paperback folder: the first answer's error stands.
      }
    }
    return MediaRepoParser.parse(data, repository);
  }

  /// The Paperback, Mana, Suwatte and Seanime repository files ([ShimRepos]); null when [json] is none of them.
  Future<MediaRepoIndex?> _shimIndex(Object? json, Uri repository) async {
    if (ShimRepos.isSeanimeMarketplace(json)) return seanimeMarketplaceIndex((json! as List).cast<Map>(), repository);
    if (json is! Map) return null;
    final object = json.cast<String, Object?>();
    if (ShimRepos.isPaperback(json)) return ShimRepos.paperback(object, repository);
    if (ShimRepos.isMana(json)) return ShimRepos.mana(object, repository);
    if (ShimRepos.isSuwatte(json)) return ShimRepos.suwatte(object, repository);
    if (ShimRepos.isSeanime(json)) return seanimeIndex(object, repository);
    return null;
  }

  /// A Seanime marketplace: every listed manifest read by the shim (one that fails to read is left out), each entry
  /// keeping its own manifest and address, so it installs like a single manifest.
  Future<MediaRepoIndex> seanimeMarketplaceIndex(List<Map> manifests, Uri repository) async {
    final entries = <MediaRepoEntry>[];
    for (final item in manifests.where(ShimRepos.seanimeHasAddress)) {
      final manifest = item.cast<String, Object?>();
      final link = Uri.tryParse('${manifest['manifestURI'] ?? ''}');
      try {
        final index = await seanimeIndex(manifest, link == null ? repository : repository.resolveUri(link));
        entries.addAll(index.entries);
      } on Object {
        continue;
      }
    }
    if (entries.isEmpty) throw ShimRepos.notRecognised('Seanime');
    return MediaRepoIndex(repository: repository, format: MediaRepoFormat.seanime, name: MediaRepoParser.displayName(repository), entries: entries);
  }

  /// A Seanime manifest read by its shim (`__seanimeShim.parseManifest`): the kind, what this device can run, the
  /// payload address and the settings rows.
  Future<MediaRepoIndex> seanimeIndex(Map<String, Object?> manifest, Uri repository) async {
    final scripts = shimScripts ?? (throw MediaRuntimeException.load('The Seanime shim is not bundled'));
    final context = MediaJsContext.loadSeanime(
      engines: engines,
      prelude: prelude,
      novelPrelude: scripts.novelPrelude,
      novelVendor: scripts.novelVendor,
      shimBase: scripts.shims.need(SourceShim.shimBase),
      shim: scripts.shims.need(SourceShim.seanime),
      sourceId: 'manifest',
      transport: transport,
      log: log,
    );
    final Object? parsed;
    try {
      parsed = jsonDecode(context.parseSeanimeManifest(jsonEncode(manifest), repository.toString()));
    } finally {
      context.dispose();
    }
    final result = jsonObject(parsed);
    if (result == null) throw ShimRepos.notRecognised('Seanime');
    return ShimRepos.seanime(manifest, result, repository);
  }

  /// A Hayase manifest read by the shim (`__hayaseShim.parseManifest`): the kinds, what this device can run (a Usenet
  /// extension is refused in words), the addresses resolved and the settings rows. One entry per extension.
  Future<MediaRepoIndex> hayaseIndex(String text, Uri repository) async {
    final shim = shims?.hayase ?? (throw MediaRuntimeException.load('The Hayase shim is not bundled'));
    final context = MediaJsContext.loadHayase(
      engines: engines,
      prelude: prelude,
      shim: shim,
      sourceId: 'manifest',
      transport: transport,
      log: log,
    );
    final Object? parsed;
    try {
      parsed = jsonDecode(context.parseHayaseManifest(text, repository.toString()));
    } finally {
      context.dispose();
    }
    final manifest = jsonObject(parsed);
    if (manifest == null) throw MediaRuntimeException.repository('not a Hayase manifest');
    final entries = <MediaRepoEntry>[];
    for (final raw in (manifest['extensions'] as List?) ?? const []) {
      final e = jsonObject(raw);
      final code = jsonNonEmpty(e?['code']);
      final codeUrl = code == null ? null : Uri.tryParse(code);
      if (e == null || codeUrl == null) continue;
      final id = jsonNonEmpty(e['id']) ?? codeUrl.pathSegments.lastOrNull ?? 'extension';
      final languages = jsonStrings(e['languages']);
      final icon = jsonNonEmpty(e['icon']);
      entries.add(MediaRepoEntry(
        repository: repository,
        format: MediaRepoFormat.hayase,
        scriptId: id,
        name: jsonNonEmpty(e['name']) ?? id,
        lang: languages.length == 1 ? languages.first : '',
        types: const ['anime'],
        version: jsonString(e['version']) ?? '0',
        scriptUrl: codeUrl,
        iconUrl: icon == null ? null : Uri.tryParse(icon),
        nsfw: jsonBool(e['nsfw']) ?? false,
        hasSettings: ((e['settings'] as List?) ?? const []).isNotEmpty,
        module: jsonEncode(e),
        unsupportedReason: e['supported'] == false ? (jsonNonEmpty(e['reason']) ?? 'This extension cannot run here') : null,
      ));
    }
    return MediaRepoIndex(
      repository: repository,
      format: MediaRepoFormat.hayase,
      name: jsonNonEmpty(manifest['name']) ?? MediaRepoParser.displayName(repository),
      entries: entries,
    );
  }

  /// What every remembered repository offers. A repository that fails is reported and does not hide the others.
  Future<MediaCatalog> catalog({bool reload = false}) async {
    final available = <AvailableMediaSource>[];
    final failures = <({Uri repository, String message})>[];
    for (final record in await store.mediaSourceRepos()) {
      final url = Uri.tryParse(record.url);
      if (url == null) continue;
      try {
        final index = await fetchIndex(url, reload: reload);
        available.addAll([
          for (final entry in index.entries) AvailableMediaSource(entry: entry, installed: _installed[entry.id]?.entry),
        ]);
      } catch (e) {
        failures.add((repository: url, message: '$e'));
      }
    }
    return MediaCatalog(available: available, failures: failures);
  }

  Future<List<int>> _download(Uri target, Uri shown) async {
    final response = await _downloads.get(target, ensureSuccess: false);
    if (!response.isSuccessful) throw MediaRuntimeException.repository('$shown answered HTTP ${response.status}.');
    return response.bytes;
  }

  // Installed

  /// Loads every installed source from disk; call once at launch.
  Future<void> loadInstalled() async {
    for (final source in _installed.values) {
      source.host.dispose();
    }
    _installed.clear();
    _broken.clear();
    if (!directory.existsSync()) return;
    for (final folder in directory.listSync().whereType<Directory>()) {
      final id = int.tryParse(p.basename(folder.path));
      if (id == null) continue;
      var name = p.basename(folder.path);
      try {
        final manifest = jsonDecode(File(p.join(folder.path, _manifestFile)).readAsStringSync()) as Map<String, Object?>;
        final entry = MediaRepoEntry.fromJson(manifest['entry']! as Map<String, Object?>);
        name = entry.name;
        final data = File(p.join(folder.path, _scriptFile)).readAsBytesSync();
        final digest = MediaPrelude.sha256Hex(data);
        final expected = manifest['sha256'] as String? ?? '';
        if (digest != expected) throw MediaRuntimeException.integrity(expected, digest);
        _installed[id] = await _load(data, entry, digest);
      } catch (e) {
        _broken[id] = BrokenMediaSource(id: id, name: name, reason: '$e');
      }
    }
    _changes.add(null);
  }

  /// The sources the app browses: the installed ones and the external ones, without Hayase extensions (those feed the
  /// stream lists, [offerSources]).
  List<InstalledMediaSource> installedSources() => [
        for (final s in [..._installed.values, ..._external.values])
          if (!s.entry.isOffer) s,
      ]..sort((a, b) => a.entry.name.toLowerCase().compareTo(b.entry.name.toLowerCase()));

  /// The installed Hayase extensions (torrent, subtitle and web-seed sources), by name.
  List<InstalledMediaSource> offerSources() =>
      [for (final s in _installed.values) if (s.entry.isOffer) s]..sort((a, b) => a.entry.name.toLowerCase().compareTo(b.entry.name.toLowerCase()));

  /// Sources that something else installs and keeps (Aniyomi extensions run by the extension host): listed and
  /// served like the others, not installed or removed here.
  final _external = <int, InstalledMediaSource>{};

  void setExternalSources(List<InstalledMediaSource> sources) {
    _external
      ..clear()
      ..addEntries([for (final source in sources) MapEntry(source.id, source)]);
    _changes.add(null);
  }

  List<BrokenMediaSource> brokenSources() => _broken.values.toList()..sort((a, b) => a.name.compareTo(b.name));

  MediaSourceHost? host(int id) => (_installed[id] ?? _external[id])?.host;

  InstalledMediaSource? installedSource(int id) => _installed[id] ?? _external[id];

  /// Downloads, verifies and loads [entry], replacing an installed version.
  ///
  /// A manga source of a shim format is installed as a JS manga extension instead, and this returns null for it.
  Future<InstalledMediaSource?> install(MediaRepoEntry listed) async {
    final entry = await _completeSeanime(listed);
    final why = entry.unsupportedReason;
    if (why != null) throw MediaRuntimeException.load(why);
    if (!entry.isSupported) throw MediaRuntimeException.unsupportedApi(entry.mediaApi, MediaPrelude.mediaApi);
    // Keyed by the expected hash (or version), so a CDN can't hand back the previous file.
    if (entry.isMangaShim) return _installMangaShim(entry);
    final inline = entry.format == MediaRepoFormat.seanime ? ShimRepos.seanimeInlinePayload(entry) : null;
    if (inline != null) return installScript(utf8.encode(inline), entry);
    final sha = entry.sha256;
    final token = sha != null
        ? sha.substring(0, sha.length < 16 ? sha.length : 16)
        : '${entry.version}-${DateTime.now().millisecondsSinceEpoch ~/ 1000}';
    return installScript(await _download(cacheBusting(entry.scriptUrl, token), entry.scriptUrl), entry);
  }

  /// A marketplace row names the extension's own manifest, which is where its code is: that one is read in place of
  /// the summary.
  Future<MediaRepoEntry> _completeSeanime(MediaRepoEntry entry) async {
    if (entry.format != MediaRepoFormat.seanime || entry.unsupportedReason != null) return entry;
    final address = ShimRepos.seanimeSummaryManifest(entry);
    if (address == null) return entry;
    final body = ShimFormats.tryJson(utf8.decode(await _download(address, address), allowMalformed: true));
    final manifest = jsonObject(body);
    if (manifest == null) throw ShimRepos.notRecognised('Seanime');
    final full = (await seanimeIndex(manifest, address)).entries.single;
    if (ShimRepos.seanimeSummaryManifest(full) != null) {
      throw MediaRuntimeException.load('The extension has no code to download');
    }
    return full;
  }

  Future<InstalledMediaSource?> _installMangaShim(MediaRepoEntry entry) async {
    final install = mangaShims ?? (throw MediaRuntimeException.load('Manga shims are not available'));
    final inline = entry.format == MediaRepoFormat.seanime ? ShimRepos.seanimeInlinePayload(entry) : null;
    final code = inline ?? utf8.decode(await _download(cacheBusting(entry.scriptUrl, '${DateTime.now().millisecondsSinceEpoch ~/ 1000}'), entry.scriptUrl), allowMalformed: true);
    await install(entry, code);
    _changes.add(null);
    return null;
  }

  /// Installs a script already downloaded; nothing is written unless it passes the integrity rule and loads.
  ///
  /// Ours: the SHA-256 must equal the entry's. Zangetsu: a listed `sha256` must match too; otherwise the first script
  /// seen for a version is trusted, and a different script under the same version is refused.
  Future<InstalledMediaSource> installScript(List<int> data, MediaRepoEntry entry) async {
    final why = entry.unsupportedReason;
    if (why != null) throw MediaRuntimeException.load(why);
    if (!entry.isSupported) throw MediaRuntimeException.unsupportedApi(entry.mediaApi, MediaPrelude.mediaApi);
    final digest = MediaPrelude.sha256Hex(data);
    final expected = entry.sha256;
    final current = _installed[entry.id];
    if (expected != null) {
      if (digest != expected) throw MediaRuntimeException.integrity(expected, digest);
    } else if (entry.format == MediaRepoFormat.shiori) {
      throw MediaRuntimeException.integrity('', digest);
    } else if (current != null &&
        SemanticVersion(current.entry.version) == SemanticVersion(entry.version) &&
        current.sha256 != digest) {
      throw MediaRuntimeException.integrity(current.sha256, digest);
    }
    final loaded = await _load(data, entry, digest);
    try {
      final folder = Directory(p.join(directory.path, '${entry.id}'));
      folder.createSync(recursive: true);
      _writeAtomic(File(p.join(folder.path, _scriptFile)), data);
      _writeAtomic(
        File(p.join(folder.path, _manifestFile)),
        utf8.encode(jsonEncode({'entry': entry.toJson(), 'sha256': digest})),
      );
    } catch (_) {
      // Not kept: the new scope goes, the installed version (if any) keeps running.
      loaded.host.dispose();
      rethrow;
    }
    current?.host.dispose();
    _installed[entry.id] = loaded;
    _broken.remove(entry.id);
    _changes.add(null);
    return loaded;
  }

  /// Removes a source, its files and its settings (secrets included).
  Future<void> uninstall(int id) async {
    final definitions = _installed[id]?.description.settings ?? const <MediaSettingDef>[];
    final folder = Directory(p.join(directory.path, '$id'));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    await settings.removeAll(id, definitions);
    _installed.remove(id)?.host.dispose();
    _broken.remove(id);
    _changes.add(null);
  }

  Future<InstalledMediaSource> _load(List<int> data, MediaRepoEntry entry, String sha256) async {
    final String script;
    try {
      script = utf8.decode(data);
    } on FormatException {
      throw MediaRuntimeException.load('The script is not UTF-8');
    }
    // Secrets need the declared settings, known only once the script ran: load with the plain values, then inject
    // the full set.
    final previous = _installed[entry.id]?.description.settings ?? const <MediaSettingDef>[];
    final MediaJsContext context;
    switch (entry.format) {
      case MediaRepoFormat.hayase:
        context = MediaJsContext.loadHayase(
          engines: engines,
          prelude: prelude,
          shim: shims?.hayase ?? (throw MediaRuntimeException.load('The Hayase shim is not bundled')),
          sourceId: entry.scriptId,
          entry: entry.module ?? '{}',
          code: script,
          settings: await settings.values(entry.id, previous),
          transport: transport,
          log: log,
        );
      case MediaRepoFormat.sora:
        context = MediaJsContext.load(
          engines: engines,
          prelude: prelude,
          script: script,
          name: 'sora-${entry.id}',
          sourceId: entry.scriptId,
          settings: await settings.values(entry.id, previous),
          transport: transport,
          log: log,
          soraModule: entry.module,
          shim: shims?.sora ?? (throw MediaRuntimeException.load('The Sora shim is not bundled')),
        );
      case MediaRepoFormat.seanime:
        final scripts = shimScripts ?? (throw MediaRuntimeException.load('The Seanime shim is not bundled'));
        context = MediaJsContext.loadSeanime(
          engines: engines,
          prelude: prelude,
          novelPrelude: scripts.novelPrelude,
          novelVendor: scripts.novelVendor,
          shimBase: scripts.shims.need(SourceShim.shimBase),
          shim: scripts.shims.need(SourceShim.seanime),
          sourceId: entry.scriptId,
          entry: ShimRepos.loadEntry(entry),
          tsStrip: scripts.shims[SourceShim.tsStrip],
          code: script,
          settings: await settings.values(entry.id, previous),
          transport: transport,
          log: log,
        );
      case MediaRepoFormat.paperback || MediaRepoFormat.mana || MediaRepoFormat.suwatte:
        throw MediaRuntimeException.load('${entry.format.name} sources are manga sources: they install as JS extensions');
      case MediaRepoFormat.shiori || MediaRepoFormat.zangetsu:
        context = MediaJsContext.load(
          engines: engines,
          prelude: prelude,
          script: script,
          name: entry.pkg ?? entry.scriptId,
          sourceId: entry.scriptId,
          settings: await settings.values(entry.id, previous),
          transport: transport,
          log: log,
        );
    }
    final seanime = entry.format == MediaRepoFormat.seanime;
    final host = MediaSourceHost.script(
      context,
      configuration: hostConfiguration,
      opaqueIds: seanime,
      mediaLookup: seanime ? mediaLookup : null,
    );
    host.updateSettings(await settings.values(entry.id, host.description.settings));
    return InstalledMediaSource(entry: entry, sha256: sha256, host: host);
  }

  // Settings

  List<MediaSettingDef> settingDefinitions(int id) => _installed[id]?.description.settings ?? const [];

  /// The stored values, secrets included.
  Future<Map<String, Object?>> settingValues(int id) => settings.values(id, settingDefinitions(id));

  /// Stores one value (secrets in secure storage) and hands the new `__settings` to the script.
  Future<void> setSetting(Object? value, {required String key, required int id}) async {
    final source = _installed[id] ?? (throw MediaRuntimeException.notInstalled(id));
    final definition = source.description.settings.where((d) => d.key == key).firstOrNull;
    await settings.set(value, key: key, secret: definition?.isSecret ?? false, sourceId: id);
    source.host.updateSettings(await settingValues(id));
  }

  void dispose() {
    for (final source in _installed.values) {
      source.host.dispose();
    }
    _installed.clear();
    _changes.close();
  }

  static void _writeAtomic(File file, List<int> bytes) {
    final temp = File('${file.path}.tmp');
    temp.writeAsBytesSync(bytes, flush: true);
    temp.renameSync(file.path);
  }
}

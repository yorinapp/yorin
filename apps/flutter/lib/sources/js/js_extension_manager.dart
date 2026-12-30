import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'js_http.dart';
import 'js_manga_source.dart';
import 'js_models.dart';
import 'js_runtime.dart';
import 'js_shim_scripts.dart';

/// An installed, loaded extension.
class JsInstalledExtension {
  JsInstalledExtension({
    required this.info,
    required this.repository,
    required this.sources,
    required this.icon,
    required this.runtime,
  });

  final JsExtensionInfo info;
  final String repository;
  final List<JsMangaSource> sources;
  final File? icon;
  final JsExtensionRuntime runtime;
}

/// Installed but not loadable (for example after an app downgrade), so it can be seen and removed.
class JsBrokenExtension {
  const JsBrokenExtension(this.pkg, this.reason);
  final String pkg;
  final String reason;
}

class JsExtensionsState {
  const JsExtensionsState({
    this.loaded = false,
    this.installed = const {},
    this.broken = const {},
    this.available = const [],
    this.repositories = const [],
  });

  /// False until the installed extensions have loaded.
  final bool loaded;
  final Map<String, JsInstalledExtension> installed;
  final Map<String, JsBrokenExtension> broken;
  final List<JsExtensionInfo> available;

  /// The `index.json` URLs the user added; none are built in.
  final List<String> repositories;

  List<JsMangaSource> get sources => [for (final extension in installed.values) ...extension.sources];

  bool hasUpdate(JsInstalledExtension extension) =>
      available.any((a) => a.pkg == extension.info.pkg && a.versionCode > extension.info.versionCode);

  JsExtensionsState copyWith({
    bool? loaded,
    Map<String, JsInstalledExtension>? installed,
    Map<String, JsBrokenExtension>? broken,
    List<JsExtensionInfo>? available,
    List<String>? repositories,
  }) =>
      JsExtensionsState(
        loaded: loaded ?? this.loaded,
        installed: installed ?? this.installed,
        broken: broken ?? this.broken,
        available: available ?? this.available,
        repositories: repositories ?? this.repositories,
      );
}

/// Installs, updates and removes JS extensions and keeps the installed ones loaded, as the iOS `ExtensionManager`
/// and Android's `JsExtensionManager` do. A repository serves an `index.json`; each installed extension lives in
/// `<directory>/<pkg>/` as `extension.js`, `extension.json` (the index entry and its repository) and `icon.png`.
class JsExtensionManager {
  JsExtensionManager({
    required this.directory,
    required this.environment,
    required this.repoTransport,
    this.shimScripts,
  });

  /// The scripts the shim extensions (Paperback, Mana, Suwatte, Seanime manga providers) are built from; without them
  /// those extensions are listed as broken, and nothing can be installed.
  final JsShimScripts? shimScripts;

  final Directory directory;
  final JsEnvironment environment;

  /// Fetches repository indexes, scripts and icons.
  final JsHttpTransport repoTransport;

  final _changes = StreamController<JsExtensionsState>.broadcast();
  var _state = const JsExtensionsState();
  Future<void> _lock = Future.value();

  /// Package → the repository whose index listed it in the last refresh.
  var _listedIn = <String, String>{};

  JsExtensionsState get state => _state;
  Stream<JsExtensionsState> get changes => _changes.stream;

  File get _repositoriesFile => File(p.join(directory.path, 'repositories.json'));

  void _set(JsExtensionsState state) {
    _state = state;
    if (!_changes.isClosed) _changes.add(state);
  }

  /// Runs [body] after every earlier install, removal or load.
  Future<T> _locked<T>(Future<T> Function() body) {
    final result = _lock.then((_) => body());
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Loads the installed extensions; an extension that fails is listed as broken, not thrown.
  Future<void> load() => _locked(() async {
        final repositories = await _readRepositories();
        final installed = <String, JsInstalledExtension>{};
        final broken = <String, JsBrokenExtension>{};
        if (await directory.exists()) {
          await for (final entry in directory.list()) {
            if (entry is! Directory) continue;
            final pkg = p.basename(entry.path);
            try {
              final manifest = jsonDecode(await File(p.join(entry.path, _manifest)).readAsString()) as Map;
              final info = JsExtensionInfo.fromJson((manifest['info']! as Map).cast());
              final script = await File(p.join(entry.path, _script)).readAsString();
              final shim = manifest['shim'];
              final runtime = shim is Map
                  ? await _loadShim(pkg, shim.cast<String, Object?>(), script)
                  : await JsExtensionRuntime.load(script, pkg, environment);
              installed[pkg] = _installed(info, manifest['repository']! as String, runtime, File(p.join(entry.path, _icon)));
            } catch (e) {
              environment.log('error', "Couldn't load JS extension $pkg: $e");
              broken[pkg] = JsBrokenExtension(pkg, '$e');
            }
          }
        }
        _set(_state.copyWith(loaded: true, installed: installed, broken: broken, repositories: repositories));
      });

  /// Adds a repository by the URL of its `index.json`, after checking that it is one.
  Future<void> addRepository(String url) async {
    final repository = url.trim();
    final uri = Uri.tryParse(repository);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) {
      throw ArgumentError('Not a URL: $repository');
    }
    if (_state.repositories.contains(repository)) return;
    await fetchIndex(repository);
    await _saveRepositories([..._state.repositories, repository]);
    await refresh();
  }

  /// Forgets a repository; extensions installed from it stay installed.
  Future<void> removeRepository(String url) async {
    await _saveRepositories(_state.repositories.where((r) => r != url).toList());
    _listedIn = {
      for (final MapEntry(:key, :value) in _listedIn.entries)
        if (value != url) key: value,
    };
    _set(_state.copyWith(available: _state.available.where((a) => _listedIn.containsKey(a.pkg)).toList()));
  }

  /// Reads every repository's index. One that fails doesn't hide the others; the first failure is rethrown at the end.
  Future<void> refresh() async {
    final entries = <JsExtensionInfo>[];
    final from = <String, String>{};
    Object? failure;
    for (final repository in _state.repositories) {
      try {
        for (final info in await fetchIndex(repository)) {
          if (from.containsKey(info.pkg)) continue;
          entries.add(info);
          from[info.pkg] = repository;
        }
      } catch (e) {
        failure ??= e;
      }
    }
    _listedIn = from;
    _set(_state.copyWith(available: entries));
    if (failure != null) throw failure;
  }

  Future<List<JsExtensionInfo>> fetchIndex(String repository) async =>
      JsExtensionInfo.parseIndex(utf8.decode(await _download(Uri.parse(repository)), allowMalformed: true));

  /// Downloads, verifies and loads [info], replacing any installed version. Nothing is written unless the script
  /// matches the index's SHA-256, needs a host API this app has, and loads without error.
  Future<void> install(JsExtensionInfo info) {
    if (!isSafePackageName(info.pkg)) return Future.error(ArgumentError('Invalid extension package ${info.pkg}'));
    if (info.api > jsHostApiLevel) return Future.error(JsUnsupportedApiException(info.api));
    final repository = _listedIn[info.pkg] ?? _state.installed[info.pkg]?.repository;
    if (repository == null) return Future.error(StateError('No repository lists ${info.pkg}'));
    return _locked(() async {
      final base = Uri.parse(repository);
      final data = await _download(base.resolve(info.file));
      final digest = sha256.convert(data).toString();
      if (digest != info.sha256.toLowerCase()) {
        throw StateError(
          'The downloaded extension does not match the repository (expected ${info.sha256}, got $digest)',
        );
      }
      final runtime = await JsExtensionRuntime.load(utf8.decode(data), info.pkg, environment);
      final folder = Directory(p.join(directory.path, info.pkg));
      try {
        await folder.create(recursive: true);
        await _writeAtomically(File(p.join(folder.path, _script)), data);
        await _writeAtomically(
          File(p.join(folder.path, _manifest)),
          utf8.encode(jsonEncode({'info': info.toJson(), 'repository': repository})),
        );
        final icon = File(p.join(folder.path, _icon));
        List<int>? iconData;
        try {
          iconData = await _download(info.iconUrl(base));
        } catch (_) {
          iconData = null;
        }
        if (iconData != null) {
          await _writeAtomically(icon, iconData);
        } else if (await icon.exists()) {
          await icon.delete();
        }
        _replace(info.pkg, _installed(info, repository, runtime, icon));
      } catch (_) {
        runtime.close();
        rethrow;
      }
    });
  }

  /// The package a shim extension is installed under: `shim.<format>.<id>`.
  static String shimPackage(MangaShimFormat format, String id) =>
      'shim.${format.id}.${id.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')}';

  Future<JsExtensionRuntime> _loadShim(String pkg, Map<String, Object?> shim, String code) async {
    final scripts = shimScripts ?? (throw const JsLoadException('The shim scripts are not bundled'));
    final format = MangaShimFormat.byId(shim['format'] as String?) ?? (throw JsLoadException('Unknown format ${shim['format']}'));
    final entry = (shim['entry']! as Map).cast<String, Object?>();
    return JsExtensionRuntime.load(
      scripts.compose(format, entry, code),
      pkg,
      environment,
      shimScope: pkg,
      shimStore: environment.preferences(jsSourceId('shim:$pkg', 'all', 1)),
    );
  }

  /// Installs a Paperback, Mana, Suwatte or Seanime manga source from its repository's entry and downloaded [code]
  /// (README: entries and code per format). Nothing is written unless the shim loads it. [repository] is the
  /// repository's address (kept for backups and updates); [id] the source's id in it.
  Future<JsInstalledExtension> installShim({
    required MangaShimFormat format,
    required String id,
    required Map<String, Object?> entry,
    required String code,
    required String repository,
    String versionName = '',
  }) {
    final pkg = shimPackage(format, id);
    return _locked(() async {
      final shim = {'format': format.id, 'entry': entry};
      final runtime = await _loadShim(pkg, shim, code);
      final source = runtime.sources.firstOrNull;
      if (source == null) {
        runtime.close();
        throw JsLoadException('${format.id} source $id declares no source');
      }
      final info = JsExtensionInfo(
        name: source.info.name,
        pkg: pkg,
        versionCode: 1,
        versionName: versionName,
        lang: source.info.lang,
        nsfw: source.info.nsfw,
        api: 2,
        file: _script,
        sha256: sha256.convert(utf8.encode(code)).toString(),
        sources: [
          JsExtensionSourceInfo(name: source.info.name, lang: source.info.lang, id: '${source.id}', baseUrl: source.info.baseUrl),
        ],
      );
      final folder = Directory(p.join(directory.path, pkg));
      try {
        await folder.create(recursive: true);
        await _writeAtomically(File(p.join(folder.path, _script)), utf8.encode(code));
        await _writeAtomically(
          File(p.join(folder.path, _manifest)),
          utf8.encode(jsonEncode({'info': info.toJson(), 'repository': repository, 'shim': shim})),
        );
        final installed = _installed(info, repository, runtime, File(p.join(folder.path, _icon)));
        _replace(pkg, installed);
        return installed;
      } catch (_) {
        runtime.close();
        rethrow;
      }
    });
  }

  Future<void> uninstall(String pkg) => _locked(() async {
        if (!isSafePackageName(pkg)) throw ArgumentError('Invalid extension package $pkg');
        final folder = Directory(p.join(directory.path, pkg));
        if (await folder.exists()) await folder.delete(recursive: true);
        environment.secrets?.removeScope(pkg);
        _replace(pkg, null);
      });

  /// iOS `ExtensionManager.refreshIcons`: saves the icon of every extension installed from [repository] that [index]
  /// lists and that has none on disk (installed before the repository published icons), from the index's icon or the
  /// conventional `icon/<pkg>.png`. An icon that can't be fetched is skipped. Whether any was saved.
  Future<bool> refreshIcons(List<JsExtensionInfo> index, String repository) => _locked(() async {
        var changed = false;
        final base = Uri.parse(repository);
        for (final entry in index) {
          final current = _state.installed[entry.pkg];
          if (current == null || current.repository != repository || !isSafePackageName(entry.pkg)) continue;
          final file = File(p.join(directory.path, entry.pkg, _icon));
          if (await file.exists()) continue;
          List<int>? data;
          for (final url in {entry.iconUrl(base), base.resolve('icon/${entry.pkg}.png')}) {
            try {
              data = await _download(url);
              break;
            } catch (_) {}
          }
          if (data == null) continue;
          try {
            await _writeAtomically(file, data);
          } catch (_) {
            continue;
          }
          _replace(
            entry.pkg,
            JsInstalledExtension(
              info: current.info,
              repository: current.repository,
              sources: current.sources,
              icon: file,
              runtime: current.runtime,
            ),
          );
          changed = true;
        }
        return changed;
      });

  /// iOS `ExtensionIcons.refresh`: [refreshIcons] for every repository's index; a repository that fails is skipped.
  Future<bool> refreshAllIcons() async {
    var changed = false;
    for (final repository in _state.repositories) {
      try {
        if (await refreshIcons(await fetchIndex(repository), repository)) changed = true;
      } catch (_) {}
    }
    return changed;
  }

  /// Where [info]'s icon is in the repository that lists it, for extensions not installed yet; null when no
  /// repository in the last refresh lists it.
  Uri? iconUrl(JsExtensionInfo info) {
    final repository = _listedIn[info.pkg];
    return repository == null ? null : info.iconUrl(Uri.parse(repository));
  }

  /// Whether [pkg] can name a folder under [directory]: a repository index is remote data, and a package such as
  /// `../x` would install or delete outside it.
  static bool isSafePackageName(String pkg) =>
      RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]*$').hasMatch(pkg) && !pkg.contains('..');

  Future<void> dispose() async {
    for (final extension in _state.installed.values) {
      extension.runtime.close();
    }
    await _changes.close();
  }

  JsInstalledExtension _installed(JsExtensionInfo info, String repository, JsExtensionRuntime runtime, File icon) =>
      JsInstalledExtension(
        info: info,
        repository: repository,
        sources: [for (final source in runtime.sources) JsMangaSource(runtime, source, pkg: info.pkg)],
        icon: icon.existsSync() ? icon : null,
        runtime: runtime,
      );

  void _replace(String pkg, JsInstalledExtension? extension) {
    final previous = _state.installed[pkg];
    final installed = {..._state.installed}..remove(pkg);
    if (extension != null) installed[pkg] = extension;
    _set(_state.copyWith(installed: installed, broken: {..._state.broken}..remove(pkg)));
    if (previous != null && !identical(previous.runtime, extension?.runtime)) previous.runtime.close();
  }

  Future<List<int>> _download(Uri url) async {
    final response = await repoTransport.send(JsHttpRequest(url: url, headers: {'Cache-Control': 'no-cache'}));
    if (!response.isSuccessful) throw JsHttpStatusException(response.status, response.url);
    return response.bytes;
  }

  Future<List<String>> _readRepositories() async {
    try {
      return [for (final url in jsonDecode(await _repositoriesFile.readAsString()) as List<Object?>) url! as String];
    } on Object {
      return const [];
    }
  }

  Future<void> _saveRepositories(List<String> repositories) async {
    await directory.create(recursive: true);
    await _writeAtomically(_repositoriesFile, utf8.encode(jsonEncode(repositories)));
    _set(_state.copyWith(repositories: repositories));
  }

  static Future<void> _writeAtomically(File file, List<int> data) async {
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(data, flush: true);
    await temporary.rename(file.path);
  }

  static const _script = 'extension.js';
  static const _manifest = 'extension.json';
  static const _icon = 'icon.png';
}

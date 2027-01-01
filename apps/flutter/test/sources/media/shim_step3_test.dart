import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/js/js_extension_manager.dart';
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_models.dart' show jsSourceId;
import 'package:yorin/sources/js/js_preferences.dart';
import 'package:yorin/sources/js/js_runtime.dart';
import 'package:yorin/sources/js/js_shim_scripts.dart';
import 'package:yorin/sources/js/js_webview.dart';
import 'package:yorin/sources/media/media_js_context.dart';
import 'package:yorin/sources/media/media_repo.dart';
import 'package:yorin/sources/media/media_transport.dart';
import 'package:yorin/sources/media/media_source_host.dart';
import 'package:yorin/sources/media/shim_repos.dart';
import 'package:yorin/sources/media/source_shims.dart';
import 'package:yorin/features/sources/sources_catalog.dart' show shimHasUpdate;
import 'package:yorin/sources/novel/ireader_source.dart';
import 'package:yorin/sources/novel/mana_source.dart';
import 'package:yorin/sources/novel/novel_js_context.dart';
import 'package:yorin/sources/novel/novel_repo.dart';
import 'package:yorin/sources/novel/novel_storage.dart';
import 'package:yorin/sources/novel/novel_transport.dart';

import 'media_test_support.dart';

/// Step 3's other fixtures (contracts/fixtures/sources/{seanime,ireader}, Mana's novel cases), in the real media and novel contexts the way
/// `contracts/source-shims/test/run.mjs` runs them, and the repository files of every new format read into entries.
const _fixtures = '../../contracts/fixtures/sources';

Map<String, Object?> _json(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

({Map<String, Object?>? route, List<int> body}) _answer(Map<String, Object?> spec, String dir, String method, String url, String? body) {
  for (final route in ((spec['routes'] as List?) ?? const []).cast<Map<String, Object?>>()) {
    final target = route['url']! as String;
    final matches = route['match'] == 'prefix' ? url.startsWith(target) : url == target;
    if (!matches || (route['method'] != null && route['method'] != method)) continue;
    if (route['requestBody'] != null && route['requestBody'] != body) continue;
    final bytes = route['file'] != null
        ? File('$dir/${route['file']}').readAsBytesSync()
        : utf8.encode(route['body'] is String ? route['body']! as String : jsonEncode(route['body'] ?? ''));
    return (route: route, body: bytes);
  }
  return (route: null, body: utf8.encode('not found'));
}

class _MediaRoutes implements MediaHttpTransport {
  _MediaRoutes(this.spec, this.dir);
  final Map<String, Object?> spec;
  final String dir;
  final requests = <String>[];

  @override
  Future<MediaHttpExchange> send(MediaHttpRequest request) async {
    final url = request.url.split('#').first;
    requests.add('${request.method} $url');
    final a = _answer(spec, dir, request.method, url, null);
    return MediaHttpExchange(
      status: (a.route?['status'] as int?) ?? (a.route == null ? 404 : 200),
      url: url,
      headers: {for (final e in ((a.route?['headers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
      body: a.body,
    );
  }
}

class _NovelRoutes implements NovelHttpTransport {
  _NovelRoutes(this.spec, this.dir, this.log);
  final Map<String, Object?> spec;
  final String dir;
  final List<String> log;

  @override
  Future<NovelHttpResponse> send(NovelHttpRequest request) async {
    var line = '${request.method} ${request.url.split('#').first}';
    for (final name in ((spec['logHeaders'] as List?) ?? const []).cast<String>()) {
      final value = request.headers[name.toLowerCase()];
      if (value != null) line += ' $name=$value';
    }
    log.add(line);
    final a = _answer(spec, dir, request.method, request.url.split('#').first, request.body == null ? null : utf8.decode(request.body!));
    return NovelHttpResponse(
      status: (a.route?['status'] as int?) ?? (a.route == null ? 404 : 200),
      url: request.url,
      headers: {for (final e in ((a.route?['headers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
      body: a.body,
    );
  }
}

class _JsRoutes implements JsHttpTransport {
  _JsRoutes(this.spec, this.dir);
  final Map<String, Object?> spec;
  final String dir;

  @override
  Future<JsHttpResponse> send(JsHttpRequest request) async {
    final a = _answer(spec, dir, request.method, request.url.toString(), request.body == null ? null : utf8.decode(request.body!));
    return JsHttpResponse(status: (a.route?['status'] as int?) ?? (a.route == null ? 404 : 200), url: request.url, headers: const {}, bytes: a.body);
  }
}

void main() {
  final engines = FlutterJsEngines();
  late SourceShims shims;
  late JsShimScripts scripts;
  late String prelude;

  setUpAll(() {
    String shim(SourceShim s) => File(s.asset).readAsStringSync();
    String novel(String file) => File('lib/sources/novel/resources/$file').readAsStringSync();
    shims = SourceShims(
      sora: shim(SourceShim.sora),
      hayase: shim(SourceShim.hayase),
      others: {for (final s in SourceShim.values) if (s != SourceShim.sora && s != SourceShim.hayase) s: shim(s)},
    );
    scripts = JsShimScripts(shims: shims, novelPrelude: novel('prelude.js'), novelVendor: novel('vendor.js'));
    prelude = preludeText();
  });

  group('Seanime media and manifest cases (contracts/fixtures/sources/seanime/cases.json)', () {
    final dir = '$_fixtures/seanime';
    final spec = _json('$dir/cases.json');
    final sources = spec['sources']! as Map;
    for (final c in (spec['cases']! as List).cast<Map<String, Object?>>().where((c) => c['context'] == 'media' || c['context'] == 'manifest')) {
      test(c['name']! as String, () async {
        final src = (sources[c['source']] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
        final transport = _MediaRoutes(spec, dir);
        MediaJsContext open({String? entry, String code = ''}) => MediaJsContext.loadSeanime(
              engines: engines,
              prelude: prelude,
              novelPrelude: scripts.novelPrelude,
              novelVendor: scripts.novelVendor,
              shimBase: shims.need(SourceShim.shimBase),
              shim: shims.need(SourceShim.seanime),
              sourceId: (src['sourceId'] as String?) ?? 'seanime.example',
              entry: entry,
              tsStrip: shims[SourceShim.tsStrip],
              code: code,
              settings: ((c['settings'] as Map?) ?? const {}).cast<String, Object?>(),
              transport: transport,
            );
        final expected = c['expect']! as Map<String, Object?>;
        Object? value;
        String? error;
        MediaJsContext? context;
        try {
          if (c['context'] == 'manifest') {
            context = open();
            value = jsonDecode(context.parseSeanimeManifest(File('$dir/${c['manifest']}').readAsStringSync(), c['manifestUrl']! as String));
          } else {
            final entry = jsonEncode({'manifest': _json('$dir/${src['manifest']}'), 'manifestUrl': src['manifestUrl']});
            context = open(entry: entry, code: src['code'] == null ? '' : File('$dir/${src['code']}').readAsStringSync());
            if (c['call'] == 'load') {
              value = true;
            } else if (c['call'] == 'describe') {
              value = jsonDecode(context.describeJson());
            } else {
              for (final pre in ((c['before'] as List?) ?? const []).cast<Map<String, Object?>>()) {
                // A `settings` step replaces the stored values, as the app does when the user changes one.
                final changed = pre['settings'] as Map?;
                if (changed != null) {
                  context.setSettings(changed.cast<String, Object?>());
                } else {
                  await context.invoke(pre['call']! as String, jsonEncode(pre['args']));
                }
              }
              value = jsonDecode(await context.invoke(c['call']! as String, jsonEncode(c['args'])));
            }
          }
        } catch (e) {
          error = '$e';
        } finally {
          context?.dispose();
        }
        final wanted = expected['error'] as Map?;
        if (wanted != null) {
          expect(error, isNotNull, reason: 'expected an error with "${wanted['contains']}"');
          final want = wanted['contains']! as String;
          final marker = ' ${c['call']} failed: ';
          expect(error, contains(want.contains(marker) ? want.substring(want.indexOf(marker) + marker.length) : want));
        } else {
          expect(error, isNull);
          if (expected.containsKey('equals')) expect(value, expected['equals']);
        }
        if (expected['requests'] != null) expect(transport.requests, (expected['requests']! as List).cast<String>());
      });
    }
  });

  test('a typed search on a Seanime provider looks its AniList entry up; ids get no web page', () async {
    final dir = '$_fixtures/seanime';
    final spec = _json('$dir/cases.json');
    final src = ((spec['sources']! as Map)['by-id']! as Map).cast<String, Object?>();
    final transport = _MediaRoutes(spec, dir);
    final host = MediaSourceHost.script(
      MediaJsContext.loadSeanime(
        engines: engines,
        prelude: prelude,
        novelPrelude: scripts.novelPrelude,
        novelVendor: scripts.novelVendor,
        shimBase: shims.need(SourceShim.shimBase),
        shim: shims.need(SourceShim.seanime),
        sourceId: src['sourceId']! as String,
        entry: jsonEncode({'manifest': _json('$dir/${src['manifest']}'), 'manifestUrl': src['manifestUrl']}),
        tsStrip: shims[SourceShim.tsStrip],
        code: File('$dir/${src['code']}').readAsStringSync(),
        settings: const {},
        transport: transport,
      ),
      opaqueIds: true,
      mediaLookup: (query) async => {'id': 4242, 'idMal': 77, 'startDate': {'year': 2023}},
    );
    final found = await host.search('example show');
    host.dispose();
    expect(found.single.url, 'ex-show');
    expect(transport.requests, ['GET https://stream.seanime.example.test/by-id?anilist=4242&mal=77&year=2023&q=example%20show']);
  });

  group('IReader JS (contracts/fixtures/sources/ireader/cases.json)', () {
    final dir = '$_fixtures/ireader';
    final spec = _json('$dir/cases.json');
    for (final c in (spec['cases']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () async {
        final expected = c['expect']! as Map<String, Object?>;
        final log = <String>[];
        Object? value;
        String? error;
        if (c['call'] == 'parseIndex') {
          final index = IReaderIndex.parse(
            jsonDecode(File('$dir/${c['index']}').readAsStringSync()) as List,
            Uri.parse(c['indexUrl']! as String),
          );
          value = [
            for (final e in index.entries)
              {
                'id': e.pluginId,
                'name': e.name,
                'lang': e.lang,
                'version': e.version,
                'jsUrl': e.unsupportedReason == null ? e.scriptUrl.toString() : null,
                'runtimeUrl': e.runtimeUrl?.toString(),
                'supported': e.unsupportedReason == null,
                'reason': e.unsupportedReason,
              },
          ];
          final want = (expected['equals']! as List).cast<Map>();
          expect([for (final v in value as List) (v as Map)['id']], [for (final w in want) w['id']]);
          for (var i = 0; i < want.length; i++) {
            for (final key in ['id', 'name', 'lang', 'version', 'jsUrl', 'runtimeUrl', 'supported', 'reason']) {
              expect((value[i] as Map)[key], want[i][key], reason: '${want[i]['id']}.$key');
            }
          }
          return;
        }
        final src = (spec['sources']! as Map)[c['source']]! as Map<String, Object?>;
        final index = IReaderIndex.parse(jsonDecode(File('$dir/${src['index']}').readAsStringSync()) as List, Uri.parse(src['indexUrl']! as String));
        final entry = index.entries.firstWhere((e) => e.pluginId == src['id']);
        final source = IReaderEnvelope.encode(
          entry: entry.ireaderEntry!,
          runtime: src['runtime'] == null ? '' : File('$dir/${src['runtime']}').readAsStringSync(),
          code: File('$dir/${src['code']}').readAsStringSync(),
        );
        NovelJsContext? context;
        try {
          context = NovelJsContext.load(
            engines: engines,
            scripts: NovelScripts(
              prelude: scripts.novelPrelude,
              vendor: scripts.novelVendor,
              runtime: File('lib/sources/novel/resources/runtime.js').readAsStringSync(),
              ireaderShim: shims.need(SourceShim.ireader),
            ),
            source: source,
            pluginId: src['id']! as String,
            transport: _NovelRoutes(spec, dir, log),
            storage: FileNovelPluginStorage.memory(),
          );
          switch (c['call']) {
            case 'load':
              value = {'ok': true};
            case 'describe':
              value = jsonDecode(context.describe());
            default:
              final reply = jsonDecode(await context.invoke(c['call']! as String, jsonEncode(c['args'] ?? const [])));
              if (reply is Map && reply['error'] != null) {
                error = jsonEncode(reply['error']);
              } else {
                value = reply;
              }
          }
        } catch (e) {
          error = '$e';
        } finally {
          context?.dispose();
        }
        final wanted = expected['error'] as Map?;
        if (wanted != null) {
          expect(error, isNotNull, reason: 'expected an error with "${wanted['contains']}"');
          expect(error, contains(wanted['contains']! as String));
        } else {
          expect(error, isNull);
          if (expected.containsKey('equals')) expect(value, expected['equals']);
        }
        if (expected['requests'] != null) expect(log, (expected['requests']! as List).cast<String>());
      });
    }
  });

  group('Mana book sources in Novels (contracts/fixtures/sources/mana/cases.json, novel and install)', () {
    final dir = '$_fixtures/mana';
    final spec = _json('$dir/cases.json');
    final cases = (spec['cases']! as List).cast<Map<String, Object?>>().where((c) => c['context'] == 'novel' || c['context'] == 'install').toList();
    test('the novel and install cases are all here', () => expect(cases.length, 13));
    for (final c in cases) {
      test(c['name']! as String, () async {
        final expected = c['expect']! as Map<String, Object?>;
        final src = (spec['sources']! as Map)[c['source']]! as Map<String, Object?>;
        final code = File('$dir/${src['code']}').readAsStringSync();
        if (c['context'] == 'install') {
          expect(ManaBooks.isDocumentSource(code), expected['equals']);
          return;
        }
        final list = _json('$dir/${src['list']}');
        final sourceEntry = (list['sources']! as List).cast<Map<String, Object?>>().firstWhere((e) => e['id'] == src['id']);
        final entry = ManaBooks.novelEntry({'source': sourceEntry, 'repoUrl': src['repoUrl']}, scriptUrl: Uri.parse('https://example.test/code.mana'));
        final log = <String>[];
        Object? value;
        String? error;
        NovelJsContext? context;
        try {
          context = NovelJsContext.load(
            engines: engines,
            scripts: NovelScripts(
              prelude: scripts.novelPrelude,
              vendor: scripts.novelVendor,
              runtime: File('lib/sources/novel/resources/runtime.js').readAsStringSync(),
              shimBase: shims.need(SourceShim.shimBase),
              manaShim: shims.need(SourceShim.mana),
            ),
            source: ManaEnvelope.encode(entry: entry.manaEntry!, code: code),
            pluginId: entry.pluginId,
            transport: _NovelRoutes(spec, dir, log),
            storage: FileNovelPluginStorage.memory(),
          );
          switch (c['call']) {
            case 'load':
              value = {'ok': true};
            case 'describe':
              value = jsonDecode(context.describe());
            default:
              final reply = jsonDecode(await context.invoke(c['call']! as String, jsonEncode(c['args'] ?? const [])));
              if (reply is Map && reply['error'] != null) {
                error = jsonEncode(reply['error']);
              } else {
                value = reply;
              }
          }
        } catch (e) {
          error = '$e';
        } finally {
          context?.dispose();
        }
        final wanted = expected['error'] as Map?;
        if (wanted != null) {
          expect(error, isNotNull, reason: 'expected an error with "${wanted['contains']}"');
          expect(error, contains(wanted['contains']! as String));
        } else {
          expect(error, isNull);
          if (expected.containsKey('equals')) expect(value, expected['equals']);
        }
        if (expected['requests'] != null) expect(log, (expected['requests']! as List).cast<String>());
      });
    }
  });

  group('repository files', () {
    test('Paperback versioning.json: one entry per source, code next to it, entry for the shim', () {
      final json = _json('$_fixtures/paperback/v09/versioning.json');
      final index = ShimRepos.paperback(json, Uri.parse('https://example.test/paperback/0.9/stable/versioning.json'));
      expect(index.repository.toString(), 'https://example.test/paperback/0.9/stable/');
      final e = index.entries.single;
      expect(e.format, MediaRepoFormat.paperback);
      expect(e.isMangaShim, isTrue);
      expect(e.types, ['manga']);
      expect(e.lang, 'en');
      expect(e.scriptUrl.toString(), 'https://example.test/paperback/0.9/stable/ExampleExtension/index.js');
      final entry = jsonDecode(ShimRepos.loadEntry(e)) as Map;
      expect(entry['repoUrl'], 'https://example.test/paperback/0.9/stable');
      expect((entry['builtWith'] as Map)['types'], '1.0.0-alpha.95');
    });

    test('Mana and Suwatte lists: sources run, trackers say so, code paths are encoded', () {
      final mana = ShimRepos.mana(_json('$_fixtures/mana/sources.json'), Uri.parse('https://example.test/mana/sources.json'));
      expect(mana.entries.length, 2);
      expect(mana.entries.first.scriptUrl.toString(), 'https://example.test/mana/sources/Example%20Mana.mana');
      expect(mana.entries.first.unsupportedReason, isNull);
      expect(mana.entries.last.unsupportedReason, 'Mana trackers are not supported in Yorin yet');
      final suwatte = ShimRepos.suwatte(_json('$_fixtures/suwatte/runners.json'), Uri.parse('https://example.test/suwatte/runners.json'));
      expect(suwatte.entries.first.scriptUrl.toString(), 'https://example.test/suwatte/runners/example.stt');
      expect(suwatte.entries.last.isSupported, isFalse);
      expect(jsonDecode(ShimRepos.loadEntry(suwatte.entries.first))['listUrl'], 'https://example.test/suwatte/runners.json');
    });

    test('an IReader index: the bundle has a runtime, an APK-only entry needs the JVM host', () {
      final index = NovelRepoParser.parse(File('$_fixtures/ireader/index.min.json').readAsBytesSync(), Uri.parse('https://example.test/ireader/index.min.json'));
      expect(index.entries.map((e) => e.pluginId), ['example-novels', 'jvm-only']);
      expect(index.entries.first.runtimeUrl.toString(), 'https://example.test/ireader/js/runtime.js');
      expect(index.entries.last.unsupportedReason, contains('JVM host'));
    });
  });

  group('a Paperback source installed through the JS extension manager', () {
    late Directory directory;
    late JsExtensionManager manager;
    final stores = <int, JsPreferenceStore>{};
    final secrets = MemoryJsSecretStore();

    JsExtensionManager open() {
      final dir = '$_fixtures/paperback';
      final spec = _json('$dir/cases.json');
      return JsExtensionManager(
        directory: directory,
        shimScripts: scripts,
        repoTransport: _JsRoutes(spec, dir),
        environment: JsEnvironment(
          engines: engines,
          transport: _JsRoutes(spec, dir),
          preferences: (id) => stores.putIfAbsent(id, MemoryJsPreferenceStore.new),
          secrets: secrets,
          rateLimitsEnabled: false,
        ),
      );
    }

    setUp(() {
      directory = Directory.systemTemp.createTempSync('shim-js');
      stores.clear();
      secrets.values.clear();
    });
    tearDown(() async {
      await manager.dispose();
      directory.deleteSync(recursive: true);
    });

    test('installs as a manga source, lists, reloads and uninstalls', () async {
      manager = open();
      final dir = '$_fixtures/paperback/v09';
      final repo = _json('$dir/versioning.json');
      final installed = await manager.installShim(
        format: MangaShimFormat.paperback,
        id: 'ExampleExtension',
        entry: {
          'source': (repo['sources']! as List).first,
          'builtWith': repo['builtWith'],
          'repoUrl': 'https://example.test/paperback/0.9/stable',
        },
        code: File('$dir/index.js').readAsStringSync(),
        repository: 'https://example.test/paperback/0.9/stable/',
        versionName: '1.2.0',
      );
      expect(installed.info.pkg, 'shim.paperback.ExampleExtension');
      final source = installed.sources.single;
      expect(source.name, 'Example Paperback');
      expect(source.hasSettingsForm, isTrue);
      final page = await source.popular(1);
      expect(page.mangas, isNotEmpty);

      await manager.dispose();
      manager = open();
      await manager.load();
      expect(manager.state.broken, isEmpty);
      expect(manager.state.installed.keys, ['shim.paperback.ExampleExtension']);
      expect((await manager.state.sources.single.popular(1)).mangas, isNotEmpty);

      await manager.uninstall('shim.paperback.ExampleExtension');
      expect(manager.state.installed, isEmpty);
    });

    test('two shim sources in one engine keep their own globals', () async {
      manager = open();
      final dir = '$_fixtures/paperback/v09';
      final repo = _json('$dir/versioning.json');
      Future<void> install(String id) => manager.installShim(
            format: MangaShimFormat.paperback,
            id: id,
            entry: {'source': {...(repo['sources']! as List).first as Map, 'id': id}, 'builtWith': repo['builtWith'], 'repoUrl': 'https://example.test/paperback/0.9/stable'},
            code: File('$dir/index.js').readAsStringSync(),
            repository: 'https://example.test/paperback/0.9/stable/',
          );
      await install('One');
      await install('Two');
      expect(manager.state.installed.length, 2);
      for (final source in manager.state.sources) {
        expect((await source.popular(1)).mangas, isNotEmpty);
      }
    });

    test('an update installs over the old version and keeps its settings and secure state', () async {
      manager = open();
      final dir = '$_fixtures/paperback/v09';
      final repo = _json('$dir/versioning.json');
      Future<void> install(String version) => manager.installShim(
            format: MangaShimFormat.paperback,
            id: 'ExampleExtension',
            entry: {'source': (repo['sources']! as List).first, 'builtWith': repo['builtWith'], 'repoUrl': 'https://example.test/paperback/0.9/stable'},
            code: File('$dir/index.js').readAsStringSync(),
            repository: 'https://example.test/paperback/0.9/stable/',
            versionName: version,
          );
      const pkg = 'shim.paperback.ExampleExtension';
      await install('1.0.0');
      expect(manager.state.installed[pkg]!.info.versionName, '1.0.0');
      final store = stores[jsSourceId('shim:$pkg', 'all', 1)]!;
      store.set('shim.example', 'kept');
      secrets.set(pkg, 'shim.pbsecure.token', 'secret');

      await install('1.1.0');
      expect(manager.state.installed.length, 1);
      expect(manager.state.installed[pkg]!.info.versionName, '1.1.0');
      expect(store.get('shim.example'), 'kept');
      expect(secrets.get(pkg, 'shim.pbsecure.token'), 'secret');
      expect((await manager.state.sources.single.popular(1)).mangas, isNotEmpty);

      // The new version survives a restart, and uninstalling still clears the secure state.
      await manager.dispose();
      manager = open();
      await manager.load();
      expect(manager.state.installed[pkg]!.info.versionName, '1.1.0');
      await manager.uninstall(pkg);
      expect(secrets.get(pkg, 'shim.pbsecure.token'), isNull);
    });

    test('a shim source has an update when the repository lists a newer version', () {
      MediaRepoEntry entry(String version) {
        final first = ShimRepos
            .paperback(_json('$_fixtures/paperback/v09/versioning.json'), Uri.parse('https://example.test/paperback/0.9/stable/versioning.json'))
            .entries
            .first;
        return MediaRepoEntry.fromJson({...first.toJson(), 'version': version});
      }

      expect(shimHasUpdate(entry('1.10.0'), '1.9.0'), isTrue);
      expect(shimHasUpdate(entry('1.2.0'), '1.2.0'), isFalse);
      expect(shimHasUpdate(entry('1.0.0'), '1.2.0'), isFalse);
    });
  });
}

// Runs the JS extension conformance cases (`tests.json` next to each fixture extension) through the real host: the
// platform engine via flutter_js (JavaScriptCore on a macOS host, QuickJS on Android), the Dart HTML parser and
// selectors, and dio against a local shelf server that answers from `fixtures/`. The same cases Android's
// JsExtensionConformanceTest and the iOS ExtensionConformanceTests run.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/js/js_host_shim.dart';
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_manga_source.dart';
import 'package:yorin/sources/js/js_models.dart';
import 'package:yorin/sources/js/js_preferences.dart';
import 'package:yorin/sources/js/js_runtime.dart';

import 'js_test_support.dart';

void main() {
  final engines = FlutterJsEngines();
  final index = jsonDecode(File('${jsFixtures.path}/index.json').readAsStringSync()) as List<Object?>;
  final extensions = jsFixtures.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path));

  test('fixtures are present', () => expect(extensions, isNotEmpty));

  test('refuses a script built for a newer host API', () async {
    final script = 'var __extension = { default: { api: ${jsHostApiLevel + 1}, sources: [] } };';
    await expectLater(
      JsExtensionRuntime.load(script, 'future', _environment(engines, null)),
      throwsA(isA<JsUnsupportedApiException>()),
    );
  });

  test('loading a script evaluates to undefined, so QuickJS converts no extension object to Dart', () {
    final engine = engines.open();
    engine.register('probe', (_, _) => null);
    engine.evaluate(hostShim('probe'));
    final value = engine.evaluate(loadScript('probe', 'var __extension = { default: { api: 1, sources: [] } };'));
    expect(value, isNull);
    expect(engine.evaluate('__yorinHosts["probe"].extension.default.api'), '1');
    engine.evaluate('delete __yorinHosts["probe"];');
    engine.unregister('probe');
    engines.release(engine);
  });

  test('a script without __extension.default does not load', () async {
    await expectLater(
      JsExtensionRuntime.load('var x = 1;', 'empty', _environment(engines, null)),
      throwsA(isA<JsLoadException>()),
    );
  });

  for (final dir in extensions) {
    final pkg = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
    final spec = jsonDecode(File('${dir.path}/tests.json').readAsStringSync()) as Map<String, Object?>;
    final routes = [for (final r in spec['routes']! as List<Object?>) (r! as Map).cast<String, Object?>()];
    final script = File('${dir.path}/extension.js').readAsStringSync();

    group(pkg, () {
      late HttpServer server;
      late RedirectingTransport transport;

      setUp(() async {
        server = await serve((request) => _answer(request, routes, dir));
        transport = RedirectingTransport('manga.example.test', server);
      });
      tearDown(() => server.close(force: true));

      test('source IDs match index.json', () async {
        final entry = index.cast<Map<String, Object?>>().where((e) => e['pkg'] == pkg).firstOrNull;
        if (entry == null) return;
        final runtime = await JsExtensionRuntime.load(script, pkg, _environment(engines, transport));
        addTearDown(runtime.close);
        expect(
          runtime.sources.map((s) => s.id).toList(),
          [for (final s in entry['sources']! as List<Object?>) int.parse((s! as Map)['id'] as String)],
        );
      });

      for (final raw in spec['cases']! as List<Object?>) {
        final testCase = (raw! as Map).cast<String, Object?>();
        test(testCase['name'] ?? 'unnamed', () async {
          final runtime = await JsExtensionRuntime.load(script, pkg, _environment(engines, transport));
          addTearDown(runtime.close);
          final loaded = runtime.sources[(testCase['source'] as int?) ?? 0];
          final source = JsMangaSource(runtime, loaded, pkg: pkg);
          final args = (testCase['args'] as List<Object?>?) ?? const [];
          final Object? result;
          try {
            result = await _perform(testCase['call']! as String, args, source, runtime);
          } catch (e) {
            fail('${testCase['call']} failed: $e\nRequests made: ${transport.requested}');
          }
          final expectations = (testCase['expect']! as Map).cast<String, Object?>();
          final failures = [
            for (final path in expectations.keys.toList()..sort())
              ?_check(_resolve(result, path), path, expectations[path]),
          ];
          if (failures.isNotEmpty) fail(failures.join('\n'));
        });
      }
    });
  }
}

JsEnvironment _environment(JsEngines engines, JsHttpTransport? transport) {
  final stores = <int, JsPreferenceStore>{};
  return JsEnvironment(
    engines: engines,
    transport: transport ?? _NoTransport(),
    preferences: (id) => stores.putIfAbsent(id, MemoryJsPreferenceStore.new),
    rateLimitsEnabled: false,
    log: (level, message) {
      if (level != 'debug') printOnFailure('$level: $message');
    },
  );
}

class _NoTransport implements JsHttpTransport {
  @override
  Future<JsHttpResponse> send(JsHttpRequest request) => throw UnsupportedError('No HTTP in this test');
}

/// Answers from `fixtures/` by the original URL; a request with no fixture gets a 404 that names it.
Response _answer(Request request, List<Map<String, Object?>> routes, Directory dir) {
  final url = 'https://manga.example.test${request.requestedUri.path}'
      '${request.requestedUri.hasQuery ? '?${request.requestedUri.query}' : ''}';
  final route = routes.where((r) {
    final target = r['url']! as String;
    return r['match'] == 'prefix' ? url.startsWith(target) : url == target;
  }).firstOrNull;
  if (route == null) return Response.notFound('No fixture for $url');
  final file = route['file']! as String;
  return Response.ok(
    File('${dir.path}/$file').readAsBytesSync(),
    headers: {'content-type': file.endsWith('.json') ? 'application/json' : 'text/html; charset=utf-8'},
  );
}

Future<Object?> _perform(String call, List<Object?> args, JsMangaSource source, JsExtensionRuntime runtime) async {
  Map<String, Object?> arg0() => (args[0]! as Map).cast();
  SourceManga manga() => SourceManga(url: (arg0()['url'] as String?) ?? '', title: (arg0()['title'] as String?) ?? '');
  ReaderPage page() => ReaderPage.fromJson(arg0());
  Map<String, Object?> listing(MangasPage page) => {
        'mangas': [for (final m in page.mangas) jsMangaJson(m)],
        'hasNextPage': page.hasNextPage,
      };
  return switch (call) {
    'popular' => listing(await source.popular(args[0]! as int)),
    'latest' => listing(await source.latest(args[0]! as int)),
    'search' => listing(await source.search(args[1]! as String, args[0]! as int)),
    'details' => jsMangaJson(await source.details(manga())),
    'chapters' => [for (final c in await source.chapters(manga())) jsChapterJson(c)],
    'mangaUpdate' => await runtime.invoke(source.loaded.index, 'getMangaUpdate', [jsMangaJson(manga()), [], true, true]),
    'pages' => [
        for (final p in await source.pages(SourceChapter(url: arg0()['url']! as String, name: '${arg0()['name']}')))
          jsPageJson(p),
      ],
    'imageURL' => await source.imageUrl(page()),
    'imageTransform' => await runtime.invoke(source.loaded.index, 'getImageTransform', [jsPageJson(page()), args[1], args[2]]),
    _ => throw ArgumentError('Unknown call $call in tests.json'),
  };
}

// Expectations, as the iOS conformance tests check them.

String? _check(Object? actual, String path, Object? expected) {
  final label = path.isEmpty ? 'result' : path;
  if (expected is Map && expected.length == 1) {
    final MapEntry(:key, :value) = expected.entries.single;
    switch (key) {
      case 'contains':
        return actual is String && actual.contains('$value') ? null : '$label = $actual should contain $value';
      case 'gt':
        return actual is num && actual > (value as num) ? null : '$label = $actual should be > $value';
      case 'localDate':
        final date = DateTime.fromMillisecondsSinceEpoch((actual as num? ?? 0).toInt());
        final day = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';
        return day == value ? null : '$label is $day, expected $value';
    }
  }
  return actual != null && _same(actual, expected) ? null : '$label = $actual, expected $expected';
}

bool _same(Object? actual, Object? expected) => switch ((actual, expected)) {
      (null, null) => true,
      (num a, num e) => (a - e).abs() <= 1e-4 * (e.abs() > 1 ? e.abs() : 1),
      (List a, List e) => a.length == e.length && [for (var i = 0; i < a.length; i++) _same(a[i], e[i])].every((x) => x),
      (Map a, Map e) => a.keys.toSet().containsAll(e.keys) && e.keys.every((k) => _same(a[k], e[k])),
      _ => actual == expected,
    };

Object? _resolve(Object? value, String path) {
  if (path.isEmpty) return value;
  Object? current = value;
  for (final key in path.split('.')) {
    current = switch (current) {
      List() when key == 'length' => current.length,
      List() => int.tryParse(key) is int && int.parse(key) < current.length ? current[int.parse(key)] : null,
      Map() => current[key],
      _ => null,
    };
  }
  return current;
}

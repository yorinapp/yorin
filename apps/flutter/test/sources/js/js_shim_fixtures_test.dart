import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_preferences.dart';
import 'package:yorin/sources/js/js_runtime.dart';
import 'package:yorin/sources/js/js_shim_scripts.dart';
import 'package:yorin/sources/js/js_webview.dart';
import 'package:yorin/sources/media/source_shims.dart';
import 'package:yorin/sources/runtime/js_sandbox.dart';

/// The manga-context shim fixtures (contracts/fixtures/sources/{paperback,mana,suwatte,seanime}/cases.json), run in the
/// real JS extension runtime the way `contracts/source-shims/test/run.mjs` runs them: the same routes, `prefs`,
/// `before` calls, `equals`, `error.contains` and `requests`.
const _fixtures = '../../contracts/fixtures/sources';

Map<String, Object?> _json(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

/// Answers only from the case file's routes (anything else is a 404) and records `METHOD url [Header=value] [body=…]`.
class _RouteTransport implements JsHttpTransport {
  _RouteTransport(this.spec, this.dir, this.log);

  final Map<String, Object?> spec;
  final String dir;
  final List<String> log;

  @override
  Future<JsHttpResponse> send(JsHttpRequest request) async {
    final url = request.url.toString().split('#').first;
    final body = request.body == null ? '' : utf8.decode(request.body!);
    var line = '${request.method} $url';
    for (final name in ((spec['logHeaders'] as List?) ?? const []).cast<String>()) {
      final value = request.header(name);
      if (value != null) line += ' $name=$value';
    }
    if (body.isNotEmpty) line += ' body=$body';
    log.add(line);
    for (final route in ((spec['routes'] as List?) ?? const []).cast<Map<String, Object?>>()) {
      final target = route['url']! as String;
      final matches = route['match'] == 'prefix' ? url.startsWith(target) : url == target;
      if (!matches || (route['method'] != null && route['method'] != request.method)) continue;
      if (route['requestBody'] != null && route['requestBody'] != body) continue;
      final bytes = route['file'] != null
          ? File('$dir/${route['file']}').readAsBytesSync()
          : utf8.encode(route['body'] is String ? route['body']! as String : jsonEncode(route['body'] ?? ''));
      return JsHttpResponse(
        status: (route['status'] as int?) ?? 200,
        url: Uri.parse(url),
        headers: {for (final e in ((route['headers'] as Map?) ?? const {}).entries) '${e.key}'.toLowerCase(): '${e.value}'},
        bytes: bytes,
      );
    }
    return JsHttpResponse(status: 404, url: Uri.parse(url), headers: const {}, bytes: utf8.encode('not found'));
  }
}

/// A WebView that "loads" nothing: the poll script runs in a private scope until it answers (up to 20 polls).
class _FakeWebView implements JsWebViewRunner {
  _FakeWebView(this.engines, this.log);

  final JsEngines engines;
  final List<String> log;

  @override
  Future<JsWebViewResult> run(JsWebViewRequest request) async {
    log.add('WEBVIEW ${request.url}${request.html != null ? ' (html)' : ''}');
    final page = JsSandbox.open(engines, 'page', native: (_, _) => null);
    try {
      for (var tries = 0; tries <= 20; tries++) {
        final result = request.pollScript == null ? null : page.evaluate(request.pollScript!);
        if (result != null && result.isNotEmpty) {
          return JsWebViewResult(result: result, html: request.html ?? '', url: request.url);
        }
        await Future<void>.delayed(Duration.zero);
      }
      return JsWebViewResult(url: request.url, timedOut: true);
    } finally {
      page.close();
    }
  }
}

/// What the host hands the format's `load(entry, code)`, from the repository file the Add sheet read.
Map<String, Object?> _entry(String format, Map<String, Object?> src, String dir) {
  switch (format) {
    case 'paperback':
      final repo = _json('$dir/${src['versioning']}');
      return {
        'source': (repo['sources']! as List).cast<Map>().firstWhere((s) => s['id'] == src['id']),
        'builtWith': repo['builtWith'],
        'repoUrl': src['repoUrl'],
      };
    case 'mana':
      final repo = _json('$dir/${src['list']}');
      return {
        'source': (repo['sources']! as List).cast<Map>().firstWhere((s) => s['id'] == src['id']),
        'repoUrl': src['repoUrl'],
      };
    case 'suwatte':
      final list = _json('$dir/${src['list']}');
      return {
        'runner': (list['runners']! as List).cast<Map>().firstWhere((r) => r['id'] == src['id'], orElse: () => {}),
        'listUrl': src['repoUrl'],
      };
    default:
      return {
        'manifest': _json('$dir/${src['manifest']}'),
        'manifestUrl': src['manifestUrl'],
        if (src['transpiled'] == true) 'transpiled': true,
      };
  }
}

void main() {
  final engines = FlutterJsEngines();
  late JsShimScripts scripts;

  setUpAll(() {
    String read(String file) => File('lib/sources/novel/resources/$file').readAsStringSync();
    String shim(SourceShim s) => File(s.asset).readAsStringSync();
    scripts = JsShimScripts(
      shims: SourceShims(
        sora: shim(SourceShim.sora),
        hayase: shim(SourceShim.hayase),
        others: {for (final s in SourceShim.values) if (s != SourceShim.sora && s != SourceShim.hayase) s: shim(s)},
      ),
      novelPrelude: read('prelude.js'),
      novelVendor: read('vendor.js'),
    );
  });

  for (final format in MangaShimFormat.values) {
    group('${format.id} (contracts/fixtures/sources/${format.id}/cases.json)', () {
      final dir = '$_fixtures/${format.id}';
      final spec = _json('$dir/cases.json');
      final cases = [
        for (final c in (spec['cases']! as List).cast<Map<String, Object?>>())
          if ((c['context'] ?? 'manga') == 'manga') c,
      ];
      for (final c in cases) {
        test(c['name']! as String, () async {
          final src = (spec['sources']! as Map)[c['source']]! as Map<String, Object?>;
          final log = <String>[];
          final store = MemoryJsPreferenceStore();
          final secrets = MemoryJsSecretStore();
          for (final e in ((c['prefs'] as Map?) ?? const {}).entries) {
            final key = '${e.key}';
            if (isSecretShimKey(key)) {
              secrets.set('case', key, jsonEncode(e.value));
            } else {
              store.set(key, jsonEncode(e.value));
            }
          }
          final environment = JsEnvironment(
            engines: engines,
            transport: _RouteTransport(spec, dir, log),
            preferences: (_) => store,
            webView: _FakeWebView(engines, log),
            secrets: secrets,
            rateLimitsEnabled: false,
          );
          final expected = c['expect']! as Map<String, Object?>;
          Object? value;
          String? error;
          JsExtensionRuntime? runtime;
          try {
            final code = src['code'] == null ? '' : File('$dir/${src['code']}').readAsStringSync();
            runtime = await JsExtensionRuntime.load(
              scripts.compose(format, _entry(format.id, src, dir), code),
              'case',
              environment,
              shimScope: 'case',
              shimStore: store,
            );
            switch (c['call']) {
              case 'load':
                value = true;
              case 'describe':
                value = jsonDecode(runtime.describeJson(0));
              default:
                for (final pre in ((c['before'] as List?) ?? const []).cast<Map<String, Object?>>()) {
                  Object? failure;
                  try {
                    await runtime.invoke(0, pre['call']! as String, (pre['args'] as List?) ?? const []);
                  } catch (e) {
                    failure = e;
                  }
                  if (pre['expectError'] == true) {
                    expect(failure, isNotNull, reason: 'before ${pre['call']} should have failed');
                  } else if (failure != null) {
                    throw failure;
                  }
                }
                value = await runtime.invoke(0, c['call']! as String, (c['args'] as List?) ?? const []);
            }
          } catch (e) {
            error = '$e';
          } finally {
            runtime?.close();
          }
          final wanted = expected['error'] as Map?;
          if (wanted != null) {
            expect(error, isNotNull, reason: 'expected an error with "${wanted['contains']}"');
            expect(error, contains(wanted['contains']! as String));
          } else {
            expect(error, isNull);
            if (expected.containsKey('equals')) expect(value, expected['equals']);
          }
          if (expected['requests'] != null) expect(log, expected['requests']);
        });
      }
    });
  }
}

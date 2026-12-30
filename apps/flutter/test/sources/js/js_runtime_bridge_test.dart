// The host bridge with a fake engine: what Dart does for each `__yorinNative` call, independent of QuickJS or
// JavaScriptCore.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/js/js_http.dart';
import 'package:yorin/sources/js/js_manga_source.dart';
import 'package:yorin/sources/js/js_models.dart';
import 'package:yorin/sources/js/js_preferences.dart';
import 'package:yorin/sources/js/js_runtime.dart';
import 'package:yorin/sources/js/js_transport.dart';

/// Answers the loader's questions for one source and records everything else it is asked to evaluate.
class _FakeEngine implements JsEngine, JsEngines {
  _FakeEngine({this.api = jsHostApiLevel});

  final int api;

  /// Run while the loader evaluates `describe(0)`, as a source constructor that fetches would.
  void Function()? onDescribe;
  final evaluated = <String>[];
  Object? Function(String op, List<Object?> args)? native;
  var released = false;

  Object? call(String op, List<Object?> args) => native!(op, args);

  @override
  String? evaluate(String code, {String name = 'call.js'}) {
    evaluated.add(code);
    if (code.contains('.api : null')) return '$api';
    if (code.endsWith('.sources.length')) return '1';
    if (code.contains('.describe(0)')) {
      onDescribe?.call();
      return jsonEncode({
        'name': 'Fake',
        'lang': 'en',
        'baseUrl': 'https://fake.test',
        'supportsLatest': false,
        'client': {'userAgent': 'FakeUA', 'rateLimits': []},
      });
    }
    if (code.contains('.headers ||')) return '{"Referer":"https://fake.test/"}';
    if (code.contains('rateLimitFor')) return '0';
    if (code.contains('cookiesFor')) return '[["k","v"]]';
    return null;
  }

  @override
  void register(String token, Object? Function(String op, List<Object?> args) handler) => native = handler;

  @override
  void unregister(String token) => native = null;

  @override
  JsEngine open() => this;

  @override
  void release(JsEngine engine) => released = true;

  @override
  String? evaluateIsolated(String script) => 'isolated:$script';
}

class _RecordingTransport implements JsHttpTransport {
  _RecordingTransport(this.answer);
  final JsHttpResponse Function(JsHttpRequest) answer;
  final requests = <JsHttpRequest>[];

  @override
  Future<JsHttpResponse> send(JsHttpRequest request) async {
    requests.add(request);
    return answer(request);
  }
}

void main() {
  late _FakeEngine engine;
  late _RecordingTransport transport;
  late MemoryJsPreferenceStore preferences;
  late JsExtensionRuntime runtime;

  Future<JsExtensionRuntime> load({int api = jsHostApiLevel}) {
    engine = _FakeEngine(api: api);
    return JsExtensionRuntime.load(
      '/* script */',
      'en.fake',
      JsEnvironment(engines: engine, transport: transport, preferences: (_) => preferences),
    );
  }

  setUp(() async {
    preferences = MemoryJsPreferenceStore();
    transport = _RecordingTransport(
      (request) => JsHttpResponse(
        status: request.url.path == '/missing' ? 404 : 200,
        url: request.url,
        headers: {'content-type': 'text/plain'},
        bytes: utf8.encode('hello'),
      ),
    );
    runtime = await load();
  });

  test('loads the described source with Mihon\'s generated ID and the script headers', () {
    final source = runtime.sources.single;
    expect(source.info.name, 'Fake');
    expect(source.id, jsSourceId('Fake', 'en', 1));
    expect(source.headers, {'Referer': 'https://fake.test/'});
    expect(source.info.userAgent, 'FakeUA');
  });

  test('refuses a newer host API and releases the engine', () async {
    await expectLater(load(api: jsHostApiLevel + 1), throwsA(isA<JsUnsupportedApiException>()));
    expect(engine.released, isTrue);
  });

  test('http runs off the engine and delivers the response to the waiting callback', () async {
    engine.call('http', [7, jsonEncode({'source': 0, 'url': 'https://fake.test/a', 'fetch': 'document'})]);
    await pumpEventQueue();
    expect(transport.requests.single.header('User-Agent'), 'FakeUA');
    expect(transport.requests.single.header('Sec-Fetch-Mode'), 'navigate');
    final delivery = engine.evaluated.lastWhere((c) => c.contains('.deliver(7,'));
    expect(delivery, contains('null, "{\\"status\\":200'));
    expect(delivery, contains('hello'));
  });

  test('an unwanted status is delivered as an error worded like iOS', () async {
    engine.call('http', [8, jsonEncode({'source': 0, 'url': 'https://fake.test/missing'})]);
    await pumpEventQueue();
    expect(engine.evaluated.last, contains('.deliver(8, "HTTP 404 from fake.test", null)'));
  });

  test('an invalid request throws back into the script synchronously', () {
    expect(() => engine.call('http', [9, jsonEncode({'source': 3, 'url': 'https://fake.test/'})]), throwsArgumentError);
  });

  test('a request a source starts while it is being described waits for the sources, then runs', () async {
    final early = _FakeEngine();
    early.onDescribe = () => early.call('http', [3, jsonEncode({'source': 0, 'url': 'https://fake.test/genres'})]);
    final loaded = await JsExtensionRuntime.load(
      '/* script */',
      'en.early',
      JsEnvironment(engines: early, transport: transport, preferences: (_) => preferences),
    );
    await pumpEventQueue();
    expect(loaded.sources, hasLength(1));
    expect(transport.requests.map((r) => r.url.path), contains('/genres'));
    final delivery = early.evaluated.lastWhere((c) => c.contains('.deliver(3,'));
    expect(delivery, contains('null, "{\\"status\\":200'));
  });

  test('invoke completes with the script result and maps a rethrown status back', () async {
    final call = runtime.invoke(0, 'getPopularManga', [1]);
    final invocation = engine.evaluated.last;
    expect(invocation, contains('.invoke(1, 0, "getPopularManga", "[1]")'));
    engine.call('complete', [1, null, '{"mangas":[],"hasNextPage":false}']);
    expect(await call, {'mangas': [], 'hasNextPage': false});

    engine.call('http', [10, jsonEncode({'source': 0, 'url': 'https://fake.test/missing'})]);
    await pumpEventQueue();
    final failing = runtime.invoke(0, 'getPopularManga', [2]);
    engine.call('complete', [2, 'Fake getPopularManga failed: HTTP 404 from fake.test', null]);
    await expectLater(failing, throwsA(isA<JsHttpStatusException>().having((e) => e.code, 'code', 404)));

    final scriptError = runtime.invoke(0, 'getPopularManga', [3]);
    engine.call('complete', [3, 'boom', null]);
    await expectLater(scriptError, throwsA(isA<JsScriptException>()));
  });

  test('HTML handles live while a call runs and are freed after it', () async {
    final call = runtime.invoke(0, 'x', const []);
    final root = engine.call('parseHtml', ['<p class="a">Hi</p>', 'https://fake.test/']) as int;
    final p = engine.call('html', ['selectFirst', root, 'p.a', null]) as int;
    expect(engine.call('html', ['text', p, null]), 'Hi');
    engine.call('complete', [1, null, 'null']);
    await call;
    expect(() => engine.call('html', ['text', p, null]), throwsStateError);
  });

  test('preferences, hashing, base64 and isolated evaluate', () {
    engine.call('prefSet', [0, 'flag', 'true']);
    engine.call('prefSet', [0, 'langs', '["en","de"]']);
    expect(preferences.get('flag'), true);
    expect(engine.call('prefGet', [0, 'langs']), '["en","de"]');
    engine.call('prefSet', [0, 'flag', 'null']);
    expect(engine.call('prefGet', [0, 'flag']), isNull);
    expect(engine.call('md5', ['abc']), md5.convert(utf8.encode('abc')).toString());
    expect(engine.call('sha256', ['abc']), sha256.convert(utf8.encode('abc')).toString());
    expect(engine.call('base64Encode', ['héllo']), base64.encode(utf8.encode('héllo')));
    expect(engine.call('base64Decode', [base64.encode(utf8.encode('héllo'))]), 'héllo');
    // As Java's MIME decoder on Android: characters outside the alphabet are skipped, a lone char is invalid.
    expect(engine.call('base64Decode', ['%%%']), '');
    expect(engine.call('base64Decode', ['Y']), isNull);
    expect(engine.call('base64Decode', ['/w==']), isNull); // not UTF-8
    expect(engine.call('evaluate', ['1+1']), 'isolated:1+1');
    expect(() => engine.call('nope', const []), throwsArgumentError);
  });

  test('webview runs are refused until the app has one', () async {
    engine.call('webview', [11, '{}']);
    await pumpEventQueue();
    expect(engine.evaluated.last, contains('.deliver(11, "This app has no WebView'));
  });

  test('rate-limit rules and cookie rules are read from the script', () {
    expect(runtime.rateLimitRule(0, 'https://fake.test/x'), 0);
    expect(runtime.cookies(0, 'https://fake.test/x'), [('k', 'v')]);
  });

  test('image requests carry browser image metadata, the cookie rules and the stored cookies', () async {
    final dio = DioJsTransport()..cookies.saveFromResponse(Uri.parse('https://fake.test/'), ['session=s1']);
    final images = _FakeEngine();
    final loaded = await JsExtensionRuntime.load(
      '/* script */',
      'en.fake',
      JsEnvironment(engines: images, transport: dio, preferences: (_) => preferences),
    );
    final source = JsMangaSource(loaded, loaded.sources.single, pkg: 'en.fake');
    final pending = source.imageRequest(const ReaderPage(index: 0, url: '/p'));
    images.call('complete', [
      1,
      null,
      jsonEncode({'url': 'https://fake.test/i.png', 'headers': {'Referer': 'https://fake.test/'}}),
    ]);
    final request = await pending;
    expect(request.url, 'https://fake.test/i.png');
    expect(request.headers['Cookie'], 'session=s1; k=v');
    expect(request.headers['Referer'], 'https://fake.test/');
    expect(request.headers['Sec-Fetch-Dest'], 'image');
    expect(request.headers['User-Agent'], 'FakeUA');
    loaded.close();
  });

  test('close fails pending calls and unregisters', () async {
    final pending = runtime.invoke(0, 'slow', const []);
    runtime.close();
    await expectLater(pending, throwsStateError);
    expect(engine.native, isNull);
    expect(engine.released, isTrue);
  });
}

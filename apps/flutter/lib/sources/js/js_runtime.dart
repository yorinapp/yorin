import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'html/html_handles.dart';
import 'js_engine.dart';
import 'js_host_shim.dart';
import 'js_http.dart';
import 'js_models.dart';
import 'js_preferences.dart';
import 'js_webview.dart';
import 'network_guard.dart';
import '../../l10n/l10n.dart';

/// What the host needs from the app. Tests pass a transport that answers from fixtures and in-memory settings.
class JsEnvironment {
  JsEnvironment({
    required this.engines,
    required this.transport,
    required this.preferences,
    this.acceptLanguage = 'en-US,en;q=0.9',
    this.userAgent = defaultUserAgent,
    this.rateLimitsEnabled = true,
    this.log = _noLog,
    this.webView,
    this.secrets,
    this.solveCloudflare,
  });

  final JsEngines engines;
  final JsHttpTransport transport;
  final JsPreferenceStore Function(int sourceId) preferences;
  final String acceptLanguage;

  /// Used when neither the request nor the source sets one.
  final String userAgent;
  final bool rateLimitsEnabled;
  final void Function(String level, String message) log;

  /// Runs `__host.webview` pages; without one the call fails in words ("This app has no WebView for extensions.").
  final JsWebViewRunner? webView;

  /// Secret state of the shim formats (the keychain prefixes); without one it goes to the preference file.
  final JsSecretStore? secrets;

  /// The visible Cloudflare step of a shim source: opens the page, lets the user pass the check, returns the cookies.
  final JsCloudflareSolver? solveCloudflare;

  /// Native Android's (`NetworkPreferences.defaultUserAgent`, which its JS sources' OkHttp client sends).
  static const defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36';

  static void _noLog(String level, String message) {}
}

/// A script's own error, with the message it gave.
class JsScriptException implements Exception {
  const JsScriptException(this.message);
  final String message;

  @override
  String toString() => message;
}

class JsLoadException implements Exception {
  const JsLoadException(this.message);
  final String message;

  @override
  String toString() => message;
}

class JsUnsupportedApiException implements Exception {
  const JsUnsupportedApiException(this.required);
  final int required;

  @override
  String toString() => currentL10n().coreExtensionHostApi(required, jsHostApiLevel);
}

/// One source of a loaded extension.
class JsLoadedSource {
  JsLoadedSource({
    required this.index,
    required this.info,
    required this.id,
    required this.rateLimiters,
    required this.headers,
    required this.preferences,
  });

  final int index;
  final JsSourceInfo info;
  final int id;
  final List<JsRateLimiter> rateLimiters;
  Map<String, String> headers;
  final JsPreferenceStore preferences;
}

/// One loaded extension script and the engine scope it runs in: the Dart twin of the iOS `ExtensionContext` and
/// Android's `JsExtensionRuntime`. The bundle defines `__extension.default` (`api`, `sources`, `describe`, `invoke`,
/// `rateLimitFor`, `cookiesFor`); every evaluation is short, and nothing waits on the network inside the engine.
class JsExtensionRuntime {
  JsExtensionRuntime._(this.name, this.environment, this._engine, this._shimScope, this._shimStore) : _token = '$name#${_nextToken++}';

  static var _nextToken = 0;

  final String name;
  final JsEnvironment environment;
  final JsEngine _engine;
  final String _token;

  /// A shim extension's scope for secret state, and its preference store (source 0's, known before the script has
  /// described itself, since a shim reads its state while it loads).
  final String? _shimScope;
  final JsPreferenceStore? _shimStore;
  final _timers = <int, Timer>{};
  final _handles = HtmlHandles();
  final _calls = <int, Completer<String>>{};
  final _failures = _RecentFailures();
  var _nextCall = 1;
  var _closed = false;

  /// True while [_start] describes the sources: a script may start requests from a source's constructor (Kagane
  /// loads its filters there) before [sources] is set, so those wait in [_heldHttp] until it is.
  var _loading = true;
  final _heldHttp = <(int, String)>[];

  List<JsLoadedSource> sources = const [];

  /// Evaluates [script] and reads its sources; throws [JsLoadException] or [JsUnsupportedApiException].
  ///
  /// A shim extension ([shimScope] given) keeps its state in [shimStore] and its secrets under [shimScope].
  static Future<JsExtensionRuntime> load(
    String script,
    String name,
    JsEnvironment environment, {
    String? shimScope,
    JsPreferenceStore? shimStore,
  }) async {
    final engine = environment.engines.open();
    final runtime = JsExtensionRuntime._(name, environment, engine, shimScope, shimStore);
    try {
      runtime._start(script);
    } catch (_) {
      runtime.close();
      rethrow;
    }
    return runtime;
  }

  String get _self => '__yorinHosts[${jsonEncode(_token)}]';

  void _start(String script) {
    _engine.register(_token, _native);
    _engine.evaluate(hostShim(_token), name: 'host.js');
    try {
      _engine.evaluate(loadScript(_token, script), name: '$name.js');
    } on JsEngineException catch (e) {
      throw JsLoadException(e.message);
    }
    final api = _engine.evaluate('(function (e) { return e && e.default ? e.default.api : null; })($_self.extension)');
    final level = int.tryParse(api ?? '');
    if (level == null) throw const JsLoadException('The script does not define __extension.default');
    if (level > jsHostApiLevel) throw JsUnsupportedApiException(level);
    final count = int.parse(_engine.evaluate('$_self.extension.default.sources.length')!);
    final described = <JsLoadedSource>[];
    for (var index = 0; index < count; index++) {
      final JsSourceInfo info;
      try {
        info = JsSourceInfo.fromJson(jsonDecode(_string('$_self.extension.default.describe($index)')) as Map<String, Object?>);
      } catch (e) {
        throw JsLoadException('Source $index has an invalid description: $e');
      }
      final int id;
      try {
        id = info.sourceId;
      } on FormatException catch (e) {
        throw JsLoadException(e.message);
      }
      described.add(JsLoadedSource(
        index: index,
        info: info,
        id: id,
        rateLimiters: environment.rateLimitsEnabled
            ? [
                for (final limit in info.rateLimits)
                  JsRateLimiter(
                    permits: limit.permits,
                    period: Duration(milliseconds: limit.periodMs),
                    interval: Duration(milliseconds: limit.intervalMs),
                  ),
              ]
            : const [],
        headers: const {},
        preferences: _shimStore ?? environment.preferences(id),
      ));
    }
    sources = described;
    _loading = false;
    final held = [..._heldHttp];
    _heldHttp.clear();
    for (final (id, payload) in held) {
      try {
        _startHttp(id, payload);
      } catch (e) {
        _respondLater(id, () async => throw e);
      }
    }
    // Headers may read settings, which need the sources in place.
    for (final source in described) {
      final json = _string('JSON.stringify($_self.extension.default.sources[${source.index}].headers || {})');
      source.headers = {
        for (final MapEntry(:key, :value) in (jsonDecode(json) as Map).entries) '$key': '$value',
      };
    }
  }

  String _string(String code) =>
      _engine.evaluate(code) ?? (throw JsLoadException('$code did not return a string'));

  /// The script's own `describe(index)` text (a shim source's description, with its `shim`, `settingsForm`, …).
  String describeJson(int index) => _string('$_self.extension.default.describe($index)');

  /// Calls [method] on source [index] with [arguments] and returns the decoded JSON result.
  Future<Object?> invoke(int index, String method, List<Object?> arguments) async {
    if (_closed) throw StateError('$name was unloaded');
    final id = _nextCall++;
    final completer = _calls[id] = Completer<String>();
    try {
      try {
        _engine.evaluate(
          '$_self.invoke($id, $index, ${jsonEncode(method)}, ${jsonEncode(jsonEncode(arguments))})',
        );
      } on JsEngineException catch (e) {
        _complete(id, e.message, null);
      }
      final String json;
      try {
        json = await completer.future;
      } on JsScriptException catch (e) {
        throw _failures.original(e.message) ?? e;
      }
      return jsonDecode(json);
    } finally {
      _calls.remove(id);
      // Handles only live while a call runs; scripts don't keep parsed pages between calls.
      if (_calls.isEmpty) _handles.clear();
    }
  }

  /// Index of the rate-limit rule the script applies to [url], or null.
  int? rateLimitRule(int index, String url) {
    final value = _engine.evaluate('$_self.extension.default.rateLimitFor($index, ${jsonEncode(url)})');
    return value == null ? null : double.tryParse(value)?.toInt();
  }

  /// Cookies the script's cookie rules add to a request for [url].
  List<(String, String)> cookies(int index, String url) {
    final json = _engine.evaluate('$_self.extension.default.cookiesFor($index, ${jsonEncode(url)})') ?? '[]';
    return [
      for (final pair in jsonDecode(json) as List<Object?>)
        if (pair is List && pair.length == 2) ('${pair[0]}', '${pair[1]}'),
    ];
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final call in _calls.values) {
      if (!call.isCompleted) call.completeError(StateError('$name was unloaded'));
    }
    _calls.clear();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _handles.clear();
    _engine.unregister(_token);
    try {
      _engine.evaluate('delete __yorinHosts[${jsonEncode(_token)}];');
    } on JsEngineException {
      // The engine may be gone already.
    }
    environment.engines.release(_engine);
  }

  void _complete(int id, String? error, String? result) {
    final completer = _calls[id];
    if (completer == null || completer.isCompleted) return;
    if (error != null) {
      completer.completeError(JsScriptException(error));
    } else {
      completer.complete(result ?? 'null');
    }
  }

  // Host API: what `__yorinNative(token, op, args)` reaches.

  Object? _native(String op, List<Object?> args) {
    String s(int i) => args[i] is String ? args[i]! as String : '${args[i]}';
    int i(int index) => (args[index]! as num).toInt();
    switch (op) {
      case 'http':
        _startHttp(i(0), s(1));
      case 'webview':
        _startWebView(i(0), s(1));
      case 'setTimer':
        _addTimer(i(0), (args[1] as num?)?.toDouble() ?? 0);
      case 'clearTimer':
        _timers.remove(i(0))?.cancel();
      case 'complete':
        _complete(i(0), args[1] as String?, args[2] as String?);
      case 'parseHtml':
        return _handles.parse(s(0), s(1));
      case 'html':
        return _handles.call(s(0), i(1), args[2] as String?);
      case 'prefGet':
        final scope = _shimScope;
        if (scope != null && isSecretShimKey(s(1)) && environment.secrets != null) {
          final secret = environment.secrets!.get(scope, s(1));
          return secret == null ? null : jsonEncode(secret);
        }
        return preferenceToJson((_shimStore ?? _source(i(0))?.preferences)?.get(s(1)));
      case 'prefSet':
        final scope = _shimScope;
        if (scope != null && isSecretShimKey(s(1)) && environment.secrets != null) {
          final value = preferenceFromJson(s(2));
          environment.secrets!.set(scope, s(1), value is String ? value : null);
        } else {
          (_shimStore ?? _source(i(0))?.preferences)?.set(s(1), preferenceFromJson(s(2)));
        }
      case 'evaluate':
        return environment.engines.evaluateIsolated(s(0));
      case 'md5':
        return md5.convert(utf8.encode(s(0))).toString();
      case 'sha256':
        return sha256.convert(utf8.encode(s(0))).toString();
      case 'base64Encode':
        return base64.encode(utf8.encode(s(0)));
      case 'base64Decode':
        return _base64Decode(s(0));
      case 'log':
        environment.log(s(0), '[$name] ${s(1)}');
      default:
        throw ArgumentError('Unknown host function $op');
    }
    return null;
  }

  void _addTimer(int id, double ms) {
    _timers.remove(id)?.cancel();
    final delay = ms.isFinite && ms > 0 ? ms : 0;
    _timers[id] = Timer(Duration(microseconds: (delay * 1000).round()), () {
      if (_closed || _timers.remove(id) == null) return;
      try {
        _engine.evaluate('$_self.fire($id)');
      } on JsEngineException catch (e) {
        environment.log('error', '[$name] ${e.message}');
      }
    });
  }

  void _startWebView(int id, String payloadJson) {
    _respondLater(id, () async {
      final runner = environment.webView ?? (throw StateError('This app has no WebView for extensions.'));
      final request = JsWebViewRequest.fromJson(jsonDecode(payloadJson) as Map<String, Object?>);
      return (await runner.run(request)).toJson();
    });
  }

  JsLoadedSource? _source(int index) => index >= 0 && index < sources.length ? sources[index] : null;

  void _startHttp(int id, String payloadJson) {
    final payload = JsHttpPayload.fromJson(jsonDecode(payloadJson) as Map<String, Object?>);
    if (_loading && _source(payload.source) == null) {
      _heldHttp.add((id, payloadJson));
      return;
    }
    final source = _source(payload.source) ?? (throw ArgumentError('Unknown source ${payload.source}'));
    final request = buildJsRequest(
      payload,
      site: Uri.tryParse(source.info.baseUrl),
      acceptLanguage: environment.acceptLanguage,
      userAgent: source.info.userAgent ?? environment.userAgent,
    );
    final limiter = payload.rateLimit == null || payload.rateLimit! >= source.rateLimiters.length
        ? null
        : source.rateLimiters[payload.rateLimit!];
    _respondLater(id, () async {
      await limiter?.acquire();
      final response = await environment.transport.send(request);
      if (!response.isSuccessful) {
        environment.log('warn', '[${source.info.name}] ${request.method} ${request.url} -> ${response.status} (${response.url})');
      }
      if (payload.ensureSuccess && !response.isSuccessful) throw JsHttpStatusException(response.status, response.url);
      return jsonEncode({
        'status': response.status,
        'url': response.url.toString(),
        'headers': response.headers,
        'body': payload.responseType == 'base64' ? base64.encode(response.bytes) : response.text,
      });
    });
  }

  /// Runs [work] off the engine, then hands its result or error to the callback waiting in the shim.
  void _respondLater(int id, Future<String> Function() work) {
    () async {
      String? error;
      String? result;
      try {
        result = await work();
      } catch (e) {
        error = _failures.record(e);
      }
      if (_closed) return;
      try {
        _engine.evaluate('$_self.deliver($id, ${jsonEncode(error)}, ${jsonEncode(result)})');
      } on JsEngineException catch (e) {
        environment.log('error', '[$name] ${e.message}');
      }
    }();
  }

  static String? _base64Decode(String text) {
    try {
      return utf8.decode(decodeBase64Lenient(text));
    } on FormatException {
      return null;
    }
  }
}

/// Errors handed to scripts that the app wants back as themselves when a script rethrows them (an HTTP status, a
/// refused address), matched by message as both apps do.
class _RecentFailures {
  final _entries = ListQueue<(String, Object)>();

  String record(Object error) {
    final message = switch (error) {
      JsHttpStatusException() || NetworkRefused() => error.toString(),
      _ => error.toString().replaceFirst(RegExp(r'^(Exception|Bad state|Invalid argument\(s\)): '), ''),
    };
    if (error is JsHttpStatusException || error is NetworkRefused) {
      _entries
        ..removeWhere((entry) => entry.$1 == message)
        ..addLast((message, error));
      if (_entries.length > 8) _entries.removeFirst();
    }
    return message;
  }

  Object? original(String text) {
    for (final (message, error) in _entries.toList().reversed) {
      if (text.contains(message)) return error;
    }
    return null;
  }
}

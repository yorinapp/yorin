import 'dart:convert';
import 'dart:io';

import 'package:flutter_js/flutter_js.dart';
import 'package:flutter_js/javascriptcore/jscore_runtime.dart';

/// A JavaScript engine the JS host drives. Several extensions may share one engine (see [JsEngines]), so every
/// extension installs itself under its own token and scripts reach Dart through `__yorinNative(token, op, args)`.
abstract interface class JsEngine {
  /// Evaluates [code] and returns its result as text (null for `null`/`undefined`); throws [JsEngineException].
  /// Promise jobs the evaluation queued have run when it returns.
  String? evaluate(String code, {String name = 'call.js'});

  /// Routes `__yorinNative(token, op, args)` to [handler], which returns a JSON-encodable value or throws.
  void register(String token, Object? Function(String op, List<Object?> args) handler);
  void unregister(String token);
}

class JsEngineException implements Exception {
  const JsEngineException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Hands out engines: one per extension where the engine allows it (QuickJS), else one shared engine.
abstract interface class JsEngines {
  JsEngine open();
  void release(JsEngine engine);

  /// Evaluates a site's script apart from any extension (upstream's `QuickJs.create().use { }`): the result as text.
  String? evaluateIsolated(String script);
}

/// The installed shim every engine gets: one native entry point that turns `{e}` answers into JS errors.
const _nativeShim = '''
var __yorinHosts = {};
var __yorinNative = function (token, op, args) {
  var answer = JSON.parse(sendMessage("yorin", JSON.stringify([token, op, args])));
  if (answer.e !== undefined) throw new Error(answer.e);
  return answer.v;
};
''';

/// [JsEngine] on `flutter_js`: QuickJS on Android, Windows and Linux; JavaScriptCore on iOS and macOS (the engine the
/// iOS app uses).
class FlutterJsEngine implements JsEngine {
  FlutterJsEngine(this.runtime) {
    runtime.onMessage('yorin', _dispatch);
    final installed = runtime.evaluate(_nativeShim);
    if (installed.isError) throw JsEngineException(installed.stringResult);
  }

  final JavascriptRuntime runtime;
  final _handlers = <String, Object? Function(String, List<Object?>)>{};

  /// Never throws into the engine: JavaScriptCore's bridge can't carry a Dart exception.
  String _dispatch(dynamic message) {
    try {
      final [token as String, op as String, args as List<Object?>] = message as List<Object?>;
      final handler = _handlers[token] ?? (throw StateError('This extension was unloaded'));
      return jsonEncode({'v': handler(op, args)});
    } catch (e) {
      return jsonEncode({'e': e is Exception || e is Error ? _describe(e) : '$e'});
    }
  }

  static String _describe(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  @override
  String? evaluate(String code, {String name = 'call.js'}) {
    final result = runtime.evaluate(code, sourceUrl: name);
    if (runtime is QuickJsRuntime2) runtime.executePendingJob();
    if (result.isError) throw JsEngineException(_errorText(result.stringResult));
    final raw = result.rawResult;
    if (runtime is QuickJsRuntime2) return raw?.toString();
    final text = result.stringResult;
    return text == 'null' || text == 'undefined' ? null : text;
  }

  static String _errorText(String text) => text.replaceFirst(RegExp(r'^ERROR: '), '').trim();

  @override
  void register(String token, Object? Function(String op, List<Object?> args) handler) => _handlers[token] = handler;

  @override
  void unregister(String token) => _handlers.remove(token);

  void dispose() => runtime.dispose();
}

/// The platform's engines. JavaScriptCore through `flutter_js` routes every runtime's native calls to the runtime
/// created last (a static callback), so on iOS and macOS all extensions share one engine; QuickJS gives each
/// extension its own.
class FlutterJsEngines implements JsEngines {
  FlutterJsEngines({bool? shared}) : _shared = shared ?? (Platform.isIOS || Platform.isMacOS);

  final bool _shared;
  FlutterJsEngine? _sharedEngine;

  static JavascriptRuntime _newRuntime() =>
      Platform.isIOS || Platform.isMacOS ? JavascriptCoreRuntime() : QuickJsRuntime2();

  @override
  JsEngine open() {
    if (_shared) return _sharedEngine ??= FlutterJsEngine(_newRuntime());
    return FlutterJsEngine(_newRuntime());
  }

  @override
  void release(JsEngine engine) {
    if (!_shared && engine is FlutterJsEngine) engine.dispose();
  }

  @override
  String? evaluateIsolated(String script) {
    final code = '(function () { var v = eval(${jsonEncode(script)});'
        ' return v === undefined || v === null ? null : String(v); })()';
    if (_shared) {
      // A function scope in the shared engine: the site's `var`s stay local to this run.
      return (open() as FlutterJsEngine).evaluate(code, name: 'isolated.js');
    }
    final engine = FlutterJsEngine(_newRuntime());
    try {
      return engine.evaluate(code, name: 'isolated.js');
    } finally {
      engine.dispose();
    }
  }
}

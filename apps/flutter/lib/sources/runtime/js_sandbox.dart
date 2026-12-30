import 'dart:convert';

import '../js/js_engine.dart';

/// A private global scope for one script runtime (a media source, a novel plugin) inside a [JsEngine].
///
/// The iOS app gives every media source and novel plugin its own JavaScriptCore context. `flutter_js` routes the
/// native callback of every JavaScriptCore runtime to the one created last, so on iOS and macOS all scripts share one
/// engine ([FlutterJsEngines] hands out the shared one there). Media and novel scripts set globals (`fetch`,
/// `setTimeout`, Zangetsu's plain `search` function, `__mediaRuntime`), so each gets a sandbox object that stands in
/// for the global object:
///
/// - scripts run inside `with (sandbox)`, so free names resolve to the sandbox first and fall back to the engine's
///   built-ins (`JSON`, `Promise`, `Math`);
/// - `globalThis`, `self`, `window`, `global` and a top-level `this` are the sandbox;
/// - `Function(...)` / `new Function(...)` build functions in the sandbox scope too (the novel runtime evaluates
///   plugins that way);
/// - top-level declarations a later script looks up on the global object are copied onto the sandbox ([run]'s
///   `exports`).
///
/// On QuickJS every runtime gets its own engine anyway; the sandbox costs nothing there and keeps one code path.
/// Native calls arrive through the engine's `__yorinNative(token, op, args)` and go to [native].
class JsSandbox {
  JsSandbox._(this._engines, this._engine, this.name) : token = 'sandbox:$name#${_next++}';

  static var _next = 0;

  final JsEngines _engines;
  final JsEngine _engine;
  final String name;
  final String token;
  var _closed = false;

  /// Opens a sandbox on an engine from [engines]; [native] answers `__native(op, ...args)` calls from scripts.
  static JsSandbox open(
    JsEngines engines,
    String name, {
    required Object? Function(String op, List<Object?> args) native,
  }) {
    final engine = engines.open();
    final sandbox = JsSandbox._(engines, engine, name);
    engine.register(sandbox.token, native);
    try {
      engine.evaluate(_setup(sandbox.token), name: 'sandbox.js');
    } catch (_) {
      sandbox.close();
      rethrow;
    }
    return sandbox;
  }

  /// A self-contained script that builds a private global like [open] does, inside whatever function scope it is
  /// evaluated in (the JS extension loader's), runs [scripts] in order in it and leaves `__extension` (the sandbox's)
  /// as a local `var` for the loader. [globals] are sandbox globals given as JS expressions (`__host`). Several
  /// extensions share one JavaScriptCore engine on iOS, so shims that set globals (`Application`, `__vendor`,
  /// `__extension`) and run downloaded code through `Function` must not touch the engine's own.
  static String inline(List<({String file, String script, List<String> exports})> scripts, {Map<String, String> globals = const {}}) {
    final out = StringBuffer(
      'var __yfS = {}; __yfS.globalThis = __yfS; __yfS.self = __yfS; __yfS.window = __yfS; __yfS.global = __yfS;\n'
      'var __yfRealFunction = Function;\n'
      'with (__yfS) { __yfS.Function = function () {'
      ' var __yfParts = Array.prototype.slice.call(arguments);'
      ' var __yfBody = __yfParts.length ? String(__yfParts.pop()) : "";'
      ' return eval("(function (" + __yfParts.join(",") + ") {\\n" + __yfBody + "\\n})"); }; }\n'
      '__yfS.Function.prototype = __yfRealFunction.prototype;\n',
    );
    for (final MapEntry(:key, :value) in globals.entries) {
      out.write('__yfS[${jsonEncode(key)}] = $value;\n');
    }
    for (final s in scripts) {
      final copy = s.exports.isEmpty
          ? ''
          : ';return {${[for (final name in s.exports) '${jsonEncode(name)}: typeof $name === "undefined" ? undefined : $name'].join(', ')}};';
      out.write(
        '(function () { var __yx; with (__yfS) { __yx = (function () {\n${s.script}\n$copy\n}).call(__yfS); }'
        ' if (__yx) for (var __yk in __yx) if (__yx[__yk] !== undefined) __yfS[__yk] = __yx[__yk]; })();\n',
      );
    }
    out.write('var __extension = __yfS.__extension === undefined ? null : __yfS.__extension;\n');
    return out.toString();
  }

  bool get isClosed => _closed;

  /// The JS expression for the sandbox object.
  String get self => '__yorinSandboxes[${jsonEncode(token)}]';

  /// Runs [script] in the sandbox, then copies the top-level names in [exports] that it defined onto the sandbox.
  /// Throws [JsEngineException] with the script's error.
  void run(String script, {String file = 'script.js', List<String> exports = const []}) {
    _check();
    final copy = exports.isEmpty
        ? ''
        : ';return {${[
            for (final name in exports) '${jsonEncode(name)}: typeof $name === "undefined" ? undefined : $name',
          ].join(', ')}};';
    _engine.evaluate(
      '(function () { var __ys = $self; var __yx; with (__ys) { __yx = (function () {\n'
      '$script\n'
      '$copy\n'
      '}).call(__ys); }'
      ' if (__yx) for (var __yk in __yx) if (__yx[__yk] !== undefined) __ys[__yk] = __yx[__yk]; })();\nvoid 0;',
      name: file,
    );
  }

  /// Evaluates [expression] in the sandbox and returns it as text (`String(value)`), or null for null/undefined.
  String? evaluate(String expression) {
    _check();
    return _engine.evaluate(
      '(function () { var __ys = $self; with (__ys) { return (function () {'
      ' var __yv = ($expression); return __yv === undefined || __yv === null ? null : String(__yv);'
      ' }).call(__ys); } })()',
    );
  }

  /// Evaluates a statement for its effects (delivering a callback, firing a timer).
  void execute(String statement) {
    _check();
    _engine.evaluate('(function () { var __ys = $self; with (__ys) { (function () { $statement\n}).call(__ys); } })();'
        '\nvoid 0;');
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _engine.unregister(token);
    try {
      _engine.evaluate('delete __yorinSandboxes[${jsonEncode(token)}]; void 0;');
    } on JsEngineException {
      // The engine may be gone already.
    }
    _engines.release(_engine);
  }

  void _check() {
    if (_closed) throw StateError('$name was unloaded');
  }

  /// The sandbox object, its global aliases, its native entry point and its `Function` constructor. The `Function`
  /// replacement is defined lexically inside `with (sandbox)`, so its direct `eval` sees the sandbox scope.
  static String _setup(String token) => '''
if (typeof __yorinSandboxes === "undefined") { var __yorinSandboxes = {}; }
(function (__yfToken) {
  var __yfRealFunction = Function;
  var __yfS = {};
  __yfS.globalThis = __yfS;
  __yfS.self = __yfS;
  __yfS.window = __yfS;
  __yfS.global = __yfS;
  __yfS.__native = function (op) {
    return __yorinNative(__yfToken, op, Array.prototype.slice.call(arguments, 1));
  };
  __yorinSandboxes[__yfToken] = __yfS;
  with (__yfS) {
    __yfS.Function = function () {
      var __yfParts = Array.prototype.slice.call(arguments);
      var __yfBody = __yfParts.length ? String(__yfParts.pop()) : "";
      return eval("(function (" + __yfParts.join(",") + ") {\\n" + __yfBody + "\\n})");
    };
  }
  __yfS.Function.prototype = __yfRealFunction.prototype;
})(${jsonEncode(token)});
void 0;
''';
}

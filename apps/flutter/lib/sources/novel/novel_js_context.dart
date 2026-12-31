import 'dart:async';
import 'dart:convert';

import '../js/js_engine.dart';
import '../runtime/js_sandbox.dart';
import 'ireader_source.dart';
import 'mana_source.dart';
import 'novel_models.dart';
import 'novel_storage.dart';
import 'novel_transport.dart';

/// The three runtime scripts (`shared/novel-runtime/dist/`) a plugin scope loads before the plugin.
class NovelScripts {
  const NovelScripts({
    required this.prelude,
    required this.vendor,
    required this.runtime,
    this.ireaderShim,
    this.shimBase,
    this.manaShim,
  });
  final String? ireaderShim;

  /// `shim-base.js` and `mana-shim.js`, which a Mana book source loads after the runtime.
  final String? shimBase;
  final String? manaShim;
  final String prelude;
  final String vendor;
  final String runtime;
}

/// One plugin's script scope: `__novelHost`, then `prelude.js`, `vendor.js`, `runtime.js`, then the plugin
/// (MangaKit `NovelJSContext`). The scope is a [JsSandbox]: plugins never share globals. HTTP runs in Dart and calls
/// the runtime's callback when it ends; timers are Dart [Timer]s that call `__fireTimer(id)`.
class NovelJsContext {
  NovelJsContext._(this.pluginId, this._transport, this._storage, this._log);

  final String pluginId;
  final NovelHttpTransport _transport;
  final NovelPluginStorage _storage;
  final void Function(String level, String message) _log;
  late final JsSandbox _sandbox;
  final _timers = <int, Timer>{};
  final _calls = <int, Completer<String>>{};
  var _nextCall = 1;
  var _disposed = false;

  /// Where the running `resolveBookFile` call's `reportProgress` updates go; null outside such a call.
  void Function(NovelResolveProgress progress)? _progressSink;

  /// Creates the scope and runs the load sequence; [source] is the compiled plugin bundle. Throws
  /// [NovelRuntimeException].
  static NovelJsContext load({
    required JsEngines engines,
    required NovelScripts scripts,
    required String source,
    required String pluginId,
    required NovelHttpTransport transport,
    required NovelPluginStorage storage,
    void Function(String level, String message)? log,
  }) {
    final context = NovelJsContext._(pluginId, transport, storage, log ?? (_, _) {});
    context._sandbox = JsSandbox.open(engines, 'novel.$pluginId', native: context._native);
    try {
      context._run(_bridge, 'novel-host.js');
      context._run(scripts.prelude, 'prelude.js');
      context._run(scripts.vendor, 'vendor.js', exports: const ['__vendor', '__vendorExports']);
      context._run(scripts.runtime, 'runtime.js');
      final String reply;
      if (IReaderEnvelope.isEnvelope(source)) {
        // An IReader JS source (contracts/source-shims/README.md, "IReader JS"): its shared runtime and bundle run in
        // this scope, then the shim finds `initSource` and `SourceBridge` and loads the LNReader plugin it makes. The
        // shim evaluates its code as a global script, which would leave the names on the engine's own global object,
        // so the host runs them here (the scope copies their top-level names) and hands the shim empty code.
        final shim = scripts.ireaderShim ?? (throw const NovelRuntimeException(NovelFailure.load, 'The IReader shim is not bundled'));
        final envelope = IReaderEnvelope.decode(source);
        context._run(shim, 'ireader-shim.js');
        if (envelope.runtime.isNotEmpty) {
          context._run(envelope.runtime, 'ireader-runtime.js', exports: IReaderEnvelope.topLevelNames(envelope.runtime));
        }
        context._run(envelope.code, 'ireader-source.js', exports: IReaderEnvelope.topLevelNames(envelope.code));
        reply = context._call('__ireaderShim.load(${jsonEncode(envelope.entry)}, "", "")');
      } else if (ManaEnvelope.isEnvelope(source)) {
        // A Mana book source (contracts/source-shims/README.md, "Mana"): the shim loads it into the runtime as a plugin.
        final base = scripts.shimBase;
        final shim = scripts.manaShim;
        if (base == null || shim == null) {
          throw const NovelRuntimeException(NovelFailure.load, 'The Mana shim is not bundled');
        }
        final envelope = ManaEnvelope.decode(source);
        context._run(base, 'shim-base.js');
        context._run(shim, 'mana-shim.js');
        reply = context._call('__manaShim.loadNovel(${jsonEncode(envelope.entry)}, ${jsonEncode(envelope.code)})');
      } else {
        reply = context._call('__novelRuntime.load(${jsonEncode(source)}, ${jsonEncode(pluginId)})');
      }
      final error = errorIn(reply);
      if (error != null) {
        throw error.failure == NovelFailure.plugin || error.failure == NovelFailure.missingModule
            ? error
            : NovelRuntimeException(NovelFailure.load, error.message);
      }
    } catch (_) {
      context.dispose();
      rethrow;
    }
    return context;
  }

  void _run(String script, String file, {List<String> exports = const []}) {
    try {
      _sandbox.run(script, file: file, exports: exports);
    } on JsEngineException catch (e) {
      throw NovelRuntimeException(NovelFailure.load, '$file: ${e.message}');
    }
  }

  String _call(String expression) {
    try {
      return _sandbox.evaluate(expression) ?? '';
    } on JsEngineException catch (e) {
      throw NovelRuntimeException(NovelFailure.load, e.message);
    }
  }

  /// `describe()` as JSON text.
  String describe() => _call('__novelRuntime.describe()');

  /// `__novelRuntime.invoke(method, argsJSON, cb)`: the callback's JSON text. [progress] receives the updates of a
  /// `resolveBookFile` call only; when [cancel] completes first the call ends with [NovelCallCancelled], and for
  /// `resolveBookFile` the runtime's `cancel()` stops its timers and ignores its late answers.
  Future<String> invoke(
    String method,
    String argumentsJson, {
    void Function(NovelResolveProgress progress)? progress,
    Future<void>? cancel,
  }) {
    if (_disposed) return Future.error(const NovelRuntimeException(NovelFailure.load, 'the plugin was unloaded'));
    final resolves = method == 'resolveBookFile';
    final id = _nextCall++;
    final completer = _calls[id] = Completer<String>();
    cancel?.then((_) {
      final waiting = _calls.remove(id);
      if (waiting == null || waiting.isCompleted) return;
      waiting.completeError(const NovelCallCancelled());
      if (resolves && !_disposed) {
        _progressSink = null;
        _deliver('__novelRuntime.cancel();');
      }
    });
    _progressSink = resolves ? progress : null;
    try {
      _sandbox.execute(
        '__novelRuntime.invoke(${jsonEncode(method)}, ${jsonEncode(argumentsJson)}, function (result) {'
        ' __native("complete", $id, ${resolves ? 'true' : 'false'}, result === undefined || result === null ? null : String(result)); });',
      );
    } on JsEngineException catch (e) {
      _calls.remove(id);
      if (resolves) _progressSink = null;
      if (!completer.isCompleted) completer.completeError(NovelRuntimeException(NovelFailure.plugin, e.message));
    }
    return completer.future;
  }

  /// Stops timers and in-flight calls; later callbacks are dropped.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    for (final call in _calls.values) {
      if (!call.isCompleted) call.completeError(const NovelRuntimeException(NovelFailure.load, 'the plugin was unloaded'));
    }
    _calls.clear();
    _sandbox.close();
  }

  /// A top-level `error` in a reply.
  static NovelRuntimeException? errorIn(String reply) {
    Object? decoded;
    try {
      decoded = jsonDecode(reply);
    } on FormatException {
      return null;
    }
    final error = decoded is Map ? decoded['error'] : null;
    if (error is! Map) return null;
    return NovelRuntimeException.fromKind(
      (error['kind'] as String?) ?? 'plugin',
      (error['message'] as String?) ?? 'Unknown error',
      url: error['url'] as String?,
    );
  }

  // The bridge: what `__native(op, ...)` reaches.

  Object? _native(String op, List<Object?> args) {
    int i(int index) => (args[index] as num?)?.toInt() ?? 0;
    String s(int index) => args[index] is String ? args[index]! as String : '${args[index]}';
    switch (op) {
      case 'http':
        _startHttp(i(0), s(1));
      case 'setTimer':
        _addTimer(i(0), (args[1] as num?)?.toDouble() ?? 0);
      case 'clearTimer':
        _timers.remove(i(0))?.cancel();
      case 'storageGet':
        return _storage.get(s(0), plugin: pluginId);
      case 'storageSet':
        _storage.set(s(0), s(1), plugin: pluginId);
      case 'storageKeys':
        return _storage.keys(plugin: pluginId);
      case 'storageClear':
        _storage.clear(plugin: pluginId);
      case 'log':
        _log(s(0), '[novel.$pluginId] ${s(1)}');
      case 'progress':
        final sink = _progressSink;
        if (sink != null) {
          try {
            final update = NovelResolveProgress.fromJson(jsonDecode(s(0)));
            if (update != null) sink(update);
          } on FormatException {
            // Not an update: ignored.
          }
        }
      case 'complete':
        final completer = _calls.remove(i(0));
        if (args[1] == true) _progressSink = null;
        if (completer != null && !completer.isCompleted) completer.complete((args[2] as String?) ?? 'null');
      default:
        throw ArgumentError('Unknown host function $op');
    }
    return null;
  }

  /// One-shot; re-using an id re-arms it. When it fires, the global `__fireTimer(id)` runs.
  void _addTimer(int id, double ms) {
    _timers.remove(id)?.cancel();
    final delay = ms.isFinite && ms > 0 ? ms : 0;
    _timers[id] = Timer(Duration(microseconds: (delay * 1000).round()), () {
      if (_disposed || _timers.remove(id) == null) return;
      _deliver('__fireTimer($id);');
    });
  }

  void _startHttp(int id, String json) {
    final request = NovelHttpRequest.fromJson(json);
    if (request == null) {
      scheduleMicrotask(() => _deliver('__yorinNovel.deliver($id, ${jsonEncode(_errorReply('Invalid HTTP request'))});'));
      return;
    }
    () async {
      String reply;
      try {
        reply = (await _transport.send(request)).toReplyJson(request.encoding);
      } catch (e) {
        reply = _errorReply(e.toString().replaceFirst(RegExp(r'^(Exception|Bad state): '), ''));
      }
      _deliver('__yorinNovel.deliver($id, ${jsonEncode(reply)});');
    }();
  }

  static String _errorReply(String message) => jsonEncode({'error': message});

  void _deliver(String statement) {
    if (_disposed) return;
    try {
      _sandbox.execute(statement);
    } on JsEngineException catch (e) {
      _log('error', '[novel.$pluginId] ${e.message}');
    }
  }

  /// `__novelHost` (shared/novel-runtime/README.md) on the sandbox's `__native`.
  static const _bridge = '''
(function () {
  var callbacks = {};
  var nextRequest = 1;
  globalThis.__novelHost = {
    http: function (json, callback) {
      var id = nextRequest++;
      callbacks[id] = callback;
      try {
        __native("http", id, String(json));
      } catch (e) {
        delete callbacks[id];
        callback(JSON.stringify({ error: String(e && e.message ? e.message : e) }));
      }
    },
    setTimer: function (id, ms) { __native("setTimer", Number(id) || 0, Number(ms) || 0); },
    clearTimer: function (id) { __native("clearTimer", Number(id) || 0); },
    storageGet: function (key) { return __native("storageGet", String(key)); },
    storageSet: function (key, json) { __native("storageSet", String(key), String(json)); },
    storageKeys: function () { return __native("storageKeys"); },
    storageClear: function () { __native("storageClear"); },
    log: function (level, message) { __native("log", String(level), String(message)); },
    progress: function (json) { __native("progress", String(json)); }
  };
  globalThis.__yorinNovel = {
    deliver: function (id, reply) {
      var callback = callbacks[id];
      delete callbacks[id];
      if (callback) callback(reply);
    }
  };
})();
''';
}

/// The calling screen went away: the plugin's late answer is dropped.
class NovelCallCancelled implements Exception {
  const NovelCallCancelled();

  @override
  String toString() => 'cancelled';
}

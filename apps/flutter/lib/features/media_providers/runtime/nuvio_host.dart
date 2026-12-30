import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import '../../../sources/js/js_engine.dart';
import '../../../sources/media/media_transport.dart';
import '../../../sources/runtime/js_sandbox.dart';
import '../core/nuvio_manifest.dart';
import '../core/nuvio_streams.dart';
import '../core/skystream.dart';
import 'nuvio_bridge.dart';
import 'nuvio_scripts.dart';
import 'skystream_plugin.dart';
import '../../../l10n/l10n.dart';

/// The sandbox limits for Nuvio-format providers (`docs/NUVIO_PLUGINS.md`, "Sandbox and limits").
class NuvioLimits {
  const NuvioLimits({
    this.providerTimeout = const Duration(seconds: 30),
    this.overallTimeout = const Duration(seconds: 31),
    this.maxRequests = 50,
    this.requestTimeoutMs = 10000,
    this.maxResponseBytes = 8 * 1024 * 1024,
    this.maxDocuments = 64,
    this.concurrency = 6,
  });

  /// One provider run, from loading the script to the answer.
  final Duration providerTimeout;

  /// Every provider of one stream list together.
  final Duration overallTimeout;

  /// `fetch` calls per run.
  final int maxRequests;

  /// One request (also never longer than the run has left).
  final int requestTimeoutMs;

  /// Response bodies larger than this fail the fetch.
  final int maxResponseBytes;

  /// HTML documents (`cheerio.load`) per run.
  final int maxDocuments;

  /// Providers running at once.
  final int concurrency;
}

/// Why a provider has no streams.
sealed class NuvioRunError implements Exception {
  const NuvioRunError();

  String get description;

  @override
  String toString() => description;
}

/// The provider threw or rejected: its message.
class NuvioScriptError extends NuvioRunError {
  const NuvioScriptError(this.message);
  final String message;
  @override
  String get description => message;
}

class NuvioLoadError extends NuvioRunError {
  const NuvioLoadError(this.why);
  final String why;
  @override
  String get description => currentL10n().mediaProviderNotStarted(why);
}

class NuvioTimeoutError extends NuvioRunError {
  const NuvioTimeoutError(this.seconds);
  final int seconds;
  @override
  String get description => currentL10n().mediaProviderTookLonger(seconds);
}

class NuvioCancelledError extends NuvioRunError {
  const NuvioCancelledError();
  @override
  String get description => currentL10n().mediaProviderStopped;
}

class NuvioInvalidResult extends NuvioRunError {
  const NuvioInvalidResult(this.why);
  final String why;
  @override
  String get description => currentL10n().mediaProviderUnexpected(why);
}

/// A provider ready to run: its key (`plugin:<manifest URL>#<id>`, also `SCRAPER_ID`), its name and code.
class NuvioProvider {
  const NuvioProvider({required this.id, required this.name, required this.code, this.wantsSeries = false});

  /// A provider from its manifest entry and stored script: a Nuvio script as it is, a SkyStream `plugin.js` behind
  /// the adapter.
  factory NuvioProvider.fromEntry({
    required String id,
    required NuvioProviderEntry entry,
    required String script,
    required String skyAdapter,
  }) {
    final sky = entry.skystreamJson;
    final code = sky == null ? script : SkyStreamPlugin.compose(adapter: skyAdapter, manifestJson: sky, pluginJs: script);
    return NuvioProvider(id: id, name: entry.name, code: code, wantsSeries: entry.wantsSeries);
  }

  final String id;
  final String name;
  final String code;

  /// Its manifest lists `series`: episodes are asked for as `"series"`.
  final bool wantsSeries;
}

/// Globals a provider gets besides the prelude's: the user's TMDB key when they saved one (`TMDB_API_KEY`), its
/// settings (`SCRAPER_SETTINGS`), and for SkyStream providers the title to search for (`YORIN_TITLE`).
class NuvioRunGlobals {
  const NuvioRunGlobals({this.tmdbApiKey, this.settings = const {}, this.title});

  final String? tmdbApiKey;
  final Map<String, Object?> settings;

  /// Set only for SkyStream providers.
  final SkyStreamTitle? title;

  NuvioRunGlobals withTitle(SkyStreamTitle? value) => NuvioRunGlobals(tmdbApiKey: tmdbApiKey, settings: settings, title: value);

  Map<String, Object?> values(String providerId) {
    final map = <String, Object?>{'SCRAPER_ID': providerId, 'SCRAPER_SETTINGS': settings};
    final key = tmdbApiKey?.trim();
    if (key != null && key.isNotEmpty) map['TMDB_API_KEY'] = key;
    final t = title;
    if (t != null && t.isUsable) map['YORIN_TITLE'] = t.toJson();
    return map;
  }
}

/// A run's answer: the streams, or why there are none.
sealed class NuvioRunResult {
  const NuvioRunResult();

  List<NuvioStream> get streamsOrEmpty => const [];
  NuvioRunError? get error => null;
  bool get isSuccess => this is NuvioRunOk;
}

class NuvioRunOk extends NuvioRunResult {
  const NuvioRunOk(this.streams);
  final List<NuvioStream> streams;
  @override
  List<NuvioStream> get streamsOrEmpty => streams;
}

class NuvioRunFailed extends NuvioRunResult {
  const NuvioRunFailed(this.failure);
  final NuvioRunError failure;
  @override
  NuvioRunError? get error => failure;
}

/// One provider's outcome in [NuvioHost.runAll].
class NuvioOutcome {
  const NuvioOutcome(this.providerId, this.result);
  final String providerId;
  final NuvioRunResult result;
}

/// Runs Nuvio-format providers: one fresh sandbox per run with the shared prelude (`nuvio-prelude.js`, the desktop's
/// byte for byte), crypto-js 4.2.0 and the provider as a CommonJS module, then `getStreams(tmdbId, mediaType, season,
/// episode)`. Requests go through the transport only (the app's guarded client).
///
/// Unlike iOS's JavaScriptCore watchdog, flutter_js cannot interrupt endless *synchronous* code; the run's deadline
/// still answers `timeout` and drops the late answer, and the sandbox is closed so no timer or request outlives it.
class NuvioHost {
  NuvioHost({required this.engines, required this.scripts, required this.transport, this.log});

  final JsEngines engines;
  final NuvioScripts scripts;
  final MediaHttpTransport transport;
  final void Function(String level, String message)? log;

  /// Runs one provider: its streams (normalised, at most 100), or why there are none. [cancel] stops the run early.
  Future<NuvioRunResult> run(
    NuvioProvider provider,
    NuvioStreamRequest request, {
    NuvioRunGlobals globals = const NuvioRunGlobals(),
    NuvioLimits limits = const NuvioLimits(),
    Duration? timeout,
    Future<void>? cancel,
  }) async {
    final run = _NuvioRun(
      host: this,
      provider: provider,
      request: request,
      globals: globals.values(provider.id),
      limits: limits,
      timeout: timeout ?? limits.providerTimeout,
    );
    cancel?.then((_) => run.stop(const NuvioCancelledError()));
    final answer = await run.start();
    return switch (answer) {
      _Failure(:final error) => NuvioRunFailed(error),
      _Json(:final json) => () {
        try {
          return NuvioRunOk(NuvioStreams.normalizeJson(json));
        } on NuvioStreamsError {
          return const NuvioRunFailed(NuvioInvalidResult('not a list of streams'));
        }
      }(),
    };
  }

  /// Runs every provider in parallel (at most [NuvioLimits.concurrency] at once) under [NuvioLimits.overallTimeout];
  /// a provider still running at the deadline is stopped and answers `timeout`. Outcomes keep the input order.
  Future<List<NuvioOutcome>> runAll(
    List<(NuvioProvider, NuvioRunGlobals)> providers,
    NuvioStreamRequest request, {
    NuvioLimits limits = const NuvioLimits(),
  }) async {
    final deadline = DateTime.now().add(limits.overallTimeout);
    final overallSeconds = limits.overallTimeout.inSeconds;
    final outcomes = List<NuvioOutcome?>.filled(providers.length, null);
    var next = 0;

    Future<void> worker() async {
      while (next < providers.length) {
        final index = next++;
        final (provider, globals) = providers[index];
        final left = deadline.difference(DateTime.now());
        if (left <= Duration.zero) {
          outcomes[index] = NuvioOutcome(provider.id, NuvioRunFailed(NuvioTimeoutError(overallSeconds)));
          continue;
        }
        final result = await run(
          provider,
          request,
          globals: globals,
          limits: limits,
          timeout: left < limits.providerTimeout ? left : limits.providerTimeout,
        );
        outcomes[index] = NuvioOutcome(provider.id, result);
      }
    }

    await Future.wait([for (var i = 0; i < math.max(1, math.min(limits.concurrency, providers.length)); i++) worker()]);
    return [
      for (var i = 0; i < providers.length; i++)
        outcomes[i] ?? NuvioOutcome(providers[i].$1.id, const NuvioRunFailed(NuvioCancelledError())),
    ];
  }
}

sealed class _Answer {
  const _Answer();
}

class _Json extends _Answer {
  const _Json(this.json);
  final String json;
}

class _Failure extends _Answer {
  const _Failure(this.error);
  final NuvioRunError error;
}

/// One provider run: its own sandbox, timers, requests and HTML documents. Nothing is kept after the answer.
class _NuvioRun {
  _NuvioRun({
    required this.host,
    required this.provider,
    required this.request,
    required this.globals,
    required this.limits,
    required this.timeout,
  }) : documents = NuvioDocuments(limit: limits.maxDocuments),
       _deadline = DateTime.now().add(timeout);

  final NuvioHost host;
  final NuvioProvider provider;
  final NuvioStreamRequest request;
  final Map<String, Object?> globals;
  final NuvioLimits limits;
  final Duration timeout;
  final NuvioDocuments documents;
  final DateTime _deadline;

  final _completer = Completer<_Answer>();
  JsSandbox? _sandbox;
  Timer? _deadlineTimer;
  final _timers = <int, Timer>{};
  var _requestCount = 0;
  var _disposed = false;

  NuvioRunError get _timeoutError => NuvioTimeoutError(math.max(1, (timeout.inMilliseconds + 999) ~/ 1000));

  bool get _expired => !DateTime.now().isBefore(_deadline);

  Future<_Answer> start() {
    _deadlineTimer = Timer(timeout, () => stop(_timeoutError));
    scheduleMicrotask(_load);
    return _completer.future;
  }

  /// Answers [error] unless the run already answered, and stops what is left.
  void stop(NuvioRunError error) => _finish(_Failure(error));

  void _finish(_Answer answer) {
    if (_completer.isCompleted) return;
    _completer.complete(answer);
    _deadlineTimer?.cancel();
    scheduleMicrotask(_dispose);
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    documents.clear();
    final sandbox = _sandbox;
    _sandbox = null;
    if (sandbox != null && !sandbox.isClosed) sandbox.close();
  }

  void _log(String level, String message) {
    final line = message.length > 2000 ? message.substring(0, 2000) : message;
    host.log?.call(level, '[plugin.${provider.id}] $line');
  }

  // MARK: Loading

  void _load() {
    if (_completer.isCompleted) return;
    if (host.scripts.prelude.isEmpty || host.scripts.cryptoJs.isEmpty) {
      _finish(const _Failure(NuvioLoadError('the app\'s plugin scripts are missing (nuvio-prelude.js, crypto-js.js)')));
      return;
    }
    final JsSandbox sandbox;
    try {
      sandbox = JsSandbox.open(host.engines, 'plugin.${provider.name}', native: _native);
    } catch (e) {
      _finish(_Failure(NuvioLoadError('the script engine could not start: $e')));
      return;
    }
    _sandbox = sandbox;
    try {
      sandbox.execute(_bridge);
      sandbox.execute(
        'globalThis.__nuvioConfig = JSON.parse(${jsonEncode(jsonEncode({'providerId': provider.id, 'globals': globals}))});',
      );
      if (!_step(() => sandbox.run(host.scripts.prelude, file: 'nuvio-prelude.js'), (m) => NuvioLoadError('prelude: $m'))) {
        return;
      }
      if (sandbox.evaluate('typeof __nuvio') != 'object') {
        _finish(_Failure(_expired ? _timeoutError : const NuvioLoadError('the prelude did not load (no __nuvio after it ran)')));
        return;
      }
      if (!_step(() => sandbox.run(host.scripts.cryptoJs, file: 'crypto-js.js'), (m) => NuvioLoadError('crypto-js: $m'))) {
        return;
      }
      // The provider runs as a CommonJS module; a provider that declares a global `getStreams` works too.
      final wrapped =
          'globalThis.__nuvioFactory = (function (module, exports, require, __filename, __dirname) {\n${provider.code}\n;'
          "if (typeof getStreams === 'function' && !module.exports.getStreams && !exports.getStreams) "
          '{ module.exports.getStreams = getStreams; }\n});';
      if (!_step(() => sandbox.execute(wrapped), NuvioScriptError.new)) return;
      if (!_step(() => sandbox.execute('__nuvio.load(__nuvioFactory); delete globalThis.__nuvioFactory;'), NuvioScriptError.new)) {
        return;
      }
      final mediaType = request.mediaType == NuvioMediaType.tv && provider.wantsSeries ? 'series' : request.mediaType.rawValue;
      _step(
        () => sandbox.execute(
          '__nuvio.run(${jsonEncode(request.tmdbId)}, ${jsonEncode(mediaType)}, ${jsonEncode(request.season)}, '
          '${jsonEncode(request.episode)}, function (error, result) { __nuvioHost.done(error, result); });',
        ),
        NuvioScriptError.new,
      );
    } catch (e) {
      _finish(_Failure(NuvioLoadError('$e')));
    }
  }

  bool _step(void Function() action, NuvioRunError Function(String) error) {
    try {
      action();
      return true;
    } on JsEngineException catch (e) {
      _finish(_Failure(_expired ? _timeoutError : error(e.message)));
      return false;
    }
  }

  // MARK: The bridge (`__native`, hidden again by the prelude)

  /// What `__native(op, ...)` reaches: the prelude's `N` object calls these through the wrappers below.
  Object? _native(String op, List<Object?> args) {
    int i(int index) => (args[index]! as num).toInt();
    try {
      switch (op) {
        case 'fetch':
          _startFetch(i(0), '${args[1]}');
          return null;
        case 'setTimer':
          _addTimer(i(0), (args[1] as num?)?.toDouble() ?? 0);
          return null;
        case 'clearTimer':
          _timers.remove(i(0))?.cancel();
          return null;
        case 'log':
          _log('${args[0]}', '${args[1]}');
          return null;
        case 'randomBytes':
          final count = args[0] is num && (args[0]! as num).isFinite ? math.min(math.max(0, i(0)), 65536) : 0;
          final random = math.Random.secure();
          return [for (var n = 0; n < count; n++) random.nextInt(256)];
        case 'btoa':
          return NuvioBase64.btoa('${args[0]}');
        case 'atob':
          return NuvioBase64.atob('${args[0]}');
        case 'parseUrl':
          return NuvioUrl.parse('${args[0]}', base: args[1] as String?);
        case 'done':
          _done(args[0] as String?, args[1] as String?);
          return null;
        default:
          if (NuvioDocuments.ops.contains(op)) return documents.call(op, args);
          throw ArgumentError('Unknown host function $op');
      }
    } on FormatException catch (e) {
      throw Exception(e.message);
    }
  }

  void _done(String? error, String? result) {
    if (error != null) {
      _finish(_Failure(NuvioScriptError(error)));
    } else {
      _finish(_Json(result ?? '[]'));
    }
  }

  void _addTimer(int id, double ms) {
    final delay = ms.isFinite ? math.min(math.max(0, ms), 3600000) : 0;
    _timers.remove(id)?.cancel();
    _timers[id] = Timer(Duration(microseconds: (delay * 1000).round()), () {
      if (_completer.isCompleted || _timers.remove(id) == null) return;
      _deliver('__nuvioHost.fire($id);');
    });
  }

  void _startFetch(int id, String json) {
    _requestCount++;
    if (_requestCount > limits.maxRequests) throw Exception('fetch refused: more than ${limits.maxRequests} requests');
    final Map<String, Object?> object;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, Object?> || decoded['url'] is! String) throw const FormatException();
      object = decoded;
    } catch (_) {
      scheduleMicrotask(() => _reply(id, 'Invalid request', null));
      return;
    }
    final headers = <String, String>{};
    final pairs = object['headers'];
    if (pairs is List) {
      for (final pair in pairs) {
        if (pair is List && pair.length == 2 && pair[0] is String && pair[1] is String) {
          headers[pair[0] as String] = pair[1] as String;
        }
      }
    }
    final left = math.max(1, _deadline.difference(DateTime.now()).inMilliseconds);
    final askedValue = object['timeoutMs'];
    final asked = askedValue is num && askedValue >= 1 ? askedValue.toInt() : limits.requestTimeoutMs;
    final timeoutMs = math.max(1, math.min(asked, math.min(limits.requestTimeoutMs, left)));
    final MediaHttpRequest request;
    try {
      request = MediaHttpRequest(
        url: object['url']! as String,
        method: ((object['method'] as String?) ?? 'GET').toUpperCase(),
        headers: headers,
        body: object['body'] as String?,
        timeoutMs: timeoutMs,
        followRedirects: (object['followRedirects'] as bool?) ?? true,
        sourceId: provider.id,
      );
    } catch (e) {
      scheduleMicrotask(() => _reply(id, 'Invalid request', null));
      return;
    }
    () async {
      String? failure;
      String? reply;
      try {
        final exchange = await host.transport.send(request).timeout(Duration(milliseconds: timeoutMs));
        if (exchange.body.length > limits.maxResponseBytes) {
          failure = 'response larger than ${limits.maxResponseBytes ~/ (1024 * 1024)} MB';
        } else {
          reply = _responseJson(exchange);
        }
      } on TimeoutException {
        failure = 'timed out after $timeoutMs ms';
      } catch (e) {
        failure = mediaBridgeMessage(e);
      }
      _reply(id, failure, reply);
    }();
  }

  void _reply(int id, String? error, String? json) {
    _deliver('__nuvioHost.deliver($id, ${jsonEncode(error)}, ${jsonEncode(json)});');
  }

  static String _responseJson(MediaHttpExchange exchange) {
    final names = exchange.headers.keys.toList()..sort();
    return jsonEncode({
      'status': exchange.status,
      'url': exchange.url,
      'headers': [for (final name in names) [name.toLowerCase(), exchange.headers[name]]],
      'body': utf8.decode(exchange.body, allowMalformed: true),
    });
  }

  void _deliver(String statement) {
    final sandbox = _sandbox;
    if (_completer.isCompleted || sandbox == null || sandbox.isClosed) return;
    try {
      sandbox.execute(statement);
    } on JsEngineException catch (e) {
      if (_expired) {
        stop(_timeoutError);
      } else {
        _log('error', e.message);
      }
    }
  }

  /// The `N` object the prelude is handed: JS wrappers around the sandbox's single native entry point, with the
  /// callbacks Dart calls back through (`__nuvioHost`).
  static const _bridge = r'''
(function () {
  var raw = globalThis.__native;
  var callbacks = {};
  var nextRequest = 1;
  var timers = {};
  var nextTimer = 1;
  var N = {
    fetch: function (json, callback) {
      var id = nextRequest++;
      callbacks[id] = callback;
      try {
        raw("fetch", id, String(json));
      } catch (e) {
        delete callbacks[id];
        throw e;
      }
    },
    setTimer: function (ms, callback) {
      var id = nextTimer++;
      timers[id] = callback;
      raw("setTimer", id, Number(ms) || 0);
      return id;
    },
    clearTimer: function (id) {
      if (Object.prototype.hasOwnProperty.call(timers, id)) {
        delete timers[id];
        raw("clearTimer", id);
      }
    },
    log: function (level, message) { raw("log", String(level), String(message)); },
    randomBytes: function (n) { return raw("randomBytes", Number(n)); },
    btoa: function (text) { return raw("btoa", String(text)); },
    atob: function (text) { return raw("atob", String(text)); },
    parseUrl: function (href, base) {
      return raw("parseUrl", String(href), base === undefined || base === null ? null : String(base));
    }
  };
  var ops = ["parseHtml", "select", "text", "html", "outerHtml", "attr", "attributes", "tagName", "data", "val",
    "parent", "children", "next", "prev", "root"];
  ops.forEach(function (op) {
    N[op] = function () { return raw.apply(null, [op].concat(Array.prototype.slice.call(arguments))); };
  });
  globalThis.__native = N;
  globalThis.__nuvioHost = {
    deliver: function (id, error, result) {
      var callback = callbacks[id];
      delete callbacks[id];
      if (callback) callback(error, result);
    },
    fire: function (id) {
      var callback = timers[id];
      delete timers[id];
      if (callback) callback();
    },
    done: function (error, result) {
      raw("done", error === null || error === undefined ? null : String(error),
        result === null || result === undefined ? null : String(result));
    }
  };
})();
''';
}

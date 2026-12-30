import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import '../../../sources/runtime/challenge.dart';

/// [BrowserTransport] on hidden WebViews (iOS `WebViewBrowserTransport`, `BrowserPagePool`, `BrowserFetchScript`):
/// one page per origin, kept for five idle minutes, on the platform's cookie store, so the clearance cookie the user
/// earned in the visible WebView is sent. A request is the page's own `fetch`. Nothing here clicks, types or solves a
/// check: a page that is still a check is [BrowserFailure.challenge].
///
/// The runtime's [SourceHttpClient] decides when to use it ([BrowserRoute]); manga sources and novel plugins (whose
/// guarded client shares the transport) go through it alike, which is the browser mode of `novel_browser_hosts`.
class WebViewBrowserTransport implements BrowserTransport {
  WebViewBrowserTransport({this.idleLifetime = const Duration(minutes: 5), this.maxBytes = 32 * 1024 * 1024});

  final Duration idleLifetime;
  final int maxBytes;
  final _pages = <String, _HiddenPage>{};
  var _nextId = 0;

  @override
  Future<BrowserResponse> send(BrowserRequest request) async {
    if (request.origins.isEmpty) throw const BrowserTransportException(BrowserFailure.failed, 'no page to fetch from');
    BrowserTransportException? last;
    for (final origin in request.origins) {
      try {
        final page = await _page(origin, request.userAgent);
        return await page.fetch(request, '${_nextId++}', maxBytes);
      } on BrowserTransportException catch (error) {
        last = error;
        // A page that is a check or timed out is dropped so the next call starts a fresh one.
        _pages.remove(origin.toString())?.close();
      }
    }
    throw last!;
  }

  Future<_HiddenPage> _page(Uri origin, String? userAgent) async {
    final key = origin.toString();
    var page = _pages[key];
    if (page == null || page.closed) {
      page = _HiddenPage(origin, userAgent, onIdle: () => _pages.remove(key), idleLifetime: idleLifetime);
      _pages[key] = page;
    }
    page.keepAlive();
    await page.ready;
    return page;
  }

  void dispose() {
    for (final page in _pages.values) {
      page.close();
    }
    _pages.clear();
  }
}

class _HiddenPage {
  _HiddenPage(this.origin, String? userAgent, {required this.onIdle, required this.idleLifetime}) {
    final controller = _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('YorinFetch', onMessageReceived: (message) => _answer(message.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) => _loaded(),
        onWebResourceError: (error) {
          // The document committed, so the origin is there to fetch from; a main frame that never did is a failure.
          if (error.isForMainFrame ?? false) _ready.isCompleted ? null : _fail(error.description);
        },
      ));
    if (userAgent != null && userAgent.isNotEmpty) controller.setUserAgent(userAgent);
    controller.loadRequest(origin);
    _timeout = Timer(const Duration(seconds: 25), () => _fail('the page did not load'));
  }

  final Uri origin;
  final void Function() onIdle;
  final Duration idleLifetime;
  late final WebViewController _controller;
  final _ready = Completer<void>();
  final _pending = <String, Completer<Map<String, dynamic>>>{};
  Timer? _idle;
  Timer? _timeout;
  bool closed = false;

  Future<void> get ready => _ready.future;

  void keepAlive() {
    _idle?.cancel();
    _idle = Timer(idleLifetime, () {
      onIdle();
      close();
    });
  }

  void close() {
    closed = true;
    _idle?.cancel();
    _timeout?.cancel();
    for (final waiting in _pending.values) {
      if (!waiting.isCompleted) waiting.completeError(const BrowserTransportException(BrowserFailure.failed, 'closed'));
    }
    _pending.clear();
    if (!_ready.isCompleted) _ready.completeError(const BrowserTransportException(BrowserFailure.failed, 'closed'));
  }

  void _fail(String reason) {
    if (_ready.isCompleted) return;
    closed = true;
    _ready.completeError(BrowserTransportException(BrowserFailure.failed, reason));
  }

  Future<void> _loaded() async {
    if (_ready.isCompleted) return;
    // A 200 interstitial still has to pass; a fetch from it would only get the check.
    if (await _looksLikeCheck()) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (await _looksLikeCheck()) {
        closed = true;
        if (!_ready.isCompleted) _ready.completeError(const BrowserTransportException(BrowserFailure.challenge));
        return;
      }
    }
    _timeout?.cancel();
    if (!_ready.isCompleted) _ready.complete();
  }

  Future<bool> _looksLikeCheck() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        "document.title + ' ' + (document.body ? document.body.innerText.slice(0, 600) : '')",
      );
      final text = '$raw'.toLowerCase();
      return text.contains('just a moment') || text.contains('checking your browser') || text.contains('attention required');
    } catch (_) {
      return false;
    }
  }

  void _answer(String message) {
    try {
      final json = jsonDecode(message) as Map<String, dynamic>;
      final waiting = _pending.remove('${json['id']}');
      if (waiting != null && !waiting.isCompleted) waiting.complete(json);
    } catch (_) {}
  }

  /// The page's `fetch`; it never throws, a failure is `{ok: false, error}`.
  static const _script = r'''
(async () => {
  const a = %ARGS%;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), a.timeoutMs);
  let out;
  try {
    const init = { method: a.method, headers: a.headers, credentials: 'include', redirect: 'follow',
                   cache: 'no-store', signal: controller.signal };
    if (a.referrer) init.referrer = a.referrer;
    if (a.body !== null) init.body = Uint8Array.from(atob(a.body), (c) => c.charCodeAt(0));
    const response = await fetch(a.url, init);
    const reader = response.body ? response.body.getReader() : null;
    const chunks = [];
    let total = 0;
    while (reader) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.length;
      if (total > a.maxBytes) { controller.abort(); throw new Error('tooLarge'); }
      chunks.push(value);
    }
    const data = await new Promise((resolve, reject) => {
      const file = new FileReader();
      file.onload = () => resolve(String(file.result));
      file.onerror = () => reject(file.error);
      file.readAsDataURL(new Blob(chunks));
    });
    const headers = {};
    response.headers.forEach((value, name) => { headers[name] = value; });
    out = { id: a.id, ok: true, status: response.status, url: response.url || a.url, headers,
            bodyBase64: data.slice(data.indexOf(',') + 1) };
  } catch (error) {
    out = { id: a.id, ok: false, error: error && error.name === 'AbortError' ? 'timeout' : String(error) };
  } finally {
    clearTimeout(timer);
  }
  YorinFetch.postMessage(JSON.stringify(out));
})();
''';

  Future<BrowserResponse> fetch(BrowserRequest request, String id, int maxBytes) async {
    keepAlive();
    final waiting = _pending[id] = Completer<Map<String, dynamic>>();
    final sameOrigin = request.referrer != null && Uri.tryParse(request.referrer!)?.origin == origin.origin;
    final args = jsonEncode({
      'id': id,
      'url': request.url.toString(),
      'method': request.method,
      'headers': request.headers,
      'body': request.body == null ? null : base64.encode(request.body!),
      'referrer': sameOrigin ? request.referrer : '',
      'timeoutMs': request.timeout.inMilliseconds,
      'maxBytes': maxBytes,
    });
    try {
      await _controller.runJavaScript(_script.replaceFirst('%ARGS%', args));
    } catch (error) {
      _pending.remove(id);
      throw BrowserTransportException(BrowserFailure.failed, '$error');
    }
    final json = await waiting.future.timeout(
      request.timeout + const Duration(seconds: 5),
      onTimeout: () {
        _pending.remove(id);
        throw const BrowserTransportException(BrowserFailure.timedOut);
      },
    );
    keepAlive();
    if (json['ok'] != true) {
      final error = '${json['error']}';
      throw BrowserTransportException(error == 'timeout' ? BrowserFailure.timedOut : BrowserFailure.failed, error);
    }
    return BrowserResponse(
      status: (json['status'] as num).toInt(),
      url: Uri.parse('${json['url']}'),
      headers: {for (final e in (json['headers'] as Map).entries) '${e.key}'.toLowerCase(): '${e.value}'},
      body: base64.decode('${json['bodyBase64']}'),
    );
  }
}

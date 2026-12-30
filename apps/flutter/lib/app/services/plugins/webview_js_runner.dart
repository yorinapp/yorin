import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import '../../../sources/js/js_webview.dart';
import '../webview_service.dart';

/// [JsWebViewRunner] on `webview_flutter` (Android `AndroidJsWebViewRunner`, iOS `WKWebView` runs): `__host.webview`
/// pages for the JS manga sources and the shim formats. A hidden run loads the page (or the request's `html` as that
/// page) in a WebView on the platform's cookie store, so a clearance the user earned in the visible WebView counts,
/// injects the request's script when the page starts, evaluates its poll script twice a second and ends with the first
/// non-empty answer, when the page calls `__tachiyomi.done()`, or at the timeout. A `visible` run is the in-app
/// browser's Cloudflare step ([WebViewService.open]) and returns the cookies it ended with.
class WebViewJsRunner implements JsWebViewRunner {
  WebViewJsRunner(this._service);

  final WebViewService _service;

  @override
  Future<JsWebViewResult> run(JsWebViewRequest request) async {
    if (request.visible) {
      final result = await _service.open(WebPage(Uri.parse(request.url)), watchClearance: true);
      return JsWebViewResult(
        url: result.finalUrl?.toString() ?? request.url,
        cookies: [
          for (final c in result.cookies) {'name': c.name, 'value': c.value, 'domain': c.domain, 'path': c.path},
        ],
      );
    }
    return _HiddenRun(request).run();
  }
}

class _HiddenRun {
  _HiddenRun(this.request);

  final JsWebViewRequest request;
  final _payloads = <String>[];
  final _done = Completer<JsWebViewResult>();
  late final WebViewController _controller;
  Timer? _timeout;
  Timer? _poll;
  var _loaded = false;
  var _finishing = false;

  static const _bridge = r'''
window.__tachiyomi = { post: function (text) { __tachiyomiNative.postMessage('p' + String(text)); },
                       done: function () { __tachiyomiNative.postMessage('d'); } };
''';

  Future<JsWebViewResult> run() {
    final bootstrap = _bridge + (request.script ?? '');
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('__tachiyomiNative', onMessageReceived: (message) {
        final text = message.message;
        if (text.startsWith('p')) {
          _payloads.add(text.substring(1));
        } else if (text == 'd') {
          _finish(null, false);
        }
      })
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) => _controller.runJavaScript(bootstrap).catchError((_) {}),
        onPageFinished: (_) => _loaded = true,
      ));
    final agent = request.userAgent;
    if (agent != null && agent.isNotEmpty) _controller.setUserAgent(agent);
    final url = Uri.parse(request.url);
    final html = request.html;
    if (html != null) {
      _controller.loadHtmlString(html, baseUrl: request.url);
    } else {
      _controller.loadRequest(url, headers: request.headers);
    }
    _timeout = Timer(Duration(milliseconds: request.timeoutMs), () => _finish(null, true));
    if (request.pollScript != null) {
      _poll = Timer.periodic(const Duration(milliseconds: 500), (_) => _pollOnce());
    }
    return _done.future;
  }

  Future<void> _pollOnce() async {
    if (_finishing || !_loaded) return;
    try {
      final text = _decode(await _controller.runJavaScriptReturningResult(request.pollScript!));
      if (text.isNotEmpty) _finish(text, false);
    } catch (_) {
      // The page is between documents: the next poll tries again.
    }
  }

  Future<void> _finish(String? result, bool timedOut) async {
    if (_finishing) return;
    _finishing = true;
    _timeout?.cancel();
    _poll?.cancel();
    var html = '';
    var url = request.url;
    try {
      html = _decode(await _controller.runJavaScriptReturningResult('document.documentElement.outerHTML'));
      url = await _controller.currentUrl() ?? request.url;
    } catch (_) {
      // Nothing loaded.
    }
    unawaited(_controller.loadRequest(Uri.parse('about:blank')).catchError((_) {}));
    if (!_done.isCompleted) {
      _done.complete(JsWebViewResult(payloads: _payloads, result: result, html: html, url: url, timedOut: timedOut));
    }
  }

  /// `runJavaScriptReturningResult` hands strings back JSON-quoted on Android and as they are on iOS.
  static String _decode(Object? value) {
    final text = '$value';
    if (text == 'null' || text == 'undefined') return '';
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      try {
        return jsonDecode(text) as String;
      } catch (_) {
        return text.substring(1, text.length - 1);
      }
    }
    return text;
  }
}

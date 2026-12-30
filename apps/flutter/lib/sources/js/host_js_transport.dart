/// The HTTP of JavaScript sources on Android. A request goes out through the direct client (dio) at once; only a site
/// that answers with a Cloudflare challenge is sent again, and from then on every request to it goes, through the
/// extension host's OkHttp client, the one Mihon extensions use (the cookie jar shared with the WebView and the
/// Cloudflare interceptor), as the native Android app's JS runtime does (apps/android/app/src/main/java/mihon/feature/
/// jssources/JsHttp.kt sends through the app's `NetworkHelper.client`). A source behind Cloudflare, such as MangaFire,
/// then gets the same answers as on native instead of the 404 a bare HTTP client is given.
///
/// Sending everything through the host was slow: each call is a platform-channel round trip, the body goes through
/// base64 and JSON, and a challenged site made the host's interceptor wait on a WebView for 20 s per request, holding
/// one of the host's few threads each time while every other call queued behind it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException;

import 'package:yorin_extensions/yorin_extensions.dart';

import '../../l10n/l10n.dart';
import '../mihon/mihon_models.dart' show mihonObject;
import 'js_http.dart';
import 'js_transport.dart' show DioJsTransport;
import 'network_guard.dart';

/// The cookies a transport keeps for the sites it talks to, so an image request can carry the session of the page
/// request (native: OkHttp's jar, which the WebView shares).
abstract interface class JsCookieAccess {
  /// The `Cookie` header value for [url] (empty when there is none).
  Future<String> header(Uri url);

  /// Stores [cookies] for [url]'s host.
  Future<void> saveAll(Uri url, List<(String, String)> cookies);
}

class HostJsTransport implements JsHttpTransport, JsCookieAccess {
  HostJsTransport({
    required this.host,
    this.direct,
    NetworkGuard? guard,
    this.timeout = const Duration(seconds: 120),
    this.maxBytes = 20 * 1024 * 1024,
    this.maxRedirects = 5,
  }) : guard = guard ?? NetworkGuard();

  final ExtensionHost host;

  /// The client requests go through first; null sends every request through the host.
  final DioJsTransport? direct;
  final NetworkGuard guard;

  /// Hosts that answered with a Cloudflare challenge: the host's client (WebView solver, shared cookies) serves them.
  final _viaHost = <String>{};

  /// Native `CloudflareInterceptor`: a 403 or 503 from Cloudflare's own server.
  static bool isChallenge(JsHttpResponse response) {
    if (response.status != 403 && response.status != 503) return false;
    final server = response.headers['server']?.toLowerCase();
    return server == 'cloudflare' || server == 'cloudflare-nginx' || response.headers.containsKey('cf-mitigated');
  }

  /// Native's client has a 2 minute call timeout.
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  @override
  Future<JsHttpResponse> send(JsHttpRequest request) async {
    final direct = this.direct;
    if (direct == null || _viaHost.contains(request.url.host)) return _sendViaHost(request);
    final response = await direct.send(request);
    if (!isChallenge(response)) return response;
    _viaHost.add(request.url.host);
    return _sendViaHost(request);
  }

  Future<JsHttpResponse> _sendViaHost(JsHttpRequest request) =>
      _send(request).timeout(timeout, onTimeout: () => throw TimeoutException(currentL10n().coreNoAnswerFrom(request.url.host), timeout));

  /// One call per hop: the host does not follow redirects, so the address guard sees each one.
  Future<JsHttpResponse> _send(JsHttpRequest request) async {
    var url = request.url;
    var method = request.method;
    var body = request.body;
    final headers = {...request.headers};
    var cookies = request.cookies;
    for (var hop = 0;; hop++) {
      await guard.check(url);
      final Map<String, Object?> answer;
      try {
        answer = mihonObject(await host.result('http', {
          'url': url.toString(),
          'method': method,
          'headers': headers,
          if (body != null) 'bodyBase64': base64.encode(body),
          if (cookies.isNotEmpty) 'cookies': [for (final (name, value) in cookies) [name, value]],
        }));
      } on ExtensionHostException catch (e) {
        throw HttpException(e.message, uri: url);
      }
      cookies = const [];
      final status = (answer['status'] as num?)?.toInt() ?? 0;
      final responseHeaders = <String, String>{
        for (final MapEntry(:key, :value) in ((answer['headers'] as Map?) ?? const {}).entries) '$key'.toLowerCase(): '$value',
      };
      final location = responseHeaders['location'];
      if (const {301, 302, 303, 307, 308}.contains(status) && location != null) {
        if (hop >= maxRedirects) throw const NetworkRefused('too many redirects');
        final next = url.resolve(location);
        if (status == 303 || ((status == 301 || status == 302) && method == 'POST')) {
          method = 'GET';
          body = null;
          headers.removeWhere((k, _) => k.toLowerCase() == 'content-type' || k.toLowerCase() == 'content-length');
        }
        if (JsFetch.origin(next) != JsFetch.origin(url)) {
          headers.removeWhere((k, _) => k.toLowerCase() == 'authorization');
        }
        url = next;
        continue;
      }
      final bytes = decodeBase64Lenient((answer['bodyBase64'] as String?) ?? '');
      if (bytes.length > maxBytes) throw StateError('The response is larger than ${maxBytes ~/ (1024 * 1024)} MB');
      return JsHttpResponse(status: status, url: Uri.tryParse('${answer['url']}') ?? url, headers: responseHeaders, bytes: bytes);
    }
  }

  @override
  Future<String> header(Uri url) async {
    final direct = this.direct;
    if (direct != null && !_viaHost.contains(url.host)) return direct.header(url);
    return '${await host.result('cookies', {'url': url.toString()}) ?? ''}';
  }

  @override
  Future<void> saveAll(Uri url, List<(String, String)> cookies) async {
    if (cookies.isEmpty) return;
    final direct = this.direct;
    if (direct != null && !_viaHost.contains(url.host)) return direct.saveAll(url, cookies);
    await host.result('cookies', {
      'url': url.toString(),
      'set': [for (final (name, value) in cookies) [name, value]],
    });
  }
}

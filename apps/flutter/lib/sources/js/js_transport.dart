import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'host_js_transport.dart' show JsCookieAccess;
import 'js_http.dart';
import 'network_guard.dart';
import '../../l10n/l10n.dart';

/// The transport JS sources use: dio, the [NetworkGuard] on the URL and on every redirect hop (redirects are followed
/// here, not by dio, so each hop is checked), a cookie jar, a time limit and a body cap (docs/media-runtime.md).
class DioJsTransport implements JsHttpTransport, JsCookieAccess {
  DioJsTransport({
    Dio? dio,
    NetworkGuard? guard,
    JsCookieJar? cookies,
    this.timeout = const Duration(seconds: 30),
    this.maxBytes = 20 * 1024 * 1024,
    this.maxRedirects = 5,
  })  : _dio = dio ?? Dio(),
        guard = guard ?? NetworkGuard(),
        cookies = cookies ?? JsCookieJar();

  final Dio _dio;
  final NetworkGuard guard;
  final JsCookieJar cookies;
  final Duration timeout;
  final int maxBytes;
  final int maxRedirects;

  @override
  Future<String> header(Uri url) async => cookies.header(url);

  @override
  Future<void> saveAll(Uri url, List<(String, String)> cookies) async => this.cookies.saveAll(url, cookies);

  /// Fails with a [TimeoutException] after [timeout] and cancels the request, so its connection does not stay open.
  @override
  Future<JsHttpResponse> send(JsHttpRequest request) {
    final cancel = CancelToken();
    return _send(request, cancel).timeout(
      timeout,
      onTimeout: () {
        cancel.cancel('timeout');
        throw TimeoutException(currentL10n().coreNoAnswerFrom(request.url.host), timeout);
      },
    );
  }

  Future<JsHttpResponse> _send(JsHttpRequest request, CancelToken cancel) async {
    var url = request.url;
    var method = request.method;
    var body = request.body;
    final headers = {...request.headers};
    cookies.saveAll(url, request.cookies);
    for (var hop = 0;; hop++) {
      await guard.check(url);
      final cookieHeader = cookies.header(url);
      final sent = {
        for (final MapEntry(:key, :value) in headers.entries)
          if (key.toLowerCase() != 'cookie') key: value,
        if (cookieHeader.isNotEmpty || request.header('Cookie') != null)
          'Cookie': [request.header('Cookie'), cookieHeader].whereType<String>().where((c) => c.isNotEmpty).join('; '),
      };
      final response = await _dio.requestUri<ResponseBody>(
        url,
        cancelToken: cancel,
        data: body == null ? null : Uint8List.fromList(body),
        options: Options(
          method: method,
          headers: sent,
          followRedirects: false,
          // Header names as the source wrote them, as OkHttp sends them on native Android.
          preserveHeaderCase: true,
          validateStatus: (_) => true,
          responseType: ResponseType.stream,
        ),
      );
      final status = response.statusCode ?? 0;
      final responseHeaders = <String, String>{
        for (final MapEntry(:key, :value) in response.headers.map.entries)
          if (value.isNotEmpty) key.toLowerCase(): value.first,
      };
      cookies.saveFromResponse(url, response.headers.map['set-cookie'] ?? const []);
      final location = responseHeaders['location'];
      if (const {301, 302, 303, 307, 308}.contains(status) && location != null) {
        await response.data?.stream.drain<void>();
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
      final bytes = await _read(response.data);
      return JsHttpResponse(status: status, url: url, headers: responseHeaders, bytes: bytes);
    }
  }

  Future<List<int>> _read(ResponseBody? body) async {
    if (body == null) return const [];
    final out = <int>[];
    await for (final chunk in body.stream) {
      out.addAll(chunk);
      if (out.length > maxBytes) throw StateError('The response is larger than ${maxBytes ~/ (1024 * 1024)} MB');
    }
    return out;
  }
}

/// Cookies by host, kept for the app's run: scripts' cookie rules and `Set-Cookie` answers. Expiry and paths are kept
/// simple (a `Max-Age=0` or past `Expires` removes the cookie); a WebView-shared jar can replace it later.
class JsCookieJar {
  final _byHost = <String, Map<String, String>>{};

  void saveAll(Uri url, List<(String, String)> cookies) {
    if (cookies.isEmpty) return;
    final jar = _byHost.putIfAbsent(url.host.toLowerCase(), () => {});
    for (final (name, value) in cookies) {
      jar[name] = value;
    }
  }

  void saveFromResponse(Uri url, List<String> setCookies) {
    for (final line in setCookies) {
      final parts = line.split(';');
      final pair = parts.first;
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      final value = pair.substring(eq + 1).trim();
      var host = url.host.toLowerCase();
      var expired = false;
      for (final attribute in parts.skip(1)) {
        final [key, ...rest] = attribute.split('=');
        final attributeValue = rest.join('=').trim();
        switch (key.trim().toLowerCase()) {
          case 'domain' when attributeValue.isNotEmpty:
            final domain = attributeValue.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
            if (host == domain || host.endsWith('.$domain')) host = domain;
          case 'max-age':
            expired = (int.tryParse(attributeValue) ?? 1) <= 0;
          case 'expires':
            final date = _parseHttpDate(attributeValue);
            if (date != null && date.isBefore(DateTime.now())) expired = true;
        }
      }
      final jar = _byHost.putIfAbsent(host, () => {});
      if (expired) {
        jar.remove(name);
      } else {
        jar[name] = value;
      }
    }
  }

  /// The `Cookie` header for [url]: cookies of its host and of every parent domain.
  String header(Uri url) {
    final host = url.host.toLowerCase();
    final cookies = <String, String>{};
    final labels = host.split('.');
    for (var i = labels.length - 2; i >= 0; i--) {
      cookies.addAll(_byHost[labels.sublist(i).join('.')] ?? const {});
    }
    return [for (final MapEntry(:key, :value) in cookies.entries) '$key=$value'].join('; ');
  }

  static DateTime? _parseHttpDate(String text) {
    try {
      return HttpDateParser.parse(text);
    } on FormatException {
      return null;
    }
  }
}

/// Parses the `Expires` date forms servers send (RFC 1123 and its dash variant).
class HttpDateParser {
  static const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

  static DateTime parse(String text) {
    final match = RegExp(r'(\d{1,2})[ -]([A-Za-z]{3})[ -](\d{2,4}) (\d{2}):(\d{2}):(\d{2})').firstMatch(text);
    if (match == null) throw FormatException('Not an HTTP date', text);
    var year = int.parse(match.group(3)!);
    if (year < 100) year += year < 70 ? 2000 : 1900;
    final month = _months.indexOf(match.group(2)!.toLowerCase()) + 1;
    if (month == 0) throw FormatException('Not an HTTP date', text);
    return DateTime.utc(
      year,
      month,
      int.parse(match.group(1)!),
      int.parse(match.group(4)!),
      int.parse(match.group(5)!),
      int.parse(match.group(6)!),
    );
  }
}

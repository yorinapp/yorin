/// The HTTP half of the JS host: `__host.http` payloads, browser fetch metadata, rate limits, and a guarded transport.
/// Ported from Android's `JsHttp.kt` and the iOS `ExtensionContext.send`. No Flutter imports.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

/// A request as the SDK's `HttpClient` sends it to `__host.http`.
class JsHttpPayload {
  const JsHttpPayload({
    required this.source,
    required this.url,
    this.method = 'GET',
    this.headers = const {},
    this.body,
    this.bodyBase64,
    this.fetch,
    this.initiator,
    this.cookies = const [],
    this.rateLimit,
    this.ensureSuccess = true,
    this.responseType = 'text',
  });

  final int source;
  final String url;
  final String method;
  final Map<String, String> headers;
  final String? body;
  final String? bodyBase64;
  final String? fetch;
  final String? initiator;
  final List<(String, String)> cookies;
  final int? rateLimit;
  final bool ensureSuccess;
  final String responseType;

  factory JsHttpPayload.fromJson(Map<String, Object?> json) => JsHttpPayload(
        source: (json['source']! as num).toInt(),
        url: json['url']! as String,
        method: (json['method'] as String?) ?? 'GET',
        headers: {
          for (final MapEntry(:key, :value) in ((json['headers'] as Map?) ?? const {}).entries)
            if (value != null) '$key': '$value',
        },
        body: json['body'] as String?,
        bodyBase64: json['bodyBase64'] as String?,
        fetch: json['fetch'] as String?,
        initiator: json['initiator'] as String?,
        cookies: [
          for (final pair in (json['cookies'] as List<Object?>?) ?? const [])
            if (pair is List && pair.length == 2) ('${pair[0]}', '${pair[1]}'),
        ],
        rateLimit: (json['rateLimit'] as num?)?.toInt(),
        ensureSuccess: (json['ensureSuccess'] as bool?) ?? true,
        responseType: (json['responseType'] as String?) ?? 'text',
      );
}

/// What a transport sends: headers already complete.
class JsHttpRequest {
  JsHttpRequest({required this.url, this.method = 'GET', Map<String, String>? headers, this.body, this.cookies = const []})
      : headers = headers ?? {};

  final Uri url;
  final String method;
  final Map<String, String> headers;
  final List<int>? body;

  /// Cookies the script's rules add for this request's host; they win over stored ones.
  final List<(String, String)> cookies;

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final MapEntry(:key, :value) in headers.entries) {
      if (key.toLowerCase() == lower) return value;
    }
    return null;
  }
}

class JsHttpResponse {
  const JsHttpResponse({required this.status, required this.url, required this.headers, required this.bytes});
  final int status;

  /// The final URL, after redirects.
  final Uri url;

  /// Lower-case names, first value of each.
  final Map<String, String> headers;
  final List<int> bytes;

  bool get isSuccessful => status >= 200 && status < 300;

  /// The body as text, in the charset the server named (UTF-8 otherwise).
  String get text {
    final charset = RegExp(r'charset=([^;\s]+)', caseSensitive: false)
        .firstMatch(headers['content-type'] ?? '')
        ?.group(1)
        ?.replaceAll('"', '')
        .toLowerCase();
    if (charset == 'iso-8859-1' || charset == 'latin1' || charset == 'windows-1252' || charset == 'us-ascii') {
      return latin1.decode(bytes, allowInvalid: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}

/// Sends one request; implementations apply the network guard on every hop and keep cookies.
abstract interface class JsHttpTransport {
  Future<JsHttpResponse> send(JsHttpRequest request);
}

/// A 404 or other unwanted status, worded as the iOS host does so scripts and logs read the same.
class JsHttpStatusException implements Exception {
  const JsHttpStatusException(this.code, this.url);
  final int code;
  final Uri url;

  @override
  String toString() => 'HTTP $code from ${url.host}';
}

/// Decodes base64 as Java's MIME decoder does on Android: characters outside the alphabet (line breaks, spaces) are
/// skipped and the `=` padding is optional. Throws [FormatException] for input that is still not base64.
List<int> decodeBase64Lenient(String text) {
  var clean = text.replaceAll(RegExp(r'[^A-Za-z0-9+/=_-]'), '');
  final padding = clean.indexOf('=');
  if (padding >= 0) clean = clean.substring(0, padding);
  if (clean.length % 4 == 1) throw FormatException('Invalid base64 length', text);
  return base64.decode(clean.padRight((clean.length + 3) ~/ 4 * 4, '='));
}

/// Builds the request for [payload]: its headers, the source's User-Agent, browser fetch metadata and the body.
JsHttpRequest buildJsRequest(
  JsHttpPayload payload, {
  required Uri? site,
  required String acceptLanguage,
  required String userAgent,
}) {
  final url = Uri.tryParse(payload.url);
  if (url == null || !url.hasScheme || url.host.isEmpty) throw ArgumentError('Invalid URL: ${payload.url}');
  final method = payload.method.toUpperCase();
  final request = JsHttpRequest(
    url: url,
    method: method,
    headers: {...payload.headers},
    body: payload.bodyBase64 != null
        ? decodeBase64Lenient(payload.bodyBase64!)
        : payload.body == null
            ? (const {'POST', 'PUT', 'PATCH'}.contains(method) ? const <int>[] : null)
            : utf8.encode(payload.body!),
    cookies: payload.cookies,
  );
  JsFetch.of(payload.fetch)?.apply(
    request,
    initiator: payload.initiator == null ? null : Uri.tryParse(payload.initiator!),
    site: site,
    acceptLanguage: acceptLanguage,
  );
  if (request.header('User-Agent') == null) request.headers['User-Agent'] = userAgent;
  return request;
}

/// How a browser would make the request: page navigation, a script's fetch or an image load. Mirrors keiyoushi's
/// `Fetch` and both apps, with Chrome's `Accept` values. Headers already set win.
enum JsFetch {
  document(
    'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8',
    'navigate',
    'document',
    'u=0, i',
  ),
  xhr('*/*', 'cors', 'empty', 'u=1, i'),
  image('image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8', 'no-cors', 'image', 'i');

  const JsFetch(this.accept, this.mode, this.destination, this.priority);
  final String accept;
  final String mode;
  final String destination;
  final String priority;

  static JsFetch? of(String? kind) => switch (kind) {
        'document' => JsFetch.document,
        'xhr' => JsFetch.xhr,
        'image' => JsFetch.image,
        _ => null,
      };

  void apply(JsHttpRequest request, {Uri? initiator, Uri? site, String acceptLanguage = ''}) {
    void fill(String name, String? value) {
      if (value != null && request.header(name) == null) request.headers[name] = value;
    }

    final referer = request.header('Referer');
    final from = initiator ?? (referer == null ? null : Uri.tryParse(referer)) ?? site;
    final url = request.url;
    fill('Accept-Language', acceptLanguage.isEmpty ? null : acceptLanguage);
    fill('Accept', accept);
    // Browsers send fetch metadata to secure origins only.
    if (url.scheme == 'https') {
      fill('Sec-Fetch-Site', from == null ? 'none' : relation(from, url));
      fill('Sec-Fetch-Mode', mode);
      fill('Sec-Fetch-Dest', destination);
    }
    if (this == JsFetch.document) fill('Upgrade-Insecure-Requests', '1');
    fill('Priority', priority);
    if (from != null && request.header('Origin') == null) {
      final crossOriginXhr = this == JsFetch.xhr && origin(from) != origin(url);
      if ((request.method != 'GET' && request.method != 'HEAD') || crossOriginXhr) {
        request.headers['Origin'] = origin(from);
      }
    }
  }

  static String relation(Uri initiator, Uri target) {
    if (origin(initiator) == origin(target)) return 'same-origin';
    if (_registrableDomain(initiator.host) == _registrableDomain(target.host)) return 'same-site';
    return 'cross-site';
  }

  static String origin(Uri url) => url.hasPort && url.port != _defaultPort(url.scheme)
      ? '${url.scheme}://${url.host}:${url.port}'
      : '${url.scheme}://${url.host}';

  static int _defaultPort(String scheme) => scheme == 'https' ? 443 : 80;

  /// The last two labels, as on iOS; hosts such as example.co.uk would need a public-suffix list.
  static String _registrableDomain(String host) {
    final labels = host.split('.');
    return labels.length <= 2 ? host : labels.sublist(labels.length - 2).join('.');
  }
}

/// One rate-limit rule of a source: [permits] requests per [period], at least [interval] apart. Each request reserves
/// the earliest slot that keeps both limits and waits until then, so waiting requests are served in order.
class JsRateLimiter {
  JsRateLimiter({required this.permits, required this.period, this.interval = Duration.zero, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final int permits;
  final Duration period;
  final Duration interval;
  final DateTime Function() _now;
  final _dispatches = Queue<DateTime>();

  Future<void> acquire() async {
    final wait = reserve().difference(_now());
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  DateTime reserve() {
    var slot = _now();
    if (_dispatches.length >= permits) {
      final earliest = _dispatches.elementAt(_dispatches.length - permits).add(period);
      if (earliest.isAfter(slot)) slot = earliest;
    }
    if (_dispatches.isNotEmpty) {
      final spaced = _dispatches.last.add(interval);
      if (spaced.isAfter(slot)) slot = spaced;
    }
    _dispatches.addLast(slot);
    while (_dispatches.length > permits) {
      _dispatches.removeFirst();
    }
    return slot;
  }
}

/// `Accept-Language` from the preferred language tags, as browsers send it: `en-US,en;q=0.9,de;q=0.8`.
String acceptLanguageHeader(List<String> languageTags) {
  final tags = <String>[];
  for (final tag in languageTags) {
    final normal = tag.replaceAll('_', '-');
    if (!tags.contains(normal)) tags.add(normal);
    final base = normal.split('-').first;
    if (base.isNotEmpty && base != normal && !tags.contains(base)) tags.add(base);
  }
  return [
    for (final (index, tag) in tags.take(5).indexed) index == 0 ? tag : '$tag;q=0.${10 - index}',
  ].join(',');
}

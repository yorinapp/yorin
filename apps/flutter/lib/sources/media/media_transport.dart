import 'dart:convert';

import '../js/network_guard.dart';
import '../runtime/browser_state.dart';
import '../runtime/cookie_store.dart';
import '../runtime/http_client.dart';
import 'media_json.dart';

/// One request from the prelude's `fetch` (`__mediaHost.http` in docs/MEDIA-HOST.md).
class MediaHttpRequest {
  MediaHttpRequest({
    required this.url,
    this.method = 'GET',
    this.headers = const {},
    this.body,
    int timeoutMs = defaultTimeoutMs,
    this.followRedirects = true,
    this.responseType = 'text',
    this.sourceId = '',
  }) : timeoutMs = clampTimeout(timeoutMs);

  factory MediaHttpRequest.fromJson(Map<String, Object?> json) => MediaHttpRequest(
        url: json['url'] is String ? json['url']! as String : throw const FormatException('url is missing'),
        method: ((json['method'] as String?) ?? 'GET').toUpperCase(),
        headers: {
          for (final MapEntry(:key, :value) in (jsonObject(json['headers']) ?? const {}).entries)
            if (value is String) key: value,
        },
        body: json['body'] as String?,
        timeoutMs: jsonInt(json['timeoutMs']) ?? defaultTimeoutMs,
        followRedirects: (json['followRedirects'] as bool?) ?? true,
        responseType: (json['responseType'] as String?) ?? 'text',
        sourceId: (json['sourceId'] as String?) ?? '',
      );

  static const defaultTimeoutMs = 20000;
  static const maxTimeoutMs = 60000;

  final String url;
  final String method;
  final Map<String, String> headers;
  final String? body;

  /// 1–60 000; the whole request, redirects and body included.
  final int timeoutMs;
  final bool followRedirects;

  /// `text` or `base64`.
  final String responseType;
  final String sourceId;

  static int clampTimeout(int ms) => ms <= 0 ? defaultTimeoutMs : (ms > maxTimeoutMs ? maxTimeoutMs : ms);

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final MapEntry(:key, :value) in headers.entries) {
      if (key.toLowerCase() == lower) return value;
    }
    return null;
  }
}

/// A response as the bridge hands it to the prelude, before the body becomes text or Base64.
class MediaHttpExchange {
  const MediaHttpExchange({
    required this.status,
    this.statusText = '',
    required this.url,
    this.headers = const {},
    this.setCookie = const [],
    this.body = const [],
  });

  final int status;
  final String statusText;

  /// The final URL after redirects.
  final String url;

  /// Lower-case names, repeated headers joined with ", ", `set-cookie` left out.
  final Map<String, String> headers;

  /// Every `Set-Cookie` value, in order.
  final List<String> setCookie;
  final List<int> body;

  /// `{status, statusText, url, headers, setCookie, body}`, the body as text (by its charset) or Base64.
  String toBridgeJson(String responseType) => jsonEncode({
        'status': status,
        'statusText': statusText,
        'url': url,
        'headers': headers,
        'setCookie': setCookie,
        'body': responseType == 'base64' ? base64.encode(body) : decodeBody(body, headers['content-type']),
      });
}

/// Sends the bridge's requests. Every HTTP status is a response; throw only for transport failures (DNS, TLS,
/// connection, refused address, size cap). The bridge enforces `timeoutMs`.
abstract interface class MediaHttpTransport {
  Future<MediaHttpExchange> send(MediaHttpRequest request);
}

/// The app's transport (MangaKit `URLSessionMediaTransport`): the network guard on the URL and every redirect hop, the
/// shared cookie store (so a clearance earned in the WebView goes with media requests too), the WebView's User-Agent
/// for hosts the user opened there, and a 20 MB body cap.
class DioMediaTransport implements MediaHttpTransport {
  DioMediaTransport({
    CookieStore? cookies,
    NetworkGuard? guard,
    this.userAgents,
    this.maxBodyBytes = 20 * 1024 * 1024,
  })  : cookies = cookies ?? CookieStore.memory(),
        guard = guard ?? NetworkGuard();

  final CookieStore cookies;
  final NetworkGuard guard;
  final WebViewUserAgents? userAgents;
  final int maxBodyBytes;

  late final _client = SourceHttpClient(
    cookies: cookies,
    networkGuard: guard,
    maxBytes: maxBodyBytes,
    timeout: const Duration(milliseconds: MediaHttpRequest.maxTimeoutMs + 5000),
  );

  @override
  Future<MediaHttpExchange> send(MediaHttpRequest request) async {
    final url = Uri.tryParse(request.url);
    if (url == null || !url.hasScheme || url.host.isEmpty) throw HttpInvalidUrlException(request.url);
    await guard.check(url);
    final headers = {...request.headers};
    // A User-Agent the WebView passed a check with wins: clearance cookies are tied to it.
    final browser = userAgents?.userAgent(url.host);
    if (browser != null) {
      headers.removeWhere((k, _) => k.toLowerCase() == 'user-agent');
      headers['User-Agent'] = browser;
    } else if (request.header('User-Agent') == null) {
      headers['User-Agent'] = SourceHttpClient.defaultUserAgent;
    }
    if (request.header('Cookie') == null) {
      final cookieHeader = cookies.header(url);
      if (cookieHeader.isNotEmpty) headers['Cookie'] = cookieHeader;
    }
    final response = await _client.perform(SourceHttpRequest(
      url: url,
      method: request.method,
      headers: headers,
      body: request.body == null ? null : utf8.encode(request.body!),
      timeout: Duration(milliseconds: request.timeoutMs),
      followRedirects: request.followRedirects,
    ));
    return MediaHttpExchange(
      status: response.status,
      statusText: reasonPhrase(response.status),
      url: response.url.toString(),
      headers: response.headers,
      setCookie: response.setCookies,
      body: response.bytes,
    );
  }

  /// The lower-case reason phrase Foundation's `localizedString(forStatusCode:)` gives the common codes.
  static String reasonPhrase(int status) => switch (status) {
        200 => 'no error',
        201 => 'created',
        204 => 'no content',
        206 => 'partial content',
        301 => 'moved permanently',
        302 => 'found',
        303 => 'see other',
        304 => 'not modified',
        307 => 'temporarily redirected',
        308 => 'permanent redirect',
        400 => 'bad request',
        401 => 'unauthorized',
        403 => 'forbidden',
        404 => 'not found',
        405 => 'method not allowed',
        408 => 'request timed out',
        429 => 'too many requests',
        500 => 'internal server error',
        502 => 'bad gateway',
        503 => 'service unavailable',
        504 => 'gateway timed out',
        _ when status >= 200 && status < 300 => 'success',
        _ when status >= 300 && status < 400 => 'redirected',
        _ when status >= 400 && status < 500 => 'client error',
        _ => 'server error',
      };
}

/// The error string handed to the script for a transport failure (MangaKit `MediaBridgeJSON.message`).
String mediaBridgeMessage(Object error) => switch (error) {
      NetworkRefused(:final reason) => 'refused: $reason',
      HttpTooLargeException() => 'response too large',
      _ => error.toString().replaceFirst(RegExp(r'^(Exception|Bad state|TimeoutException[^:]*): '), ''),
    };

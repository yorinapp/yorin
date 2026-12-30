import 'dart:convert';

import '../js/js_http.dart';
import '../runtime/http_client.dart';

/// One request from the runtime's `fetch` (`__novelHost.http`, shared/novel-runtime/README.md).
class NovelHttpRequest {
  const NovelHttpRequest({required this.url, this.method = 'GET', this.headers = const {}, this.body, this.encoding});

  /// Null when [json] is not a request.
  static NovelHttpRequest? fromJson(String json) {
    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (decoded is! Map || decoded['url'] is! String) return null;
    List<int>? body;
    if (decoded['bodyBase64'] is String) {
      try {
        body = base64.decode(decoded['bodyBase64'] as String);
      } on FormatException {
        body = null;
      }
    } else if (decoded['body'] is String) {
      body = utf8.encode(decoded['body'] as String);
    }
    return NovelHttpRequest(
      url: decoded['url'] as String,
      method: ((decoded['method'] as String?) ?? 'GET').toUpperCase(),
      headers: {
        for (final MapEntry(:key, :value) in ((decoded['headers'] as Map?) ?? const {}).entries)
          if (value is String) '$key': value,
      },
      body: body,
      encoding: decoded['encoding'] as String?,
    );
  }

  final String url;
  final String method;

  /// Lower-case names.
  final Map<String, String> headers;
  final List<int>? body;

  /// A charset name (`gbk`) the host decodes the text body with; empty means the Content-Type's, else UTF-8.
  final String? encoding;
}

class NovelHttpResponse {
  const NovelHttpResponse({required this.status, required this.url, this.headers = const {}, this.body = const []});
  final int status;

  /// The final URL after redirects.
  final String url;
  final Map<String, String> headers;
  final List<int> body;

  /// `{status, url, headers, bodyBase64}`; with an [encoding] the host can decode, `{…, body}` as text.
  String toReplyJson(String? encoding) {
    final reply = <String, Object?>{'status': status, 'url': url, 'headers': headers};
    final text = encoding == null || encoding.isEmpty ? null : decodeCharset(body, encoding);
    if (text != null) {
      reply['body'] = text;
    } else {
      reply['bodyBase64'] = base64.encode(body);
    }
    return jsonEncode(reply);
  }

  /// The body in [charset] when Dart can decode it (UTF-8 and the Latin-1 family); null otherwise, and the runtime
  /// decodes the Base64 itself.
  static String? decodeCharset(List<int> body, String charset) {
    final name = charset.toLowerCase().replaceAll('_', '-');
    if (name == 'utf-8' || name == 'utf8') return utf8.decode(body, allowMalformed: true);
    if (const {'iso-8859-1', 'latin1', 'latin-1', 'us-ascii', 'ascii'}.contains(name)) {
      return latin1.decode(body, allowInvalid: true);
    }
    return null;
  }
}

/// Sends the runtime's requests. Every HTTP status is a response; throw only for transport failures.
abstract interface class NovelHttpTransport {
  Future<NovelHttpResponse> send(NovelHttpRequest request);
}

/// The app's transport (MangaKit `HTTPClientNovelTransport`): a [SourceHttpClient] with the network guard (plugins
/// choose their own addresses), the shared cookies and the WebView's User-Agent, browser-style `xhr` headers. A
/// check the client could not get past becomes the challenge page answer the runtime recognises.
class ClientNovelTransport implements NovelHttpTransport {
  ClientNovelTransport(this.client);

  final SourceHttpClient client;

  @override
  Future<NovelHttpResponse> send(NovelHttpRequest request) async {
    final url = Uri.tryParse(request.url);
    if (url == null || !url.hasScheme || url.host.isEmpty) throw HttpInvalidUrlException(request.url);
    try {
      final response = await client.send(
        SourceHttpRequest(url: url, method: request.method, headers: request.headers, body: request.body),
        fetch: JsFetch.xhr,
        ensureSuccess: false,
      );
      return NovelHttpResponse(
        status: response.status,
        url: response.url.toString(),
        headers: response.headers,
        body: response.bytes,
      );
    } on HttpChallengeException catch (e) {
      return NovelHttpResponse(
        status: 403,
        url: e.url.toString(),
        headers: const {'content-type': 'text/html'},
        body: utf8.encode('<title>Just a moment...</title>'),
      );
    }
  }
}

import 'dart:convert';
import '../../l10n/l10n.dart';

/// A request for [SourceHttpClient].
class SourceHttpRequest {
  const SourceHttpRequest({
    required this.url,
    this.method = 'GET',
    this.headers = const {},
    this.body,
    this.timeout,
    this.followRedirects = true,
  });

  final Uri url;
  final String method;
  final Map<String, String> headers;
  final List<int>? body;

  /// The whole exchange's limit; null for the client's.
  final Duration? timeout;
  final bool followRedirects;

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final MapEntry(:key, :value) in headers.entries) {
      if (key.toLowerCase() == lower) return value;
    }
    return null;
  }

  SourceHttpRequest copyWith({Map<String, String>? headers, Uri? url}) => SourceHttpRequest(
        url: url ?? this.url,
        method: method,
        headers: headers ?? this.headers,
        body: body,
        timeout: timeout,
        followRedirects: followRedirects,
      );
}

/// A completed exchange.
class SourceHttpResponse {
  const SourceHttpResponse({
    required this.status,
    required this.url,
    required this.headers,
    this.setCookies = const [],
    required this.bytes,
  });

  final int status;

  /// The final URL after redirects.
  final Uri url;

  /// Lower-case names; repeated headers joined with ", "; `set-cookie` left out (see [setCookies]).
  final Map<String, String> headers;
  final List<String> setCookies;
  final List<int> bytes;

  bool get isSuccessful => status >= 200 && status < 300;

  /// The body in the charset the server named, else UTF-8 (malformed bytes replaced).
  String get text => decodeBody(bytes, headers['content-type']);

  Object? get json => jsonDecode(text);
}

/// Decodes [bytes] with the `charset` of [contentType]: Latin-1 family by name, UTF-8 otherwise.
String decodeBody(List<int> bytes, String? contentType, {String? charset}) {
  final name = (charset ??
          RegExp(r'charset=([^;\s]+)', caseSensitive: false).firstMatch(contentType ?? '')?.group(1) ??
          '')
      .replaceAll('"', '')
      .toLowerCase();
  if (const {'iso-8859-1', 'latin1', 'latin-1', 'windows-1252', 'cp1252', 'us-ascii', 'ascii'}.contains(name)) {
    return latin1.decode(bytes, allowInvalid: true);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// A status outside 200–299, worded as the iOS client does.
class HttpStatusException implements Exception {
  const HttpStatusException(this.code, this.url);
  final int code;
  final Uri url;

  @override
  String toString() => 'HTTP $code from ${url.host.isEmpty ? url : url.host}';
}

class HttpInvalidUrlException implements Exception {
  const HttpInvalidUrlException(this.url);
  final String url;

  @override
  String toString() => 'Invalid URL: $url';
}

class HttpTooLargeException implements Exception {
  const HttpTooLargeException();

  @override
  String toString() => 'response too large';
}

/// A bot check the app could not get past automatically: the UI offers "Open in WebView" at [url].
class HttpChallengeException implements Exception {
  const HttpChallengeException(this.url, [this.note = '']);
  final Uri url;

  /// What the last challenged request carried, once the WebView was used ([ChallengeNotes.note]).
  final String note;

  @override
  String toString() => '${currentL10n().coreCloudflareCheck(url.host.isEmpty ? currentL10n().coreTheSite : url.host)}$note';
}

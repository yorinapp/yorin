import '../runtime/source_resilience.dart';
import 'host_js_transport.dart' show JsCookieAccess;
import 'js_http.dart';

/// The shared resilience rules around a JS source's transport (the direct client, or the extension host on Android):
/// the host's rate-limit pause and challenge gate apply at this Dart call boundary, whichever client sends. After a
/// check clears, the retry carries the WebView's real User-Agent, and the cookies the WebView copied are sent by the
/// inner transport's own jar (the shared store, or the host's cookie manager).
class ResilientJsTransport implements JsHttpTransport, JsCookieAccess {
  ResilientJsTransport(this.inner, {SourceResilience? resilience}) : resilience = resilience ?? SourceResilience.shared;

  final JsHttpTransport inner;
  final SourceResilience resilience;

  @override
  Future<JsHttpResponse> send(JsHttpRequest request) => resilience.call<JsHttpResponse>(
        request.url,
        RequestKind.browse,
        (browserUserAgent) => inner.send(browserUserAgent == null ? request : _withUserAgent(request, browserUserAgent)),
        (r) => ResponseView(status: r.status, headers: r.headers, body: r.bytes),
        userAgent: request.header('User-Agent') ?? '',
      );

  static JsHttpRequest _withUserAgent(JsHttpRequest request, String userAgent) => JsHttpRequest(
        url: request.url,
        method: request.method,
        headers: {
          for (final MapEntry(:key, :value) in request.headers.entries)
            if (key.toLowerCase() != 'user-agent') key: value,
          'User-Agent': userAgent,
        },
        body: request.body,
        cookies: request.cookies,
      );

  @override
  Future<String> header(Uri url) async => switch (inner) {
        final JsCookieAccess access => access.header(url),
        _ => '',
      };

  @override
  Future<void> saveAll(Uri url, List<(String, String)> cookies) async {
    if (inner case final JsCookieAccess access) await access.saveAll(url, cookies);
  }
}

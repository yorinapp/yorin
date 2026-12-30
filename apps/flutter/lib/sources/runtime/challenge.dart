import 'browser_state.dart';
import 'cookie_store.dart';
import '../../l10n/l10n.dart';

/// Gets past a bot check (Cloudflare) by loading the page in a real browser until it hands out a clearance cookie.
/// The app implements it with the challenge WebView (F1 `WebView/`); the runtime only knows when to call it.
/// Mirrors J2K's `CloudflareInterceptor` and MangaKit's `ChallengeSolver`.
///
/// The house rule stands: the check is never solved automatically. An implementation shows the WebView to the user
/// (or reuses a session the user already passed) and, when the page is through, copies the browser's cookies for
/// [url]'s site into [cookies] and records its User-Agent in [userAgents].
abstract interface class ChallengeSolver {
  /// Loads [url] with [userAgent] until a new clearance cookie is set; returns whether it succeeded.
  Future<bool> solve(Uri url, {required String userAgent, required CookieStore cookies, WebViewUserAgents? userAgents});
}

/// Sends a request from inside the in-app browser (a hidden WebView with the browser's cookie store), for sites whose
/// Cloudflare clearance only works there. The user still passes the check in the visible WebView; this only reuses
/// that browser session. The app implements it; the runtime decides when to use it ([BrowserRoute]).
abstract interface class BrowserTransport {
  /// Fetches [request]'s URL from a page at the first of its origins that works. Throws [BrowserTransportException].
  Future<BrowserResponse> send(BrowserRequest request);
}

class BrowserRequest {
  const BrowserRequest({
    required this.url,
    this.method = 'GET',
    this.headers = const {},
    this.body,
    required this.origins,
    this.referrer,
    this.userAgent,
    this.timeout = const Duration(seconds: 30),
  });

  final Uri url;
  final String method;

  /// Headers a page's `fetch` may set ([BrowserRoute.browserHeaders]).
  final Map<String, String> headers;
  final List<int>? body;

  /// Pages to fetch from, in order of preference: the next is tried when a fetch from one fails outright.
  final List<Uri> origins;

  /// Sent as the request's `Referer` when it is on the page's origin.
  final String? referrer;

  /// The browser's User-Agent for the site, which its clearance cookie is tied to.
  final String? userAgent;
  final Duration timeout;
}

class BrowserResponse {
  const BrowserResponse({required this.status, required this.url, required this.headers, required this.body});
  final int status;
  final Uri url;

  /// Lower-case names.
  final Map<String, String> headers;
  final List<int> body;
}

enum BrowserFailure { challenge, failed, timedOut }

class BrowserTransportException implements Exception {
  const BrowserTransportException(this.kind, [this.message = '']);
  final BrowserFailure kind;
  final String message;

  @override
  String toString() => switch (kind) {
        BrowserFailure.challenge => currentL10n().coreBrowserChallenge,
        BrowserFailure.failed => currentL10n().coreBrowserFailed(message),
        BrowserFailure.timedOut => currentL10n().coreBrowserTimedOut,
      };
}

/// When a request goes through the browser, and how. Pure, so the decisions are testable (MangaKit `BrowserRoute`).
abstract final class BrowserRoute {
  /// Straight to the browser: the host was routed before.
  static bool startsInBrowser(String host, {BrowserRouting? routing, required bool hasTransport}) =>
      hasTransport && (routing?.isRouted(host) ?? false);

  /// After a direct request was challenged: only once the user has opened the site in the WebView (its User-Agent
  /// was recorded), since before that the browser has no clearance either.
  static bool retriesInBrowser(String host, {WebViewUserAgents? userAgents, required bool hasTransport}) =>
      hasTransport && userAgents?.userAgent(host) != null;

  /// Pages to fetch [url] from: a host on the source's own site is asked from the site's main origin first, then from
  /// its own origin; another site's host from its own origin only.
  static List<Uri> origins(Uri url, Uri? site) {
    final own = origin(url);
    if (own == null) return const [];
    final main = site == null ? null : origin(site);
    if (main == null || main == own || site == null) return [own];
    if (!sameSite(url.host.toLowerCase(), site.host.toLowerCase())) return [own];
    return [main, own];
  }

  /// One host is the other or a subdomain of it, ignoring a leading `www.`.
  static bool sameSite(String first, String second) {
    String bare(String host) => host.startsWith('www.') ? host.substring(4) : host;
    final a = bare(first);
    final b = bare(second);
    return a == b || a.endsWith('.$b') || b.endsWith('.$a');
  }

  /// `scheme://host[:port]/`.
  static Uri? origin(Uri url) {
    if (url.scheme.isEmpty || url.host.isEmpty) return null;
    return Uri.parse('${url.scheme}://${url.host}${url.hasPort ? ':${url.port}' : ''}/');
  }

  /// Headers a page's `fetch` cannot set (the browser sets them itself, or drops the request).
  static const forbiddenHeaders = {
    'accept-charset', 'accept-encoding', 'access-control-request-headers', 'access-control-request-method',
    'connection', 'content-length', 'cookie', 'cookie2', 'date', 'dnt', 'expect', 'host', 'keep-alive', 'origin',
    'referer', 'set-cookie', 'te', 'trailer', 'transfer-encoding', 'upgrade', 'user-agent', 'via',
  };

  static Map<String, String> browserHeaders(Map<String, String> headers) => {
        for (final MapEntry(:key, :value) in headers.entries)
          if (!forbiddenHeaders.contains(key.toLowerCase()) &&
              !key.toLowerCase().startsWith('sec-') &&
              !key.toLowerCase().startsWith('proxy-'))
            key: value,
      };
}

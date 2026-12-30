/// The in-app browser service (iOS `App/WebView/WebView.swift`, J2K's `WebViewActivity`): a site in a visible
/// WebView with back, forward, reload, share and open in the system browser. When a source hits a Cloudflare
/// check, this is where the user passes it: when the page closes, the WebView's cookies (`cf_clearance`) and its
/// User-Agent are handed to the sources' HTTP client, and only then does the caller retry.
///
/// This file is the platform-independent part: the interface, the cookie rules, the clearance check and the loop
/// guard, all unit-tested. The `webview_flutter` implementation (and its Cupertino page) is
/// `webview/webview_flutter_service.dart.pending` until the dependency is added to pubspec.yaml.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// `CloudflareChallenge.clearanceCookie`.
const cloudflareClearanceCookie = 'cf_clearance';

/// A cookie as the browser holds it.
@immutable
class WebCookie {
  const WebCookie({
    required this.name,
    required this.value,
    required this.domain,
    this.path = '/',
    this.secure = false,
    this.httpOnly = false,
    this.expires,
    this.partitioned = false,
  });

  final String name;
  final String value;

  /// `.example.com` or `example.com`.
  final String domain;
  final String path;
  final bool secure;
  final bool httpOnly;
  final DateTime? expires;

  /// Kept in a storage partition (CHIPS `Partitioned`), which only that partition's pages see.
  final bool partitioned;

  /// `https://<domain><path>`: a page the cookie applies to.
  Uri get siteUri => Uri(scheme: 'https', host: domain.startsWith('.') ? domain.substring(1) : domain, path: path);

  /// The cookie with only the attributes the sources' cookie jar needs to send it: no partition, which would keep
  /// it from being sent with ordinary requests (`CookieSync.plain`).
  WebCookie get plain => WebCookie(
        name: name,
        value: value,
        domain: domain,
        path: path,
        secure: secure,
        httpOnly: httpOnly,
        expires: expires,
      );

  @override
  bool operator ==(Object other) =>
      other is WebCookie &&
      other.name == name &&
      other.value == value &&
      other.domain == domain &&
      other.path == path &&
      other.partitioned == partitioned;

  @override
  int get hashCode => Object.hash(name, value, domain, path, partitioned);
}

/// Whether a cookie domain (`.example.com` or `example.com`) applies to [host] (`CookieSync.matches`).
bool cookieDomainMatches(String domain, {required String host}) {
  final bare = domain.startsWith('.') ? domain.substring(1) : domain;
  return host == bare || host.endsWith('.$bare');
}

/// Whether the browser holds a clearance it did not have when the check opened (`ClearanceCheck`). An old, expired
/// `cf_clearance` must not count as passing: only a value the site sets during this visit does.
abstract final class ClearanceCheck {
  static Set<String> values(Iterable<WebCookie> cookies, {required String host}) => {
        for (final cookie in cookies)
          if (cookie.name == cloudflareClearanceCookie && cookieDomainMatches(cookie.domain, host: host)) cookie.value,
      };

  static bool hasNewClearance(Iterable<WebCookie> cookies, {required String host, required Set<String> stale}) =>
      values(cookies, host: host).difference(stale).isNotEmpty;
}

/// The Cloudflare page closes itself once the check passes, but only once per host a minute: when the source is
/// still blocked right after, closing would reopen the page at once, over and over (`ChallengeLoopGuard`).
class ChallengeLoopGuard {
  static const window = Duration(seconds: 60);

  final Map<String, DateTime> _lastAutoClose = {};

  bool mayAutoClose(String host, {required DateTime now}) {
    final last = _lastAutoClose[host];
    if (last != null && now.difference(last) < window) return false;
    _lastAutoClose[host] = now;
    return true;
  }
}

/// The sources' cookie store (the HTTP client's jar, `HTTPCookieStorage.shared` on iOS).
abstract interface class SourceCookieJar {
  /// Cookies the sources would send now.
  Future<List<WebCookie>> all();

  /// Stores [cookies] so requests to their sites send them; replaces a cookie with the same name, domain and path.
  Future<void> save(List<WebCookie> cookies);

  /// Removes one cookie.
  Future<void> delete(WebCookie cookie);
}

/// The User-Agent the sources send per host, so their requests look like the browser that passed the check
/// (`WebViewUserAgents`).
abstract interface class UserAgentRegistry {
  void set(String userAgent, {required String host});
}

/// Copies cookies between the browser's store and the sources' jar, so a check passed in a WebView counts for the
/// extension's requests too (`CookieSync`).
class CookieSync {
  CookieSync(this.jar);
  final SourceCookieJar jar;

  /// Copies [cookies] into the jar and returns the domains of the clearance cookies among them.
  Future<List<String>> copy(List<WebCookie> cookies) async {
    // A cookie copied with a storage partition is kept but never sent, and it hides a plain copy of the same
    // cookie set later; such copies are useless to the sources, so they go first.
    for (final stale in await jar.all()) {
      if (stale.partitioned) await jar.delete(stale);
    }
    final clearanceDomains = <String>[];
    for (final cookie in cookies) {
      await jar.save([cookie.plain]);
      if (cookie.name == cloudflareClearanceCookie) clearanceDomains.add(cookie.domain);
    }
    return clearanceDomains;
  }

  /// Names of [cookies] the jar would not hand out for their site (what a source's request would be missing).
  Future<List<String>> missing(List<WebCookie> cookies) async {
    final stored = await jar.all();
    return [
      for (final cookie in cookies)
        if (!stored.any(
          (s) =>
              s.name == cookie.name &&
              s.value == cookie.value &&
              cookieDomainMatches(s.domain, host: cookie.siteUri.host),
        ))
          cookie.name,
    ];
  }
}

/// What the in-app browser hands to the sources when it closes (`WebViewHandOff`).
class WebViewHandOff {
  WebViewHandOff({required this.sync, required this.userAgents, this.onCleared});
  final CookieSync sync;
  final UserAgentRegistry userAgents;

  /// Called with each host that now holds a new clearance, so waiting requests go on (the challenge gate).
  final void Function(String host)? onCleared;

  /// Copies the WebView's cookies into the sources' jar and records its User-Agent for the sites it showed.
  Future<void> toSources({
    required List<String> hosts,
    required String? userAgent,
    required List<WebCookie> browserCookies,
  }) async {
    final clearanceDomains = await sync.copy(browserCookies);
    if (clearanceDomains.isNotEmpty) {
      for (final host in hosts) {
        onCleared?.call(host);
      }
    }
    if (userAgent == null || userAgent.isEmpty) return;
    // The clearance covers its cookie's domain and subdomains (an API host such as api.example.com), so the
    // User-Agent has to as well.
    final domains = clearanceDomains.map((d) => d.startsWith('.') ? d.substring(1) : d);
    for (final host in {...hosts, ...domains}) {
      userAgents.set(userAgent, host: host);
    }
  }
}

/// A page to show in the in-app browser.
@immutable
class WebPage {
  const WebPage(this.url);
  final Uri url;

  /// The site to open for a Cloudflare check: the root of the host that showed it (the failing request is often
  /// an API address, which is no page to look at). Null when [challengeUrl] has no scheme or host.
  static WebPage? challenge(Uri challengeUrl) {
    if (!challengeUrl.hasScheme || challengeUrl.host.isEmpty) return null;
    return WebPage(Uri(scheme: challengeUrl.scheme, host: challengeUrl.host, path: '/'));
  }

  @override
  bool operator ==(Object other) => other is WebPage && other.url == url;
  @override
  int get hashCode => url.hashCode;
}

/// How the browser closed.
@immutable
class WebViewResult {
  const WebViewResult({this.passedChallenge = false, this.userAgent, this.cookies = const [], this.finalUrl});

  /// A new clearance cookie appeared while the page was open.
  final bool passedChallenge;
  final String? userAgent;
  final List<WebCookie> cookies;
  final Uri? finalUrl;
}

/// Opens the in-app browser, a full-screen page with a Done button, and returns when it closes.
abstract interface class WebViewService {
  /// Shows [page]. With [watchClearance] the page watches for a new `cf_clearance` for the page's host and closes
  /// itself once the check passes (if [ChallengeLoopGuard] allows); the cookies and User-Agent have already gone
  /// to the sources through [WebViewHandOff] when this completes, so the caller can retry.
  Future<WebViewResult> open(WebPage page, {bool watchClearance = false});
}

/// Where no WebView exists (tests, desktop before it gets one): completes at once with nothing.
class UnavailableWebViewService implements WebViewService {
  const UnavailableWebViewService();
  @override
  Future<WebViewResult> open(WebPage page, {bool watchClearance = false}) async => const WebViewResult();
}

final webViewServiceProvider = Provider<WebViewService>((ref) => const UnavailableWebViewService());
final challengeLoopGuardProvider = Provider<ChallengeLoopGuard>((ref) => ChallengeLoopGuard());

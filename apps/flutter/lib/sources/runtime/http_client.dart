import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../js/js_http.dart';
import '../js/network_guard.dart';
import 'browser_state.dart';
import 'challenge.dart';
import 'cloudflare.dart';
import 'cookie_store.dart';
import 'user_ca_trust.dart';
import 'http_models.dart';
import 'network_options.dart';
import 'rate_limit.dart';
import 'platform_user_agent.dart';
import 'source_resilience.dart';
import '../../domain/resilience/resilience_rules.dart' show OutcomeKind;
import '../../l10n/l10n.dart';

export 'http_models.dart';

/// HTTP for sources: the Dart port of MangaKit's `HTTPClient` (which replaces OkHttp plus keiyoushi's `get`/`post`,
/// `rateLimit` and `addCookie` helpers), on dio.
///
/// - **Cookies** live in one [CookieStore], shared with the challenge WebView, so clearance cookies it copies in are
///   sent. The client attaches and stores cookies itself, `Set-Cookie` on redirects included.
/// - **Redirects** are followed here, one hop at a time, so the [NetworkGuard] (when set) checks every hop.
/// - **Rate limits** are per client, like upstream's per-source `OkHttpClient`.
/// - **Headers**: [defaultHeaders] (with the User-Agent) apply to every request; headers on a request win. After the
///   user opened a site in the WebView, its User-Agent replaces the default one there.
/// - **Cloudflare**: a challenged answer goes to the [ChallengeSolver] (the WebView hand-off) once, then is retried;
///   without a solver it throws [HttpChallengeException]. Hosts whose clearance only works inside the browser are sent
///   through the [BrowserTransport].
class SourceHttpClient {
  SourceHttpClient({
    Dio? dio,
    CookieStore? cookies,
    String? userAgent,
    Map<String, String> headers = const {},
    List<RateLimitRule> rateLimits = const [],
    this.cookieRules = const [],
    this.site,
    this.acceptLanguage = 'en-US,en;q=0.9',
    this.challengeSolver,
    this.browserUserAgents,
    this.browserTransport,
    BrowserRouting? browserRouting,
    this.networkGuard,
    ChallengeNotes? notes,
    this.timeout = const Duration(seconds: 30),
    this.maxRedirects = 10,
    this.maxBytes,
    SourceResilience? resilience,
  })  : _dio = dio ?? sharedDio,
        cookies = cookies ?? CookieStore.memory(),
        browserRouting = browserTransport == null ? browserRouting : browserRouting ?? BrowserRouting.memory(),
        notes = notes ?? ChallengeNotes.shared,
        // ignore: prefer_initializing_formals
        _userAgent = userAgent,
        // ignore: prefer_initializing_formals
        _headers = headers,
        resilience = resilience ?? SourceResilience.shared,
        _rateLimiter = RateLimiter(rateLimits) {
    for (final rule in cookieRules) {
      this.cookies.setAll(rule.cookies().entries.map((e) => (e.key, e.value)), domain: rule.domain);
    }
  }

  /// The User-Agent the platform's WebView sends (Safari on iPhone on iOS, Chrome on Android), so client and WebView
  /// match before any check: clearance cookies are tied to it. See [PlatformUserAgent].
  static String get defaultUserAgent => PlatformUserAgent.value;

  /// One connection pool for every source.
  static final sharedDio = Dio()
    ..httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => UserCaTrust.newClient()..connectionFactory = NetworkOptions.connect,
    );

  final Dio _dio;
  final CookieStore cookies;
  final String? _userAgent;
  final Map<String, String> _headers;
  final SourceResilience resilience;

  /// This client's User-Agent: the one it was given, else Settings > Advanced > Default user agent (Android), else
  /// the platform WebView's.
  String get userAgent {
    if (_userAgent != null) return _userAgent;
    final custom = NetworkOptions.userAgent.trim();
    return custom.isNotEmpty ? custom : defaultUserAgent;
  }

  Map<String, String> get defaultHeaders => {'User-Agent': userAgent, ..._headers};
  final List<CookieRule> cookieRules;

  /// The source's base URL: the page browser-style requests come from, unless they say otherwise.
  final Uri? site;
  final String acceptLanguage;
  final ChallengeSolver? challengeSolver;
  final WebViewUserAgents? browserUserAgents;
  final BrowserTransport? browserTransport;
  final BrowserRouting? browserRouting;

  /// Set for clients that fetch addresses a third party chose (novel plugins, media scripts): refused on the URL and
  /// every redirect hop. Manga sources and user-added servers leave it null.
  final NetworkGuard? networkGuard;
  final ChallengeNotes notes;
  final Duration timeout;
  final int maxRedirects;

  /// A body cap; null for none.
  final int? maxBytes;
  final RateLimiter _rateLimiter;

  /// Sends [request] and returns the whole response.
  ///
  /// [fetch] adds the headers a browser would send for that kind of request. [extraCookies] override stored ones and
  /// are stored for the request's host (upstream's `addCookie`, for script cookie rules). [rateLimit] is an extra
  /// limiter to wait for. With [ensureSuccess] (the default) a status outside 200–299 throws
  /// [HttpStatusException].
  Future<SourceHttpResponse> send(
    SourceHttpRequest request, {
    JsFetch? fetch,
    List<(String, String)> extraCookies = const [],
    RateLimiter? rateLimit,
    bool ensureSuccess = true,
    RequestKind kind = RequestKind.browse,
  }) async {
    final url = request.url;
    if (!url.hasScheme || url.host.isEmpty) throw HttpInvalidUrlException(url.toString());
    await networkGuard?.check(url);
    await resilience.beforeRequest(url, kind);
    await _rateLimiter.acquire(url);
    await rateLimit?.acquire(url);
    if (extraCookies.isNotEmpty) cookies.setAll(extraCookies, domain: url.host);

    final headers = {...request.headers};
    if (fetch != null) {
      fetch.apply(
        JsHttpRequest(url: url, method: request.method, headers: headers),
        site: site,
        acceptLanguage: acceptLanguage,
      );
    }
    final prepared = request.copyWith(headers: prepare(url, headers, overriding: extraCookies));
    final host = url.host;

    var triedBrowser = false;
    if (BrowserRoute.startsInBrowser(host, routing: browserRouting, hasTransport: browserTransport != null)) {
      triedBrowser = true;
      final response = await _sendInBrowser(prepared);
      if (response != null) return _finish(response, ensureSuccess);
    }

    var response = await perform(prepared);
    var outcome = resilience.outcomeOf(_view(response));
    if (outcome.kind == OutcomeKind.rateLimited) {
      // Pause the host; a download waits it out and goes once more, anything else fails with the seconds left.
      final wait = resilience.afterResponse(url, kind, 1, outcome, throwOnFailure: ensureSuccess);
      if (wait != null) {
        await Future<void>.delayed(wait);
        response = await perform(prepared);
        outcome = resilience.outcomeOf(_view(response));
        if (outcome.kind == OutcomeKind.rateLimited) {
          resilience.afterResponse(url, kind, 2, outcome, throwOnFailure: ensureSuccess);
        }
      }
    }
    if (outcome.kind == OutcomeKind.blocked && ensureSuccess) throw SourceBlockedException(url);
    final challenged = outcome.kind == OutcomeKind.challenge;
    if (triedBrowser && !challenged) browserRouting?.unroute(host);

    if (challenged) {
      if (challengeSolver == null) {
        notes.record(
          host: host,
          hadClearance: (prepared.header('Cookie') ?? '').contains('${CloudflareChallenge.clearanceCookie}='),
          browserUserAgent: browserUserAgents?.userAgent(host) != null,
        );
      }
      final retries = BrowserRoute.retriesInBrowser(
        host,
        userAgents: browserUserAgents,
        hasTransport: browserTransport != null,
      );
      if (!triedBrowser && retries) {
        final viaBrowser = await _sendInBrowser(prepared);
        if (viaBrowser != null) {
          browserRouting?.route(host);
          return _finish(viaBrowser, ensureSuccess);
        }
      }
      response = await _solveChallenge(request.copyWith(headers: headers), extraCookies);
    }
    return _finish(response, ensureSuccess);
  }

  Future<SourceHttpResponse> get(
    Uri url, {
    Map<String, String> headers = const {},
    JsFetch? fetch,
    bool ensureSuccess = true,
  }) =>
      send(SourceHttpRequest(url: url, headers: headers), fetch: fetch, ensureSuccess: ensureSuccess);

  Future<SourceHttpResponse> post(
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    String? contentType,
    bool ensureSuccess = true,
  }) =>
      send(
        SourceHttpRequest(
          url: url,
          method: 'POST',
          headers: {...headers, 'Content-Type': ?contentType},
          body: body,
        ),
        ensureSuccess: ensureSuccess,
      );

  /// POSTs [fields] as `application/x-www-form-urlencoded`, in order.
  Future<SourceHttpResponse> postForm(
    Uri url, {
    Map<String, String> headers = const {},
    required List<(String, String)> fields,
    bool ensureSuccess = true,
  }) =>
      post(
        url,
        headers: headers,
        body: utf8.encode([for (final (k, v) in fields) '${formEncode(k)}=${formEncode(v)}'].join('&')),
        contentType: 'application/x-www-form-urlencoded',
        ensureSuccess: ensureSuccess,
      );

  /// Default headers, the browser's User-Agent for the host, and the `Cookie` header: stored cookies, overridden by a
  /// `Cookie` header already on the request, overridden in turn by cookie rules and [overriding].
  Map<String, String> prepare(Uri url, Map<String, String> headers, {List<(String, String)> overriding = const []}) {
    final out = {...headers};
    bool has(String name) => out.keys.any((k) => k.toLowerCase() == name.toLowerCase());
    if (!has('User-Agent')) {
      final browser = browserUserAgents?.userAgent(url.host);
      if (browser != null) out['User-Agent'] = browser;
    }
    for (final MapEntry(:key, :value) in defaultHeaders.entries) {
      if (has(key)) continue;
      out[key] = value;
    }
    final pairs = <String, String>{};
    for (final cookie in cookies.cookiesFor(url)) {
      pairs.putIfAbsent(cookie.name, () => cookie.value);
    }
    final existingKey = out.keys.where((k) => k.toLowerCase() == 'cookie').firstOrNull;
    if (existingKey != null) {
      for (final part in out.remove(existingKey)!.split(';')) {
        final eq = part.indexOf('=');
        final name = (eq < 0 ? part : part.substring(0, eq)).trim();
        if (name.isNotEmpty) pairs[name] = eq < 0 ? '' : part.substring(eq + 1).trim();
      }
    }
    for (final rule in cookieRules) {
      if (!rule.appliesTo(url)) continue;
      final values = rule.cookies();
      cookies.setAll(values.entries.map((e) => (e.key, e.value)), domain: rule.domain);
      pairs.addAll(values);
      break;
    }
    for (final (name, value) in overriding) {
      pairs[name] = value;
    }
    if (pairs.isNotEmpty) out['Cookie'] = [for (final e in pairs.entries) '${e.key}=${e.value}'].join('; ');
    return out;
  }

  /// One exchange with redirects followed (each hop guarded, cookies stored and re-attached), within [timeout].
  Future<SourceHttpResponse> perform(SourceHttpRequest request) {
    final cancel = CancelToken();
    final limit = request.timeout ?? timeout;
    return _perform(request, cancel).timeout(
      limit,
      onTimeout: () {
        cancel.cancel('timeout');
        throw TimeoutException(currentL10n().coreNoAnswerFrom(request.url.host), limit);
      },
    );
  }

  Future<SourceHttpResponse> _perform(SourceHttpRequest request, CancelToken cancel) async {
    var url = request.url;
    var method = request.method;
    var body = request.body;
    final headers = {...request.headers};
    for (var hop = 0;; hop++) {
      if (hop > 0) await networkGuard?.check(url);
      NetworkOptions.logRequest(method, url, headers);
      final response = await _dio.requestUri<ResponseBody>(
        url,
        cancelToken: cancel,
        data: body == null ? null : Uint8List.fromList(body),
        options: Options(
          method: method,
          headers: headers,
          followRedirects: false,
          validateStatus: (_) => true,
          responseType: ResponseType.stream,
        ),
      );
      final status = response.statusCode ?? 0;
      final setCookies = response.headers.map['set-cookie'] ?? const <String>[];
      cookies.saveFromResponse(url, setCookies);
      final responseHeaders = <String, String>{
        for (final MapEntry(:key, :value) in response.headers.map.entries)
          if (value.isNotEmpty && key.toLowerCase() != 'set-cookie') key.toLowerCase(): value.join(', '),
      };
      final location = responseHeaders['location'];
      if (request.followRedirects && const {301, 302, 303, 307, 308}.contains(status) && location != null) {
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
        // The cookie header was built for the old URL.
        headers.removeWhere((k, _) => k.toLowerCase() == 'cookie');
        final cookieHeader = cookies.header(next);
        if (cookieHeader.isNotEmpty) headers['Cookie'] = cookieHeader;
        url = next;
        continue;
      }
      return SourceHttpResponse(
        status: status,
        url: url,
        headers: responseHeaders,
        setCookies: setCookies,
        bytes: await _read(response.data),
      );
    }
  }

  Future<List<int>> _read(ResponseBody? body) async {
    if (body == null) return const [];
    final out = BytesBuilder(copy: false);
    await for (final chunk in body.stream) {
      out.add(chunk);
      final cap = maxBytes;
      if (cap != null && out.length > cap) throw const HttpTooLargeException();
    }
    return out.takeBytes();
  }

  ResponseView _view(SourceHttpResponse response) =>
      ResponseView(status: response.status, headers: response.headers, body: response.bytes);

  /// Gets past a check through the host's gate (hidden WebView, then the sheet, one check at a time), then retries
  /// once. Without a solver the check is the answer.
  Future<SourceHttpResponse> _solveChallenge(SourceHttpRequest request, List<(String, String)> extraCookies) async {
    final url = request.url;
    final solver = challengeSolver;
    if (solver == null && resilience.hidden == null) throw HttpChallengeException(url, notes.note(url.host));
    final userAgent = request.header('User-Agent') ?? this.userAgent;
    final sent = prepare(url, request.headers, overriding: extraCookies);
    final used = _clearanceIn(sent['Cookie']);
    // Another request's check may have granted a clearance while this one was in flight: just go again.
    final current = cookies.cookiesFor(url).where((c) => c.name == CloudflareChallenge.clearanceCookie).firstOrNull?.value;
    final alreadyGranted = current != null && current != used;
    if (!alreadyGranted) {
      await resilience.handleChallenge(url, userAgent: userAgent, sheet: solver, cookies: cookies, userAgents: browserUserAgents);
    }
    final retry = await perform(request.copyWith(headers: prepare(url, request.headers, overriding: extraCookies)));
    if (resilience.outcomeOf(_view(retry)).kind == OutcomeKind.challenge) {
      try {
        await resilience.handleChallenge(url, userAgent: userAgent, retried: true, sheet: solver, cookies: cookies);
      } on ChallengeDismissedException {
        // Counted as unsolved: the cooldown has started.
      }
      throw ChallengeDismissedException(url);
    }
    return retry;
  }

  static String? _clearanceIn(String? cookieHeader) {
    for (final part in (cookieHeader ?? '').split(';')) {
      final p = part.trim();
      if (p.startsWith('${CloudflareChallenge.clearanceCookie}=')) return p.substring(CloudflareChallenge.clearanceCookie.length + 1);
    }
    return null;
  }

  /// Sends [prepared] from inside the in-app browser; null when the browser could not make the request at all.
  /// Throws [HttpChallengeException] when the browser is challenged too.
  Future<SourceHttpResponse?> _sendInBrowser(SourceHttpRequest prepared) async {
    final transport = browserTransport;
    if (transport == null) return null;
    final url = prepared.url;
    final host = url.host;
    try {
      final response = await transport.send(BrowserRequest(
        url: url,
        method: prepared.method,
        headers: BrowserRoute.browserHeaders(prepared.headers),
        body: prepared.body,
        origins: BrowserRoute.origins(url, site),
        referrer: prepared.header('Referer'),
        userAgent: browserUserAgents?.userAgent(host),
        timeout: prepared.timeout ?? timeout,
      ));
      if (CloudflareChallenge.isChallengeResponse(response.status, response.headers)) {
        notes.recordBrowserFetch(host: host, outcome: 'challenged in the browser too');
        throw HttpChallengeException(url, notes.note(host));
      }
      notes.recordBrowserFetch(host: host);
      return SourceHttpResponse(status: response.status, url: response.url, headers: response.headers, bytes: response.body);
    } on BrowserTransportException catch (e) {
      if (e.kind == BrowserFailure.challenge) {
        notes.recordBrowserFetch(host: host, outcome: "the browser's page is challenged");
        throw HttpChallengeException(url, notes.note(host));
      }
      notes.recordBrowserFetch(host: host, outcome: e.toString());
      return null;
    }
  }

  SourceHttpResponse _finish(SourceHttpResponse response, bool ensureSuccess) {
    if (ensureSuccess && !response.isSuccessful) throw HttpStatusException(response.status, response.url);
    return response;
  }

  /// `application/x-www-form-urlencoded` as OkHttp's `FormBody`: ASCII letters, digits and `-._*` stay, space is `+`.
  static String formEncode(String text) {
    final out = StringBuffer();
    for (final byte in utf8.encode(text)) {
      final c = String.fromCharCode(byte);
      if (RegExp(r'[A-Za-z0-9\-._*]').hasMatch(c)) {
        out.write(c);
      } else if (byte == 0x20) {
        out.write('+');
      } else {
        out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }
}

/// Cookies added to every request for [domain] and its subdomains (keiyoushi's `addCookie`). [cookies] is read on
/// each request, so values can come from settings.
class CookieRule {
  CookieRule({required this.domain, required this.cookies});

  CookieRule.fixed({required String domain, required Map<String, String> values})
      : this(domain: domain, cookies: () => values);

  final String domain;
  final Map<String, String> Function() cookies;

  bool appliesTo(Uri url) => url.host == domain || url.host.endsWith('.$domain');
}

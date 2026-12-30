import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../js/js_http.dart';
import '../js/js_sources_provider.dart';
import '../js/network_guard.dart';
import 'aix/aix_runtime.dart';
import 'aix/method_channel_aix_runtime.dart';
import 'browser_state.dart';
import 'challenge.dart';
import 'cookie_store.dart';
import 'http_client.dart';
import 'json_file_store.dart';
import 'source_resilience.dart';
import 'suwayomi/suwayomi_rules.dart';
import 'yorin_server/yorin_server_client.dart';

/// `<app support>/source-runtime`: cookies, WebView User-Agents and routed hosts.
final sourceRuntimeDirectoryProvider = FutureProvider<Directory>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  return Directory(p.join(root.path, 'source-runtime'));
});

/// The one cookie store every source transport and the challenge WebView share (iOS `HTTPCookieStorage.shared`).
final cookieStoreProvider = FutureProvider<CookieStore>((ref) async {
  final directory = await ref.watch(sourceRuntimeDirectoryProvider.future);
  return CookieStore(JsonFileStore(File(p.join(directory.path, 'cookies.json'))));
});

final _browserStateStoreProvider = FutureProvider<JsonFileStore>((ref) async {
  final directory = await ref.watch(sourceRuntimeDirectoryProvider.future);
  return JsonFileStore(File(p.join(directory.path, 'browser.json')));
});

/// The WebView's User-Agent per site, recorded when the user passes a check there.
final webViewUserAgentsProvider = FutureProvider<WebViewUserAgents>(
  (ref) async => WebViewUserAgents(await ref.watch(_browserStateStoreProvider.future)),
);

/// Hosts whose requests go through the in-app browser.
final browserRoutingProvider = FutureProvider<BrowserRouting>(
  (ref) async => BrowserRouting(await ref.watch(_browserStateStoreProvider.future)),
);

/// The challenge WebView hand-off. Null until the app's WebView (F1 `WebView/`) overrides it; without it a
/// challenged request throws [HttpChallengeException] and the UI offers "Open in WebView".
final challengeSolverProvider = Provider<ChallengeSolver?>((ref) => null);

/// The hidden WebView that tries a check first (10 s). Null until the app's WebView overrides it.
final hiddenChallengeSolverProvider = Provider<HiddenChallengeSolver?>((ref) => null);

/// The shared resilience rules (rate-limit pause, challenge gate), wired to the app's WebView solvers and cookie
/// store. Every source transport reads it, so the wiring is in place before a request goes out.
final sourceResilienceProvider = Provider<SourceResilience>((ref) {
  final resilience = SourceResilience.shared;
  resilience
    ..hidden = ref.watch(hiddenChallengeSolverProvider)
    ..sheet = ref.watch(challengeSolverProvider)
    ..cookies = ref.watch(cookieStoreProvider).value
    ..userAgents = ref.watch(webViewUserAgentsProvider).value;
  return resilience;
});

/// Requests sent from inside the in-app browser. Null until the app's WebView overrides it.
final browserTransportProvider = Provider<BrowserTransport?>((ref) => null);

/// `Accept-Language` from the device's languages.
final acceptLanguageProvider = Provider<String>(
  (ref) => acceptLanguageHeader([for (final locale in PlatformDispatcher.instance.locales) locale.toLanguageTag()]),
);

/// Builds clients that share the cookie store, the WebView state, the challenge hand-off and the browser transport.
class SourceHttpClients {
  SourceHttpClients({
    required this.cookies,
    required this.userAgents,
    required this.routing,
    required this.acceptLanguage,
    this.challengeSolver,
    this.browserTransport,
  });

  final CookieStore cookies;
  final WebViewUserAgents userAgents;
  final BrowserRouting routing;
  final String acceptLanguage;
  final ChallengeSolver? challengeSolver;
  final BrowserTransport? browserTransport;

  /// A client for one source. [guarded] refuses local and private addresses (for scripts that choose their own
  /// addresses: novel plugins, media sources).
  SourceHttpClient client({
    Uri? site,
    Map<String, String> headers = const {},
    String? userAgent,
    bool guarded = false,
    int? maxBytes,
    Duration timeout = const Duration(seconds: 30),
  }) =>
      SourceHttpClient(
        cookies: cookies,
        site: site,
        headers: headers,
        userAgent: userAgent,
        acceptLanguage: acceptLanguage,
        challengeSolver: challengeSolver,
        browserUserAgents: userAgents,
        browserTransport: browserTransport,
        browserRouting: routing,
        networkGuard: guarded ? NetworkGuard() : null,
        maxBytes: maxBytes,
        timeout: timeout,
      );
}

final sourceHttpClientsProvider = FutureProvider<SourceHttpClients>((ref) async {
  ref.watch(sourceResilienceProvider);
  return SourceHttpClients(
      cookies: await ref.watch(cookieStoreProvider.future),
      userAgents: await ref.watch(webViewUserAgentsProvider.future),
      routing: await ref.watch(browserRoutingProvider.future),
      acceptLanguage: ref.watch(acceptLanguageProvider),
      challengeSolver: ref.watch(challengeSolverProvider),
      browserTransport: ref.watch(browserTransportProvider),
    );
});

/// The cookie jar for the JS manga host, on the shared store (wire into `jsTransportProvider`).
final sharedJsCookieJarProvider = FutureProvider<SharedJsCookieJar>(
  (ref) async => SharedJsCookieJar(await ref.watch(cookieStoreProvider.future)),
);

/// Checks Yorin servers.
final yorinServerClientProvider = Provider<YorinServerClient>((ref) => YorinServerClient());

/// Suwayomi cover auth by server (filled by the servers feature from secure storage).
final suwayomiImageAuthProvider = Provider<SuwayomiImageAuth>((ref) => SuwayomiImageAuth.shared);

/// Aidoku WASM sources behind the `yorin/aix` channel: the `yorin_aix` plugin (MangaKit's AixRuntime) on iOS, and on
/// Android the `yorin_extensions` plugin (`AidokuChannel`, the native app's `libyorin_aidoku_jni.so` engine).
final aixRuntimeProvider = Provider<AixRuntime>(
  (ref) => !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android)
      ? const MethodChannelAixRuntime()
      : const UnavailableAixRuntime(),
);

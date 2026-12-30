import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart' show RenderBox;
import 'package:flutter/widgets.dart' show BuildContext, Offset;
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:url_launcher/url_launcher.dart';

import '../data/db/providers.dart';
import '../data/db/repositories/chapter_repository.dart';
import '../data/db/repositories/history_repository.dart';
import '../features/details/details_hooks.dart';
import '../features/recents/recents_logic.dart';
import '../features/search/media/real_media_search_service.dart';
import '../sources/js/js_sources_provider.dart' show jsCloudflareSolverProvider, jsWebViewRunnerProvider;
import '../sources/runtime/browser_state.dart';
import '../sources/runtime/challenge.dart';
import '../sources/runtime/source_resilience.dart';
import 'services/plugins/webview_hidden_challenge.dart';
import '../sources/runtime/cookie_store.dart';
import '../sources/runtime/runtime_providers.dart';
import 'router.dart' show rootNavigatorKey;
import 'services/app_lock.dart';
import 'services/continue_reading.dart';
import 'services/plugins/local_auth_authenticator.dart';
import 'services/plugins/quick_actions_platform.dart';
import 'services/plugins/webview_browser_transport.dart';
import 'services/plugins/webview_flutter_service.dart';
import 'services/plugins/webview_js_runner.dart';
import 'services/quick_actions.dart';
import 'services/webview_service.dart';

/// The platform services behind the app's providers (Phase 2 wiring): the WebView, the app lock, quick actions, and
/// the Cloudflare hand-off between the WebView and the sources' cookie store.
List<Override> appServiceOverrides({required bool television}) => [
  // TV has no biometrics or passcode prompt worth locking behind.
  if (!television) biometricAuthenticatorProvider.overrideWithValue(LocalAuthAuthenticator()),
  if (!television) quickActionsPlatformProvider.overrideWithValue(PluginQuickActionsPlatform()),
  webViewServiceProvider.overrideWith(
    (ref) => WebViewFlutterService(
      navigatorKey: rootNavigatorKey,
      handOff: WebViewHandOff(
        sync: CookieSync(RuntimeCookieJar(() => ref.read(cookieStoreProvider.future))),
        userAgents: RuntimeUserAgentRegistry(() => ref.read(webViewUserAgentsProvider.future)),
        onCleared: SourceResilience.shared.markCleared,
      ),
      loopGuard: ref.read(challengeLoopGuardProvider),
      onOpenExternally: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
    ),
  ),
  // `__host.webview` for the JS manga sources and the shim formats, and their Cloudflare step in the in-app browser.
  jsWebViewRunnerProvider.overrideWith((ref) => WebViewJsRunner(ref.watch(webViewServiceProvider))),
  jsCloudflareSolverProvider.overrideWith(
    (ref) => (url, headers) async {
      final result = await ref.read(webViewServiceProvider).open(WebPage(url), watchClearance: true);
      return [
        for (final c in result.cookies) {'name': c.name, 'value': c.value, 'domain': c.domain, 'path': c.path},
      ];
    },
  ),
  continueReadingTargetProvider.overrideWith(
    (ref) =>
        () async => continueReadingTarget(ref.read(historyRepositoryProvider), ref.read(chapterRepositoryProvider)),
  ),
  detailsPlatformProvider.overrideWith((ref) => WebViewDetailsPlatform(ref.watch(webViewServiceProvider))),
  // Browser mode: manga sources and novel plugins whose site only trusts the browser's session fetch from a hidden page.
  browserTransportProvider.overrideWith((ref) {
    final transport = WebViewBrowserTransport();
    ref.onDispose(transport.dispose);
    return transport;
  }),
  // The silent first try at a check: a hidden WebView for 10 s, then the sheet below only if it is still on.
  hiddenChallengeSolverProvider.overrideWith(
    (ref) => WebViewHiddenChallenge(
      handOff: WebViewHandOff(
        sync: CookieSync(RuntimeCookieJar(() => ref.read(cookieStoreProvider.future))),
        userAgents: RuntimeUserAgentRegistry(() => ref.read(webViewUserAgentsProvider.future)),
        onCleared: SourceResilience.shared.markCleared,
      ),
    ),
  ),
  challengeSolverProvider.overrideWith((ref) => WebViewChallengeSolver(ref.watch(webViewServiceProvider))),
  // Search's anime, Movies & TV and Books modes, and the scopes each mode searches.
  ...mediaSearchOverrides(),
];

/// iOS `ContinueReading.target`: the most recently read manga with something left, its unfinished chapter or the
/// next unread one after a finished chapter.
ContinueReadingTarget? continueReadingTarget(HistoryRepository history, ChapterRepository chapters) {
  for (final entry in history.recentHistory(limit: 30)) {
    final mangaId = entry.manga.id;
    if (mangaId == null) continue;
    final chapterId = entry.chapter.id;
    if (!entry.chapter.read && chapterId != null) {
      return ContinueReadingTarget(mangaId: mangaId, chapterId: chapterId, title: entry.manga.title);
    }
    final visible = visibleChapters(chapters.chaptersOf(mangaId), entry.manga, keeping: chapterId);
    final nextId = RecentsLogic.nextChapter(entry.chapter, visible)?.id;
    if (nextId != null) return ContinueReadingTarget(mangaId: mangaId, chapterId: nextId, title: entry.manga.title);
  }
  return null;
}

StoredCookie storedCookie(WebCookie cookie) => StoredCookie(
  name: cookie.name,
  value: cookie.value,
  domain: cookie.domain.toLowerCase().replaceFirst(RegExp(r'^\.'), ''),
  hostOnly: !cookie.domain.startsWith('.'),
  path: cookie.path.isEmpty ? '/' : cookie.path,
  expires: cookie.expires,
  secure: cookie.secure,
  httpOnly: cookie.httpOnly,
);

/// [SourceCookieJar] over the runtime's [CookieStore], which loads asynchronously.
class RuntimeCookieJar implements SourceCookieJar {
  RuntimeCookieJar(this._store);
  final Future<CookieStore> Function() _store;

  @override
  Future<List<WebCookie>> all() async => [
    for (final c in (await _store()).all)
      WebCookie(
        name: c.name,
        value: c.value,
        domain: c.hostOnly ? c.domain : '.${c.domain}',
        path: c.path,
        secure: c.secure,
        httpOnly: c.httpOnly,
        expires: c.expires,
      ),
  ];

  @override
  Future<void> save(List<WebCookie> cookies) async {
    final store = await _store();
    for (final cookie in cookies) {
      store.set(storedCookie(cookie));
    }
  }

  @override
  Future<void> delete(WebCookie cookie) async {
    final store = await _store();
    store.set(
      StoredCookie(
        name: cookie.name,
        value: '',
        domain: storedCookie(cookie).domain,
        path: cookie.path,
        expires: DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
  }
}

/// [UserAgentRegistry] over the runtime's [WebViewUserAgents].
class RuntimeUserAgentRegistry implements UserAgentRegistry {
  RuntimeUserAgentRegistry(this._agents);
  final Future<WebViewUserAgents> Function() _agents;

  @override
  void set(String userAgent, {required String host}) {
    _agents().then((agents) => agents.set(userAgent, host: host));
  }
}

/// [ChallengeSolver] on the visible WebView: the user passes the check, the page closes itself once a new
/// `cf_clearance` is set, and its cookies and User-Agent go to the sources (never solved automatically).
class WebViewChallengeSolver implements ChallengeSolver {
  WebViewChallengeSolver(this.webView);
  final WebViewService webView;

  @override
  Future<bool> solve(
    Uri url, {
    required String userAgent,
    required CookieStore cookies,
    WebViewUserAgents? userAgents,
  }) async {
    final page = WebPage.challenge(url);
    if (page == null) return false;
    final result = await webView.open(page, watchClearance: true);
    for (final cookie in result.cookies) {
      cookies.set(storedCookie(cookie));
    }
    final agent = result.userAgent;
    if (agent != null && agent.isNotEmpty) userAgents?.set(agent, host: url.host);
    return result.passedChallenge;
  }
}

/// The details page's platform: the in-app browser, the system share sheet (iOS `ShareLink`) and the cover pickers
/// (Photos and Files, as `EditMangaSheet`).
class WebViewDetailsPlatform extends DefaultDetailsPlatform {
  const WebViewDetailsPlatform(this.webView);
  final WebViewService webView;

  @override
  bool get canOpenWebView => true;

  @override
  Future<bool> share(BuildContext context, {required String text, String? subject}) async {
    final box = context.findRenderObject();
    final origin = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    try {
      final result = await SharePlus.instance.share(ShareParams(text: text, subject: subject, sharePositionOrigin: origin));
      if (result.status != ShareResultStatus.unavailable) return true;
    } on Object {
      // No share sheet: copied below.
    }
    if (!context.mounted) return false;
    return super.share(context, text: text, subject: subject);
  }

  @override
  bool get canPickCover => true;

  @override
  Future<Uint8List?> pickCover({bool fromFiles = false}) async {
    if (fromFiles) {
      final file = await FilePicker.pickFile(type: FileType.image);
      return file?.readAsBytes();
    }
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    return file?.readAsBytes();
  }

  @override
  Future<void> openWebView(BuildContext context, Uri url, {String? title}) async {
    await webView.open(WebPage(url));
  }
}

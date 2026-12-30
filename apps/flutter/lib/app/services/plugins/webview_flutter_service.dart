// Needs `webview_flutter: ^4.14.1` in pubspec.yaml. Rename to .dart when it is there.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/palette_extras.dart';
import '../webview_service.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../shell_navigation.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

/// Reads the cookies the WebView holds for [url]. `webview_flutter` has no cookie getter, so this default reads
/// `document.cookie`, which cannot see HttpOnly cookies (`cf_clearance` is one on most sites). Replace it with
/// a native reader (a method channel on `WKHTTPCookieStore` / Android `CookieManager.getCookie`) before relying
/// on the Cloudflare hand-off; see the followUps in the build report.
typedef CookieReader = Future<List<WebCookie>> Function(WebViewController controller, Uri url);

Future<List<WebCookie>> documentCookieReader(WebViewController controller, Uri url) async {
  final raw = await controller.runJavaScriptReturningResult('document.cookie');
  final text = raw is String ? _unquote(raw) : raw.toString();
  return [
    for (final pair in text.split(';'))
      if (pair.contains('='))
        WebCookie(
          name: pair.substring(0, pair.indexOf('=')).trim(),
          value: pair.substring(pair.indexOf('=') + 1).trim(),
          domain: url.host,
        ),
  ];
}

/// Android: `CookieManager.getCookie`; iOS: `WKWebsiteDataStore.httpCookieStore` (`yorin/platform` `cookies` in
/// `AppDelegate.swift`). Both include HttpOnly cookies such as `cf_clearance` (native Mihon reads the same store
/// through `AndroidCookieJar`); falls back to [documentCookieReader] elsewhere or when the channel fails.
Future<List<WebCookie>> platformCookieReader(WebViewController controller, Uri url) async {
  if (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) {
    try {
      final raw = await const MethodChannel('yorin/platform').invokeMethod<String>('cookies', {'url': url.toString()});
      if (raw != null && raw.isNotEmpty) {
        return [
          for (final pair in raw.split(';'))
            if (pair.contains('='))
              WebCookie(
                name: pair.substring(0, pair.indexOf('=')).trim(),
                value: pair.substring(pair.indexOf('=') + 1).trim(),
                domain: url.host,
              ),
        ];
      }
    } on PlatformException {
      // Fall through to the page's own cookies.
    } on MissingPluginException {
      // No host (tests).
    }
  }
  return documentCookieReader(controller, url);
}

String _unquote(String text) {
  if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
    try {
      return jsonDecode(text) as String;
    } catch (_) {
      return text.substring(1, text.length - 1);
    }
  }
  return text;
}

/// [WebViewService] on `webview_flutter`: a page pushed on the stack on screen (the selected tab's, or the root's
/// over the reader), sliding in with a back button and the back swipe, the tab bar hidden (iOS `Route.webView`).
/// A Cloudflare check ([open] with `watchClearance`) is the one full-screen cover with Done (`webViewSheet`).
class WebViewFlutterService implements WebViewService {
  WebViewFlutterService({
    required this.navigatorKey,
    required this.handOff,
    required this.loopGuard,
    this.readCookies = platformCookieReader,
    this.onOpenExternally,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final WebViewHandOff handOff;
  final ChallengeLoopGuard loopGuard;
  final CookieReader readCookies;

  /// "Open in Safari / browser" (url_launcher in the caller).
  final void Function(Uri url)? onOpenExternally;

  @override
  Future<WebViewResult> open(WebPage page, {bool watchClearance = false}) async {
    final navigator = ShellNavigation.frontNavigator(navigatorKey.currentState);
    if (navigator == null) return const WebViewResult();
    // What the page last saw: a pop by the back button or the back swipe returns no result of its own.
    final latest = ValueNotifier(const WebViewResult());
    final result = await navigator.push<WebViewResult>(
      YorinPageRoute(
        fullscreenDialog: watchClearance,
        settings: const RouteSettings(name: tabBarHiddenRouteName),
        builder: (_) => WebViewPage(
          page: page,
          latest: latest,
          watchClearance: watchClearance,
          cover: watchClearance,
          readCookies: readCookies,
          loopGuard: loopGuard,
          onOpenExternally: onOpenExternally,
        ),
      ),
    );
    final value = result ?? latest.value;
    latest.dispose();
    await handOff.toSources(
      hosts: [page.url.host],
      userAgent: value.userAgent,
      browserCookies: value.cookies,
    );
    return value;
  }
}

class WebViewPage extends StatefulWidget {
  const WebViewPage({
    super.key,
    required this.page,
    required this.watchClearance,
    required this.readCookies,
    required this.loopGuard,
    this.onOpenExternally,
    this.latest,
    this.cover = true,
  });

  final WebPage page;

  /// Shown as a full-screen cover with Done (a Cloudflare check, `webViewSheet`); false for the pushed page
  /// (`Route.webView`), which has the back button and the back swipe instead.
  final bool cover;

  /// Kept up to date with the page's cookies, User-Agent and clearance, for a pop that carries no result.
  final ValueNotifier<WebViewResult>? latest;
  final bool watchClearance;
  final CookieReader readCookies;
  final ChallengeLoopGuard loopGuard;
  final void Function(Uri url)? onOpenExternally;

  @override
  State<WebViewPage> createState() => _WebViewPageState();
}

class _WebViewPageState extends State<WebViewPage> {
  late final WebViewController _controller;
  Timer? _poll;
  Set<String> _stale = {};
  String _title = '';
  double _progress = 0;
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _passed = false;
  String? _userAgent;
  Uri _current = Uri();

  @override
  void initState() {
    super.initState();
    _current = widget.page.url;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (value) => setState(() => _progress = value / 100),
          onPageFinished: (url) async {
            _current = Uri.tryParse(url) ?? _current;
            _userAgent ??= await _readUserAgent();
            final title = await _controller.getTitle();
            if (!mounted) return;
            setState(() => _title = title ?? _current.host);
            await _refreshNav();
            await _checkClearance();
            await _remember();
          },
        ),
      );
    _start();
  }

  Future<void> _start() async {
    if (widget.watchClearance) {
      _stale = ClearanceCheck.values(await widget.readCookies(_controller, widget.page.url), host: widget.page.url.host);
      // The cookie store has no change event on this plugin: poll while the check is on screen.
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _checkClearance());
    }
    await _controller.loadRequest(widget.page.url);
  }

  Future<String?> _readUserAgent() async => await _controller.getUserAgent();

  Future<void> _refreshNav() async {
    final back = await _controller.canGoBack();
    final forward = await _controller.canGoForward();
    if (!mounted) return;
    setState(() {
      _canGoBack = back;
      _canGoForward = forward;
    });
  }

  Future<void> _checkClearance() async {
    if (!widget.watchClearance || _passed) return;
    final cookies = await widget.readCookies(_controller, _current);
    if (!ClearanceCheck.hasNewClearance(cookies, host: widget.page.url.host, stale: _stale)) return;
    if (!mounted) return;
    setState(() => _passed = true);
    await _remember(cookies);
    if (widget.loopGuard.mayAutoClose(widget.page.url.host, now: DateTime.now())) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _close();
    }
  }

  /// Updates [WebViewPage.latest] with what the page shows now.
  Future<void> _remember([List<WebCookie>? read]) async {
    final latest = widget.latest;
    if (latest == null) return;
    try {
      final cookies = read ?? await widget.readCookies(_controller, _current);
      latest.value = WebViewResult(passedChallenge: _passed, userAgent: _userAgent, cookies: cookies, finalUrl: _current);
    } catch (_) {}
  }

  Future<void> _close() async {
    final cookies = await widget.readCookies(_controller, _current);
    if (!mounted) return;
    Navigator.of(context).pop(
      WebViewResult(passedChallenge: _passed, userAgent: _userAgent, cookies: cookies, finalUrl: _current),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.primary;
    Widget tool(IconData icon, String label, VoidCallback? onPressed) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(44, 44),
          onPressed: onPressed,
          child: Icon(icon, size: 22, color: onPressed == null ? palette.secondaryText.withValues(alpha: 0.5) : accent, semanticLabel: label),
        );
    // iOS `WebViewScreen`: the title inline (with Done on the trailing side in the full-screen cover, the back
    // button when pushed); a linear progress bar over the page's top; the check banner floating at the bottom;
    // Back, Forward, then Reload, Share and Open in Safari in the bottom bar.
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: !widget.cover,
        middle: Text(_title.isEmpty ? _current.host : _title, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: widget.cover
            ? CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: _close,
                child: Text(context.l10n.commonDone, style: TextStyle(fontWeight: FontWeight.w600, color: accent)),
              )
            : null,
      ),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: WebViewWidget(controller: _controller)),
                  if (_progress < 1)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _progress.clamp(0.0, 1.0),
                          child: Container(height: 2.5, color: accent),
                        ),
                      ),
                    ),
                  if (widget.watchClearance)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 12,
                      child: Center(child: _CheckStatusBanner(passed: _passed)),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                const SizedBox(width: 6),
                tool(CupertinoIcons.chevron_back, context.l10n.coreBack, _canGoBack ? _controller.goBack : null),
                tool(CupertinoIcons.chevron_forward, context.l10n.coreWebForward, _canGoForward ? _controller.goForward : null),
                const Spacer(),
                tool(CupertinoIcons.arrow_clockwise, context.l10n.coreWebReload, _controller.reload),
                tool(CupertinoIcons.share, context.l10n.coreShare, () => SharePlus.instance.share(ShareParams(uri: _current))),
                tool(CupertinoIcons.compass, context.l10n.coreWebOpenInSafari, widget.onOpenExternally == null ? null : () => widget.onOpenExternally!(_current)),
                const SizedBox(width: 6),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `CheckStatusBanner`: "Complete the check on the page" with a spinner, then "Check passed" with a green seal,
/// in footnote semibold on a material capsule with a soft shadow.
class _CheckStatusBanner extends StatelessWidget {
  const _CheckStatusBanner({required this.passed});
  final bool passed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: ShapeDecoration(
          color: palette.card(dark: context.isDark).withValues(alpha: 0.94),
          shape: const StadiumBorder(),
          shadows: const [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, 2))],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Row(
            key: ValueKey(passed),
            mainAxisSize: MainAxisSize.min,
            children: [
              if (passed)
                const Icon(CupertinoIcons.checkmark_seal_fill, size: 15, color: CupertinoColors.systemGreen)
              else
                const CupertinoActivityIndicator(radius: 7),
              const SizedBox(width: 8),
              Text(
                passed ? context.l10n.coreWebCheckPassed : context.l10n.coreWebCompleteCheck,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

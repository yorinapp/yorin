import 'dart:async';

import 'package:webview_flutter/webview_flutter.dart';

import '../../../domain/resilience/resilience_rules.dart';
import '../../../sources/runtime/source_resilience.dart';
import '../webview_service.dart';
import 'webview_flutter_service.dart' show CookieReader, platformCookieReader;

/// [HiddenChallengeSolver] on a hidden WebView: the first, silent try at a bot check (most pass by themselves, with
/// no sheet). It loads the site with the request's User-Agent on the platform cookie store, waits for a new
/// `cf_clearance` ([challengeSolved]), then hands the WebView's cookies and its real User-Agent to the sources
/// ([WebViewHandOff]). It never clicks or types: a check that needs the user times out and the visible sheet follows.
class WebViewHiddenChallenge implements HiddenChallengeSolver {
  WebViewHiddenChallenge({
    required this.handOff,
    this.readCookies = platformCookieReader,
    this.poll = const Duration(milliseconds: 500),
  });

  final WebViewHandOff handOff;
  final CookieReader readCookies;
  final Duration poll;

  @override
  Future<bool> attempt(Uri url, {required String userAgent, required Duration timeout}) async {
    final page = WebPage.challenge(url);
    if (page == null) return false;
    final loaded = Completer<void>();
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) => loaded.isCompleted ? null : loaded.complete(),
        onWebResourceError: (error) {
          if ((error.isForMainFrame ?? false) && !loaded.isCompleted) loaded.complete();
        },
      ));
    if (userAgent.isNotEmpty) await controller.setUserAgent(userAgent);
    final deadline = DateTime.now().add(timeout);
    try {
      await controller.loadRequest(page.url);
      await loaded.future.timeout(timeout, onTimeout: () {});
      // The clearances there are before the check: only a different one counts.
      final stale = ClearanceCheck.values(await readCookies(controller, page.url), host: page.url.host);
      while (DateTime.now().isBefore(deadline)) {
        final cookies = await readCookies(controller, page.url);
        final fresh = [for (final c in cookies) if (!(c.name == cloudflareClearanceCookie && stale.contains(c.value))) c];
        final solved = challengeSolved(
          [
            for (final c in fresh)
              ClearanceCookie(
                name: c.name,
                value: c.value,
                domain: c.domain,
                expires: c.expires == null ? null : c.expires!.millisecondsSinceEpoch / 1000,
              ),
          ],
          page.url,
          now: DateTime.now().millisecondsSinceEpoch / 1000,
        );
        if (solved) {
          final agent = await _userAgent(controller);
          await handOff.toSources(hosts: [page.url.host], userAgent: agent ?? userAgent, browserCookies: cookies);
          return true;
        }
        await Future<void>.delayed(poll);
      }
      return false;
    } on Object {
      return false;
    } finally {
      // Leave no page running: it would keep solving (and holding a WebView) after the sheet took over.
      try {
        await controller.loadRequest(Uri.parse('about:blank'));
      } on Object {
        // Gone already.
      }
    }
  }

  Future<String?> _userAgent(WebViewController controller) async {
    try {
      final raw = await controller.runJavaScriptReturningResult('navigator.userAgent');
      final text = '$raw';
      return text.length >= 2 && text.startsWith('"') ? text.substring(1, text.length - 1) : text;
    } on Object {
      return controller.getUserAgent();
    }
  }
}

/// The platform WebView's own User-Agent, for [PlatformUserAgent.resolve].
Future<String?> readPlatformWebViewUserAgent() async {
  try {
    return await WebViewController().getUserAgent();
  } on Object {
    return null;
  }
}

/// The shared web reader (shared/novel-reader) hosted in a Flutter web view, as iOS `NovelWebView` and
/// `NovelReaderBridge` do: the bundle is read from the app's assets and inlined into one page (so no scheme handler or
/// local server is needed), the host talks to it through the bridge protocol of shared/novel-reader/README.md, and the
/// reader's messages come back through a JavaScript channel as the Android transport (`window.NovelHost.post`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'novel_reader_settings.dart';

/// Where the reader bundle is bundled (`shared/novel-reader/dist`, copied by the build; see the report's wiring).
abstract final class NovelReaderAssets {
  static const folder = 'assets/novel_reader';
  static const html = '$folder/reader.html';
  static const css = '$folder/novel-reader.css';
  static const js = '$folder/novel-reader.js';
  static const fontsFolder = '$folder/fonts';

  /// The address the page and the chapters resolve relative links against. Never fetched.
  static const origin = 'https://reader.yorin.invalid';

  static const channel = 'NovelHostChannel';

  static String? _page;

  /// The reader page with its style and script inlined, and the transport shim before the script.
  static Future<String> page({AssetBundle? bundle}) async {
    final cached = _page;
    if (cached != null) return cached;
    final b = bundle ?? rootBundle;
    final html = await b.loadString(NovelReaderAssets.html);
    final css = await b.loadString(NovelReaderAssets.css);
    final js = await b.loadString(NovelReaderAssets.js);
    return _page = compose(html, css: css, js: js);
  }

  /// Pure: the page's two references replaced by the bundle's contents.
  static String compose(String html, {required String css, required String js}) {
    const shim = 'window.NovelHost={post:function(m){$channel.postMessage(m);}};';
    final safeJs = js.replaceAll('</script', r'<\/script');
    final safeCss = css.replaceAll('</style', r'<\/style');
    return html
        .replaceFirst(RegExp(r'<link[^>]*novel-reader\.css[^>]*>'), '<style>$safeCss</style>')
        .replaceFirst(RegExp(r'<script[^>]*src="novel-reader\.js"[^>]*></script>'), '<script>$shim</script><script>$safeJs</script>');
  }

  /// `@font-face` entries of the bundled fonts the [font] setting needs, as data URLs (the reader takes `fontFaces`).
  static Future<List<Map<String, String>>> bundledFaces(String font, {AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    Future<String?> data(String file) async {
      try {
        final bytes = await b.load('$fontsFolder/$file');
        return 'data:font/ttf;base64,${base64Encode(bytes.buffer.asUint8List())}';
      } catch (_) {
        return null;
      }
    }

    final faces = <Map<String, String>>[];
    Future<void> add(String family, String file, String weight, {String? style}) async {
      final url = await _faceCache.putIfAbsent(file, () => data(file));
      if (url != null) faces.add({'family': family, 'url': url, 'weight': weight, 'style': ?style});
    }

    switch (font) {
      case 'newsreader':
        await add('Newsreader', 'Newsreader.ttf', '200 800');
        await add('Newsreader', 'Newsreader-Italic.ttf', '200 800', style: 'italic');
      case 'atkinson':
        await add('Atkinson Hyperlegible', 'AtkinsonHyperlegible-Regular.ttf', '400');
        await add('Atkinson Hyperlegible', 'AtkinsonHyperlegible-Bold.ttf', '700');
        await add('Atkinson Hyperlegible', 'AtkinsonHyperlegible-Italic.ttf', '400', style: 'italic');
    }
    return faces;
  }

  static final _faceCache = <String, Future<String?>>{};
}

/// The `settings` object of the bridge: the stored keys, then the runtime ones.
Map<String, Object?> novelBridgeSettings(
  NovelReaderSettings settings, {
  required bool systemDark,
  required bool reduceMotion,
  required int wpm,
  required String kind,
  required int autoScroll,
  double? batteryLevel,
  List<Map<String, String>> fontFaces = const [],
  String? customFamily,
}) {
  final out = <String, Object?>{...settings.toJson()};
  if (settings.font == 'custom' && customFamily == null) out['font'] = 'newsreader';
  if (customFamily != null) out['customFontName'] = customFamily;
  out['reduceMotion'] = reduceMotion;
  out['systemDark'] = systemDark;
  out['wpm'] = wpm;
  out['kind'] = kind;
  out['autoScroll'] = autoScroll;
  out['batteryLevel'] = batteryLevel;
  out['fontFaces'] = fontFaces;
  return out;
}

/// The two-way channel to the page.
class NovelReaderBridge {
  NovelReaderBridge();

  /// The reader's messages, decoded.
  void Function(Map<String, dynamic> message)? onMessage;

  WebViewController? _controller;
  bool _disposed = false;

  WebViewController get controller => _controller ??= _create();

  WebViewController _create() {
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(NovelReaderAssets.channel, onMessageReceived: (m) => _receive(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        // The reader never navigates: links come back as `linkTapped`.
        onNavigationRequest: (request) => request.isMainFrame && request.url.startsWith(NovelReaderAssets.origin)
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ));
    return c;
  }

  Future<void> load({required Color background}) async {
    final c = controller;
    await c.setBackgroundColor(background);
    await c.loadHtmlString(await NovelReaderAssets.page(), baseUrl: '${NovelReaderAssets.origin}/');
  }

  Future<void> setBackground(Color color) => controller.setBackgroundColor(color);

  void _receive(String raw) {
    if (_disposed) return;
    try {
      final v = jsonDecode(raw);
      if (v is Map<String, dynamic>) onMessage?.call(v);
    } catch (_) {}
  }

  /// Tests: the host messages go here instead of to the page.
  @visibleForTesting
  void Function(Map<String, Object?> message)? debugSink;

  /// Sends a host message (`window.novelReader.receive`).
  void send(Map<String, Object?> message) {
    if (_disposed) return;
    if (debugSink case final sink?) return sink(message);
    final literal = jsonEncode(jsonEncode(message));
    controller.runJavaScript('window.novelReader&&window.novelReader.receive($literal);');
  }

  /// Runs a script in the page without waiting for its answer.
  void run(String js) {
    if (_disposed) return;
    if (debugScript case final sink?) return sink(js);
    controller.runJavaScript(js);
  }

  /// Runs a script and returns what it evaluates to as text (a JSON string for objects), or null when there is none.
  Future<String?> evaluate(String js) async {
    if (_disposed) return null;
    if (debugEvaluate case final sink?) return sink(js);
    try {
      final r = await controller.runJavaScriptReturningResult(js);
      var text = r is String ? r : r.toString();
      // Android returns JSON-encoded strings (quoted); iOS returns the string itself.
      if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
        final decoded = jsonDecode(text);
        if (decoded is String) text = decoded;
      }
      return text == 'null' ? null : text;
    } catch (_) {
      return null;
    }
  }

  /// Tests: scripts go here instead of to the page.
  @visibleForTesting
  void Function(String js)? debugScript;
  @visibleForTesting
  Future<String?> Function(String js)? debugEvaluate;

  void dispose() {
    _disposed = true;
    onMessage = null;
  }
}

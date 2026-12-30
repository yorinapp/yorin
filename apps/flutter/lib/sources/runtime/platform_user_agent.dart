import 'package:flutter/foundation.dart';

/// The User-Agent sources send by default: the platform WebView's, so a clearance cookie from the WebView stays valid
/// for the app's own requests. [resolve] reads the real one from a WebView once at start; until then (and in tests) a
/// per-platform default stands in. Android never sends the iPhone Safari one.
abstract final class PlatformUserAgent {
  /// Safari on iPhone, as the iOS app sends.
  static const iosFallback = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1';

  /// Chrome on Android, as an Android WebView sends it (reduced form).
  static const androidFallback =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36';

  static String? _resolved;

  static String get value => _resolved ?? fallback;

  static String get fallback => !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? androidFallback : iosFallback;

  /// The WebView's own string, set once the app has asked a WebView for `navigator.userAgent`.
  static void resolve(String? userAgent) {
    final agent = userAgent?.trim() ?? '';
    if (agent.startsWith('Mozilla/')) _resolved = agent;
  }

  @visibleForTesting
  static void reset() => _resolved = null;
}

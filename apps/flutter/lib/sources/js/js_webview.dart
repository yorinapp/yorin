import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// What `__host.webview` asks for (host API 2, `JsWebViewRequest` on Android): a page run in a hidden WebView that
/// shares the app's cookies. [html] (the shim formats' `executeInWebView`) loads that text as the page at [url]
/// instead of fetching it; [script] runs before the page's own scripts and may call `__tachiyomi.post(text)` and
/// `__tachiyomi.done()`; [pollScript] is evaluated twice a second after the load and a non-empty string ends the run;
/// [visible] shows the page to the user (a Cloudflare check) and ends when they close it.
class JsWebViewRequest {
  const JsWebViewRequest({
    required this.url,
    this.userAgent,
    this.headers = const {},
    this.script,
    this.pollScript,
    this.html,
    this.timeoutMs = 30000,
    this.loadImages,
    this.visible = false,
  });

  final String url;
  final String? userAgent;
  final Map<String, String> headers;
  final String? script;
  final String? pollScript;
  final String? html;
  final int timeoutMs;
  final bool? loadImages;
  final bool visible;

  factory JsWebViewRequest.fromJson(Map<String, Object?> json) => JsWebViewRequest(
        url: json['url']! as String,
        userAgent: json['userAgent'] as String?,
        headers: {for (final e in ((json['headers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        script: json['script'] as String?,
        pollScript: json['pollScript'] as String?,
        html: json['html'] as String?,
        timeoutMs: (json['timeoutMs'] as num?)?.toInt() ?? 30000,
        loadImages: json['loadImages'] as bool?,
        visible: json['visible'] == true,
      );
}

/// What a WebView run ends with (`JsWebViewResult`). [cookies] are the WebView's cookies for the page after a visible
/// run, for a source that needs to be handed them (the Cloudflare step).
class JsWebViewResult {
  const JsWebViewResult({
    this.payloads = const [],
    this.result,
    this.html = '',
    required this.url,
    this.timedOut = false,
    this.cookies = const [],
  });

  final List<String> payloads;
  final String? result;
  final String html;
  final String url;
  final bool timedOut;
  final List<Map<String, String>> cookies;

  String toJson() => jsonEncode({
        'payloads': payloads,
        'result': result,
        'html': html,
        'url': url,
        'timedOut': timedOut,
        if (cookies.isNotEmpty) 'cookies': cookies,
      });
}

/// Runs a WebView page for a script. The app's implementation is on `webview_flutter`
/// (`lib/app/services/plugins/webview_js_runner.dart`); tests pass a fake that "loads" the pages.
abstract interface class JsWebViewRunner {
  Future<JsWebViewResult> run(JsWebViewRequest request);
}

/// Where a source's secret state lives (the shim formats' keychain prefixes: `shim.pbsecure.*`, `shim.pb8secure.*`,
/// `shim.manasecure.*`, `shim.sttsecure.*`). Scripts read it synchronously, so an implementation keeps the values in
/// memory and writes them through.
abstract interface class JsSecretStore {
  String? get(String scope, String key);
  void set(String scope, String key, String? value);
  void removeScope(String scope);
}

class MemoryJsSecretStore implements JsSecretStore {
  final values = <String, String>{};

  @override
  String? get(String scope, String key) => values['$scope\u0000$key'];

  @override
  void set(String scope, String key, String? value) =>
      value == null ? values.remove('$scope\u0000$key') : values['$scope\u0000$key'] = value;

  @override
  void removeScope(String scope) => values.removeWhere((k, _) => k.startsWith('$scope\u0000'));
}

/// The state keys that go to a [JsSecretStore] instead of the preference file.
bool isSecretShimKey(String key) =>
    key.startsWith('shim.pbsecure.') ||
    key.startsWith('shim.pb8secure.') ||
    key.startsWith('shim.manasecure.') ||
    key.startsWith('shim.sttsecure.');

/// Cookies a Cloudflare step hands back: `{name, value, domain, path}` as the shims' `saveCloudflareCookies` takes.
typedef JsCloudflareSolver = Future<List<Map<String, String>>> Function(Uri url, Map<String, String> headers);

/// [JsSecretStore] on the platform's secure storage (Keychain on iOS, Keystore-backed on Android), under `js.shim.`:
/// never synced or backed up. The values are read once at [open] and kept in memory, so scripts read them
/// synchronously; each change is written through.
class SecureJsSecretStore implements JsSecretStore {
  SecureJsSecretStore._(this._storage, this._values);

  final FlutterSecureStorage _storage;
  final Map<String, String> _values;

  static const _prefix = 'js.shim.';

  static Future<SecureJsSecretStore> open([FlutterSecureStorage? storage]) async {
    final secure = storage ?? const FlutterSecureStorage();
    Map<String, String> all;
    try {
      all = await secure.readAll();
    } catch (_) {
      all = const {};
    }
    return SecureJsSecretStore._(secure, {
      for (final MapEntry(:key, :value) in all.entries)
        if (key.startsWith(_prefix)) key.substring(_prefix.length): value,
    });
  }

  @override
  String? get(String scope, String key) => _values['$scope\u0000$key'];

  @override
  void set(String scope, String key, String? value) {
    final id = '$scope\u0000$key';
    if (value == null) {
      _values.remove(id);
      _storage.delete(key: '$_prefix$id').ignore();
    } else {
      _values[id] = value;
      _storage.write(key: '$_prefix$id', value: value).ignore();
    }
  }

  @override
  void removeScope(String scope) {
    for (final id in [for (final k in _values.keys) if (k.startsWith('$scope\u0000')) k]) {
      _values.remove(id);
      _storage.delete(key: '$_prefix$id').ignore();
    }
  }
}

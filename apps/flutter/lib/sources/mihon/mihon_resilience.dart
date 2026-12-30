import 'dart:convert';

import 'package:yorin_extensions/yorin_extensions.dart';

import '../runtime/source_resilience.dart';

/// The shared resilience rules around one call into the Kotlin/Swift extension host. The host does its own HTTP, so
/// the gate and the rate-limit pause apply here at the Dart call boundary: a host error that reads as an HTTP
/// status (429, a Cloudflare 403 or 503, a block page) is classified like any answer; a check starts the hidden
/// WebView, whose cookies and User-Agent the host's cookie jar shares, and the call goes once more.
Future<T> guardHostCall<T>(
  SourceResilience resilience, {
  required String? site,
  required String method,
  required Future<T> Function() call,
}) async {
  final url = site == null ? null : Uri.tryParse(site);
  if (url == null || !url.hasScheme || url.host.isEmpty) return call();
  final kind = method == 'image' || method == 'cover' ? RequestKind.download : RequestKind.browse;
  final result = await resilience.call<({T? value, ExtensionHostException? error})>(
    url,
    kind,
    (_) async {
      try {
        return (value: await call(), error: null);
      } on ExtensionHostException catch (e) {
        return (value: null, error: e);
      }
    },
    (r) => r.error == null ? const ResponseView(status: 200) : _viewOf(r.error!),
  );
  if (result.error != null) throw result.error!;
  return result.value as T;
}

/// The answer the host reported: its structured `details` (status, headers, body start) when it sent them, else
/// whatever the message says.
ResponseView _viewOf(ExtensionHostException error) {
  final details = error.details;
  if (details != null) {
    final status = details['status'];
    final headers = details['headers'];
    final body = details['body'];
    if (status is int && status > 0) {
      return ResponseView(
        status: status,
        headers: {
          if (headers is Map)
            for (final e in headers.entries)
              if (e.value != null) '${e.key}': '${e.value}',
          // A Yorin server's host says itself that the answer is a Cloudflare check (`cloudflare: true`).
          if (details['cloudflare'] == true && !(headers is Map && headers.keys.any((k) => '$k'.toLowerCase() == 'server'))) 'server': 'cloudflare',
        },
        body: body is String ? utf8.encode(body) : const [],
      );
    }
  }
  return _viewOfMessage(error.message);
}

ResponseView _viewOfMessage(String message) {
  final text = message.toLowerCase();
  final status = int.tryParse(RegExp(r'\b([45]\d\d)\b').firstMatch(text)?.group(1) ?? '') ?? 0;
  final cloudflare = text.contains('cloudflare');
  return ResponseView(
    status: status == 0 ? 520 : status,
    headers: {if (cloudflare) 'server': 'cloudflare', if (cloudflare) 'content-type': 'text/html'},
    body: text.codeUnits,
  );
}

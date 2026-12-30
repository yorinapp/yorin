import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Android's `NetworkPreferences` (Settings > Advanced > Network): DNS over HTTPS, the default User-Agent, verbose
/// request logging and header redaction. The keys are Android's own, so the one-time import carries them over.
abstract final class NetworkOptions {
  static const dohKey = 'doh_provider';
  static const userAgentKey = 'default_user_agent';
  static const verboseKey = 'verbose_logging';
  static const redactKey = 'redact_sensitive_headers';

  /// The chosen DoH provider id (see [dohProviders]); -1 for none.
  static int dohProvider = -1;

  /// A User-Agent the user typed; empty for the built-in one.
  static String userAgent = '';
  static bool verbose = kDebugMode;
  static bool redact = true;

  /// Android's provider ids (`DohProviders.kt`) and their `dns-query` endpoints.
  static const dohProviders = <int, (String, String)>{
    1: ('Cloudflare', 'https://cloudflare-dns.com/dns-query'),
    2: ('Google', 'https://dns.google/dns-query'),
    3: ('AdGuard', 'https://dns-unfiltered.adguard.com/dns-query'),
    4: ('Quad9', 'https://dns.quad9.net/dns-query'),
    5: ('AliDNS', 'https://dns.alidns.com/dns-query'),
    6: ('DNSPod', 'https://doh.pub/dns-query'),
    7: ('360', 'https://doh.360.cn/dns-query'),
    8: ('Quad 101', 'https://dns.twnic.tw/dns-query'),
    9: ('Mullvad', 'https://dns.mullvad.net/dns-query'),
    10: ('Control D', 'https://freedns.controld.com/p0'),
    11: ('Njalla', 'https://dns.njal.la/dns-query'),
    12: ('Shecan', 'https://free.shecan.ir/dns-query'),
  };

  static const _sensitive = {'authorization', 'cookie', 'set-cookie', 'proxy-authorization', 'x-api-key'};

  /// A header value for the log: hidden when [redact] is on and the header carries credentials.
  static String logHeader(String name, String value) => redact && _sensitive.contains(name.toLowerCase()) ? '██' : value;

  /// One request line for the verbose log (Android's HttpLoggingInterceptor at HEADERS level).
  static void logRequest(String method, Uri url, Map<String, String> headers) {
    if (!verbose) return;
    final lines = [for (final e in headers.entries) '${e.key}: ${logHeader(e.key, e.value)}'];
    debugPrint('--> $method $url\n${lines.join('\n')}');
  }

  /// An `HttpClient` connection factory that resolves hosts through the chosen DoH provider (RFC 8484, GET), or
  /// null for the system resolver. The DoH host itself resolves through the system, as Android's bootstrap list
  /// is only an optimisation. A failed lookup falls back to the system, so a blocked provider cannot cut the app off.
  static Future<ConnectionTask<Socket>> connect(Uri uri, String? proxyHost, int? proxyPort) async {
    final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
    // Through a proxy the client sends CONNECT and adds TLS itself: hand it the plain socket.
    if (proxyHost != null) return Socket.startConnect(proxyHost, proxyPort!);
    // A connection factory replaces the client's own TLS: an https link must get a secure socket, or the request goes
    // out as plain text and the server's TLS reply reads as "Invalid request method".
    final secure = uri.isScheme('https');
    final entry = dohProviders[dohProvider];
    InternetAddress? address;
    if (entry != null && InternetAddress.tryParse(uri.host) == null) {
      try {
        address = await _lookup(entry.$2, uri.host);
      } catch (_) {}
    }
    if (address == null) {
      return secure ? SecureSocket.startConnect(uri.host, port) : Socket.startConnect(uri.host, port);
    }
    if (!secure) return Socket.startConnect(address, port);
    // Connect to the resolved address, then secure it for the host's name (SNI and certificate check).
    final task = await Socket.startConnect(address, port);
    return ConnectionTask.fromSocket(task.socket.then((s) => SecureSocket.secure(s, host: uri.host)), task.cancel);
  }

  static final _cache = <String, (InternetAddress, DateTime)>{};

  static Future<InternetAddress?> _lookup(String endpoint, String host) async {
    final hit = _cache[host];
    if (hit != null && hit.$2.isAfter(DateTime.now())) return hit.$1;
    final query = BytesBuilder()
      ..add([0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    for (final label in host.split('.')) {
      final bytes = utf8.encode(label);
      query.addByte(bytes.length);
      query.add(bytes);
    }
    query.add([0, 0, 1, 0, 1]);
    final url = Uri.parse(endpoint).replace(
      queryParameters: {'dns': base64Url.encode(query.toBytes()).replaceAll('=', '')},
    );
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(url);
      request.headers.set('accept', 'application/dns-message');
      final response = await request.close().timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;
      final body = Uint8List.fromList(await response.fold<List<int>>([], (a, b) => a..addAll(b)));
      final address = parseA(body);
      if (address != null) _cache[host] = (address, DateTime.now().add(const Duration(minutes: 5)));
      return address;
    } finally {
      client.close(force: true);
    }
  }

  /// The first A record of a DNS answer, or null.
  @visibleForTesting
  static InternetAddress? parseA(Uint8List m) {
    if (m.length < 12) return null;
    final answers = (m[6] << 8) | m[7];
    var i = 12;
    int skipName() {
      while (i < m.length) {
        final len = m[i];
        if (len == 0) return i + 1;
        if (len & 0xC0 == 0xC0) return i + 2;
        i += len + 1;
      }
      return i;
    }

    final questions = (m[4] << 8) | m[5];
    for (var q = 0; q < questions; q++) {
      i = skipName() + 4;
    }
    for (var a = 0; a < answers; a++) {
      i = skipName();
      if (i + 10 > m.length) return null;
      final type = (m[i] << 8) | m[i + 1];
      final length = (m[i + 8] << 8) | m[i + 9];
      i += 10;
      if (type == 1 && length == 4 && i + 4 <= m.length) {
        return InternetAddress.fromRawAddress(Uint8List.fromList(m.sublist(i, i + 4)));
      }
      i += length;
    }
    return null;
  }
}

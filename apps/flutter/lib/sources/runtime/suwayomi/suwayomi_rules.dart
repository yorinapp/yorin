import 'dart:convert';

import '../source_ids.dart';

/// Suwayomi servers (`docs/SUWAYOMI.md`): the address, id and auth rules every platform shares. Checked against
/// `contracts/fixtures/suwayomi/expected.json`. A port of MangaKit's `SuwayomiRules`.
abstract final class SuwayomiRules {
  /// The server record's id: `md5("suwayomi/<url>/<user>")`.
  static int serverId(String url, String user) => md5SourceId('suwayomi/$url/$user');

  /// The Yorin source id of one of the server's sources: `md5("suwayomi/<serverId>/<remote source id>")`.
  static int sourceId(int serverId, String remoteSourceId) => md5SourceId('suwayomi/$serverId/$remoteSourceId');

  /// A typed server address as the base URL every request starts from: trimmed; no scheme means `http://` on a home
  /// network or Tailscale address (localhost, private and 100.64/10 IPv4, `.local`, `.lan`) or on port 4567, else
  /// `https://`; http(s) only; scheme and host lower-cased; `user:password@`, query and fragment dropped; a pasted
  /// API path (`/api/…`) cut off; no trailing slash. A base path (`/suwayomi`) is kept.
  static String? normalizeUrl(String input) {
    final raw = input.trim();
    if (raw.isEmpty) return null;
    var scheme = '';
    var rest = raw;
    final schemeEnd = raw.indexOf('://');
    if (schemeEnd >= 0) {
      scheme = raw.substring(0, schemeEnd).toLowerCase();
      rest = raw.substring(schemeEnd + 3);
    }
    final cut = rest.indexOf(RegExp(r'[?#]'));
    if (cut >= 0) rest = rest.substring(0, cut);
    var authority = rest;
    var path = '';
    final slash = rest.indexOf('/');
    if (slash >= 0) {
      authority = rest.substring(0, slash);
      path = rest.substring(slash);
    }
    authority = authority.split('@').last.toLowerCase();
    if (authority.isEmpty || authority.contains(RegExp(r'\s'))) return null;
    switch (scheme) {
      case '':
        scheme = isPlainHttp(authority) ? 'http' : 'https';
      case 'http' || 'https':
        break;
      default:
        return null;
    }
    final api = path.indexOf('/api/');
    if (api >= 0) {
      path = path.substring(0, api);
    } else if (path.endsWith('/api')) {
      path = path.substring(0, path.length - 4);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return '$scheme://$authority$path';
  }

  /// `Basic base64(user:password)` (UTF-8) for `AUTH_MODE=basic_auth`; null without a user name.
  static String? authHeader(String user, String password) =>
      user.isEmpty ? null : 'Basic ${base64.encode(utf8.encode('$user:$password'))}';

  /// The headers every request carries (GraphQL, covers and pages).
  static Map<String, String> headers(String user, String password) {
    final auth = authHeader(user, password);
    return auth == null ? const {} : {'Authorization': auth};
  }

  /// A server path (`/api/v1/manga/1/thumbnail?…`) as an absolute URL on [base]; absolute URLs stay as they are.
  static String? absolute(String? path, String base) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    return base + (path.startsWith('/') ? path : '/$path');
  }

  static bool isPlainHttp(String authority) {
    var host = authority;
    String? port;
    final colon = authority.lastIndexOf(':');
    if (colon >= 0 && !authority.startsWith('[')) {
      host = authority.substring(0, colon);
      port = authority.substring(colon + 1);
    }
    if (port == '4567' || host == 'localhost' || host.endsWith('.local') || host.endsWith('.lan')) return true;
    final parts = host.split('.');
    final numbers = [for (final part in parts) int.tryParse(part)].whereType<int>().where((n) => n >= 0 && n <= 255);
    if (parts.length != 4 || numbers.length != 4 || parts.any((p) => int.tryParse(p) == null)) return false;
    final n = numbers.toList();
    return n[0] == 10 ||
        n[0] == 127 ||
        (n[0] == 192 && n[1] == 168) ||
        (n[0] == 172 && n[1] >= 16 && n[1] <= 31) ||
        (n[0] == 100 && n[1] >= 64 && n[1] <= 127);
  }
}

/// The Basic auth header for covers on Suwayomi servers: an image loader only knows a URL, so it asks here which
/// server (if any) the URL belongs to. In memory only; the app fills it from secure storage.
class SuwayomiImageAuth {
  static final shared = SuwayomiImageAuth();

  /// Server base URL to `Authorization` value.
  var _headers = <String, String>{};

  void set(Map<String, String> headers) => _headers = {...headers};

  /// The header for a URL on one of the servers: the URL must start with the base up to a path boundary.
  String? header(String url) {
    for (final MapEntry(:key, :value) in _headers.entries) {
      if (isUnder(url, key)) return value;
    }
    return null;
  }

  static bool isUnder(String url, String base) {
    if (!url.startsWith(base)) return false;
    final rest = url.substring(base.length);
    return rest.isEmpty || rest.startsWith('/') || rest.startsWith('?');
  }
}

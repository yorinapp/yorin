import 'dart:io';

/// Keeps sources off the local network: no loopback, private, link-local, CGNAT, unspecified or multicast addresses and
/// no `localhost` / `.local` / `.lan` / `.internal` / `.home.arpa` names, checked on the URL and again after DNS
/// resolution (a public name can resolve to a private address). A port of MangaKit's `NetworkGuard`
/// (docs/media-runtime.md, "Network rules"). Callers check every redirect hop too.
class NetworkGuard {
  NetworkGuard({Future<List<String>> Function(String host)? resolver}) : _resolver = resolver ?? systemResolver;

  /// A guard that lets everything through, for servers the user added themselves and for tests.
  static final NetworkGuard none = _OpenGuard();

  final Future<List<String>> Function(String host) _resolver;

  /// Throws [NetworkRefused] when [url] may not be fetched.
  Future<void> check(Uri url) async {
    final reason = literalReason(url);
    if (reason != null) throw NetworkRefused(reason);
    final host = hostOf(url);
    if (_parse(host) != null) return;
    final List<String> addresses;
    try {
      addresses = await _resolver(host);
    } catch (_) {
      throw NetworkRefused('could not resolve $host');
    }
    for (final address in addresses) {
      if (isBlockedAddress(address)) {
        throw NetworkRefused('$host resolves to a private or loopback address ($address)');
      }
    }
  }

  /// Why [url] is refused before any DNS lookup, or null.
  static String? literalReason(Uri url) {
    final scheme = url.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return 'only http and https URLs can be fetched';
    final host = hostOf(url);
    if (host.isEmpty) return 'the URL has no host';
    const localSuffixes = ['.localhost', '.local', '.internal', '.lan', '.home.arpa'];
    if (host == 'localhost' || localSuffixes.any(host.endsWith)) return 'local hosts cannot be fetched';
    if (_parse(host) != null && isBlockedAddress(host)) return 'private and loopback addresses cannot be fetched';
    return null;
  }

  /// Lower-case host without brackets or a trailing dot.
  static String hostOf(Uri url) {
    var host = url.host.toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) host = host.substring(1, host.length - 1);
    if (host.endsWith('.')) host = host.substring(0, host.length - 1);
    return host;
  }

  /// Whether an address (IPv4 or IPv6 text) is loopback, private, link-local, CGNAT, unspecified or multicast.
  static bool isBlockedAddress(String address) {
    final parsed = _parse(address);
    if (parsed == null) return false;
    final bytes = parsed.rawAddress;
    if (bytes.length == 4) return _blockedIPv4(bytes);
    // IPv4-mapped (::ffff:a.b.c.d): judge the embedded address.
    if (bytes.sublist(0, 10).every((b) => b == 0) && bytes[10] == 0xff && bytes[11] == 0xff) {
      return _blockedIPv4(bytes.sublist(12));
    }
    if (bytes.every((b) => b == 0)) return true; // ::
    if (bytes.sublist(0, 15).every((b) => b == 0) && bytes[15] == 1) return true; // ::1
    if (bytes[0] & 0xfe == 0xfc) return true; // fc00::/7 unique local
    if (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80) return true; // fe80::/10 link-local
    return bytes[0] == 0xff; // multicast
  }

  static bool _blockedIPv4(List<int> b) =>
      b[0] == 0 ||
      b[0] == 10 ||
      b[0] == 127 ||
      (b[0] == 169 && b[1] == 254) ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 100 && b[1] >= 64 && b[1] <= 127) ||
      b[0] >= 224;

  static InternetAddress? _parse(String text) {
    // Drop a zone index (fe80::1%en0).
    final plain = text.split('%').first;
    return InternetAddress.tryParse(plain);
  }

  static Future<List<String>> systemResolver(String host) async =>
      [for (final address in await InternetAddress.lookup(host)) address.address];
}

class _OpenGuard extends NetworkGuard {
  @override
  Future<void> check(Uri url) async {}
}

class NetworkRefused implements Exception {
  const NetworkRefused(this.reason);
  final String reason;

  @override
  String toString() => reason;
}

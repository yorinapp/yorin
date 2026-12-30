/// Servers behind a certificate authority the user installed on the phone (a home server with a private CA).
///
/// Android's own apps trust the user store through `network_security_config.xml` (`<certificates src="user" />`).
/// Dart's `HttpClient` does not read that file, so the certificates the user installed are read from Android's
/// `AndroidCAStore` (the `user:` entries only) and added to the client's trusted roots, next to the system ones.
///
/// This only ADDS the CAs the user installed in Settings > Security. A certificate that does not chain to the system
/// store or to one of those is still refused: nothing here accepts an invalid certificate.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;

class UserCaTrust {
  const UserCaTrust._();

  static const _channel = MethodChannel('yorin/platform');
  static SecurityContext? _context;

  /// How many user CAs the last [load] found.
  static int get count => _count;
  static int _count = 0;

  /// Reads the user-installed CAs once at start (Android only; a no-op elsewhere or when there are none).
  static Future<void> load({
    MethodChannel channel = _channel,
    TargetPlatform? platform,
  }) async {
    if ((platform ?? defaultTargetPlatform) != TargetPlatform.android) return;
    try {
      final list = await channel.invokeListMethod<Object?>('userCertificates') ?? const [];
      _use([for (final entry in list) if (entry is List<int>) entry]);
    } on PlatformException {
      // Nothing readable: the system's roots alone, as before.
    } on MissingPluginException {
      // A background isolate has no platform channel.
    }
  }

  /// Trusts these DER certificates besides the system ones; returns how many were accepted as trust anchors.
  static int _use(List<List<int>> certificates) {
    if (certificates.isEmpty) return _count = 0;
    final context = SecurityContext(withTrustedRoots: true);
    var added = 0;
    for (final der in certificates) {
      try {
        context.setTrustedCertificatesBytes(utf8.encode(pem(der)));
        added++;
      } on TlsException {
        // A certificate Dart cannot read is skipped; the others still count.
      }
    }
    _context = added == 0 ? null : context;
    return _count = added;
  }

  /// A client that trusts the system roots and the user-installed CAs.
  static HttpClient newClient() => HttpClient(context: _context);

  /// A DER certificate as PEM.
  static String pem(List<int> der) {
    final body = base64.encode(der);
    final lines = [for (var i = 0; i < body.length; i += 64) body.substring(i, i + 64 > body.length ? body.length : i + 64)];
    return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----\n';
  }

  /// For tests: loads certificates without the platform channel.
  @visibleForTesting
  static int useForTest(List<List<int>> certificates) => _use(certificates);

  @visibleForTesting
  static void resetForTest() {
    _context = null;
    _count = 0;
  }
}

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The scripts every Nuvio-format provider runs on: the prelude (the desktop's `yorin-nuvio/src/prelude.js` byte for
/// byte, shared with iOS), crypto-js 4.2.0 (MIT, `crypto-js.LICENSE`, unmodified) and the SkyStream adapter. They are
/// assets under `lib/features/media_providers/resources/` (declare the folder in pubspec.yaml).
class NuvioScripts {
  const NuvioScripts({required this.prelude, required this.cryptoJs, required this.skyAdapter});

  static const folder = 'lib/features/media_providers/resources/';

  /// crypto-js's SHA-256, the same pin as the desktop's `CRYPTO_JS_SHA256`.
  static const cryptoJsSha256 = 'ee02257ffbaf0a9b481c7039b0f3bb20c360c9674fe4be8b38ae709b2ea59bbe';

  final String prelude;
  final String cryptoJs;

  /// `skystream.js`: the adapter every SkyStream plugin runs behind.
  final String skyAdapter;

  /// Reads the three scripts; throws [StateError] when crypto-js does not match its pin (a broken build).
  static Future<NuvioScripts> load([AssetBundle? bundle]) async {
    final assets = bundle ?? rootBundle;
    final cryptoJs = await assets.loadString('${folder}crypto-js.js', cache: true);
    if (sha256.convert(utf8.encode(cryptoJs)).toString() != cryptoJsSha256) {
      throw StateError('crypto-js.js does not match its pinned SHA-256');
    }
    return NuvioScripts(
      prelude: await assets.loadString('${folder}nuvio-prelude.js', cache: true),
      cryptoJs: cryptoJs,
      skyAdapter: await assets.loadString('${folder}skystream.js', cache: true),
    );
  }
}

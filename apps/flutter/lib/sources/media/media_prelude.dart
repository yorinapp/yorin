import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The bundled copy of the extension repo's `sdk/media/media-prelude.js` (mediaApi 1), byte for byte the file iOS
/// ships (`MediaRuntime/Resources`), with its `.sha256` pin. Refresh both with `apps/ios/scripts/sync-media-prelude.sh`
/// and copy them here; `test/sources/media/media_prelude_test.dart` checks the copy against the pin and the iOS copy.
abstract final class MediaPrelude {
  /// The prelude level this app implements.
  static const mediaApi = 1;

  /// Asset keys (declared in pubspec.yaml).
  static const asset = 'lib/sources/media/resources/media-prelude.js';
  static const pinAsset = 'lib/sources/media/resources/media-prelude.sha256';

  /// Reads the script and checks it against its pin. Throws [StateError] when they differ (a broken build).
  static Future<String> load([AssetBundle? bundle]) async {
    final assets = bundle ?? rootBundle;
    final source = await assets.loadString(asset, cache: true);
    final pin = (await assets.loadString(pinAsset)).trim().split(RegExp(r'\s+')).first;
    if (sha256Hex(utf8.encode(source)) != pin) {
      throw StateError('media-prelude.js does not match its pinned SHA-256');
    }
    return source;
  }

  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();
}

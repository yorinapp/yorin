import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'media_prelude.dart';

/// The foreign source formats that run as a JS shim on the media runtime (docs/sources-everywhere.md, "Engines"):
/// the same files `contracts/source-shims/` holds, bundled next to the media prelude and checked against
/// `shims.sha256` before they load, like the prelude (`test/sources/media/source_shims_test.dart` keeps the copies
/// byte-identical to the contract's).
enum SourceShim {
  sora('sora/sora-shim.js', 'lib/sources/media/resources/sora-shim.js'),
  hayase('hayase/hayase-shim.js', 'lib/sources/media/resources/hayase-shim.js'),
  shimBase('common/shim-base.js', 'lib/sources/media/resources/shim-base.js'),
  mangaBase('common/manga-base.js', 'lib/sources/media/resources/manga-base.js'),
  paperback('paperback/paperback-shim.js', 'lib/sources/media/resources/paperback-shim.js'),
  mana('mana/mana-shim.js', 'lib/sources/media/resources/mana-shim.js'),
  suwatte('suwatte/suwatte-shim.js', 'lib/sources/media/resources/suwatte-shim.js'),
  seanime('seanime/seanime-shim.js', 'lib/sources/media/resources/seanime-shim.js'),

  /// sucrase's TypeScript transform (`__tsStrip`), loaded only for a Seanime TypeScript extension.
  tsStrip('seanime/ts-strip.js', 'lib/sources/media/resources/ts-strip.js'),
  ireader('ireader/ireader-shim.js', 'lib/sources/media/resources/ireader-shim.js');

  const SourceShim(this.pinPath, this.asset);

  /// The path `shims.sha256` pins the file under.
  final String pinPath;
  final String asset;

  static const pinsAsset = 'lib/sources/media/resources/shims.sha256';

  /// The shim's script, after its pin matched. Throws [StateError] when it does not (a broken build).
  Future<String> load([AssetBundle? bundle]) async {
    final assets = bundle ?? rootBundle;
    final text = await assets.loadString(asset, cache: true);
    verify(text, await assets.loadString(pinsAsset));
    return text;
  }

  /// Throws [StateError] unless [pins] (`<sha256>  <path>` per line) holds this shim's hash of [text].
  void verify(String text, String pins) {
    final pin = pinFor(pins);
    if (pin == null || MediaPrelude.sha256Hex(utf8.encode(text)) != pin) {
      throw StateError('$pinPath does not match its pinned SHA-256');
    }
  }

  String? pinFor(String pins) {
    for (final line in const LineSplitter().convert(pins)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length == 2 && parts[1] == pinPath) return parts[0];
    }
    return null;
  }
}

/// The shims, read once and verified: what [MediaSourceManager] loads Sora modules and Hayase extensions with, and
/// what the manga, media and novel runtimes load the step-3 formats (Paperback, Mana, Suwatte, Seanime, IReader JS)
/// with.
class SourceShims {
  const SourceShims({required this.sora, required this.hayase, this.others = const {}});

  final String sora;
  final String hayase;

  /// The other verified shims by [SourceShim].
  final Map<SourceShim, String> others;

  String? operator [](SourceShim shim) => switch (shim) {
        SourceShim.sora => sora,
        SourceShim.hayase => hayase,
        _ => others[shim],
      };

  /// Whether a Seanime load entry (`{manifest, …}`, a map or its JSON text) is a TypeScript extension: its scope then
  /// runs `ts-strip.js` before `__seanimeShim.load`.
  static bool seanimeIsTypeScript(Object? entry) {
    Object? value = entry;
    if (value is String) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return false;
      }
    }
    final manifest = value is Map ? value['manifest'] : null;
    final language = manifest is Map ? manifest['language'] : null;
    return language is String && language.toLowerCase() == 'typescript';
  }

  /// The shim's text, or [StateError] when it is not bundled (a test without it).
  String need(SourceShim shim) => this[shim] ?? (throw StateError('The ${shim.pinPath} shim is not bundled'));

  static Future<SourceShims> load([AssetBundle? bundle]) async => SourceShims(
        sora: await SourceShim.sora.load(bundle),
        hayase: await SourceShim.hayase.load(bundle),
        others: {
          for (final shim in SourceShim.values)
            if (shim != SourceShim.sora && shim != SourceShim.hayase) shim: await shim.load(bundle),
        },
      );
}

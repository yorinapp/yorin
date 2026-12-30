import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../core/skystream.dart';

/// Running SkyStream-format plugins as Nuvio providers (`docs/CLOUDSTREAM_SKYSTREAM.md`, "Running"): `plugin.js` out
/// of its `.sky` file, and the provider code that runs it behind the adapter (`skystream.js`).
abstract final class SkyStreamPlugin {
  /// `plugin.js` from a `.sky` file (a ZIP), as UTF-8 text (at most 4 MB).
  static String pluginJs(Uint8List sky) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(sky);
    } catch (_) {
      throw const SkyStreamPluginError('The .sky file is not a ZIP archive');
    }
    final file = archive.findFile('plugin.js');
    if (file == null) throw const SkyStreamPluginError('The .sky file has no plugin.js');
    if (file.size > SkyStream.maxSkyBytes) throw const SkyStreamPluginError('plugin.js is larger than 4 MB');
    final bytes = file.content;
    if (bytes.length > SkyStream.maxSkyBytes) throw const SkyStreamPluginError('plugin.js is larger than 4 MB');
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const SkyStreamPluginError('plugin.js is not UTF-8 text');
    }
  }

  /// The provider code a SkyStream plugin runs as: the adapter, the plugin in a function that has its `manifest` (the
  /// entry's `skystream` object), and the Nuvio export.
  static String compose({required String adapter, required String manifestJson, required String pluginJs}) =>
      '$adapter\n;(function (manifest) {\n$pluginJs\n'
      ";module.exports = __yorinSky.provider(manifest, function () { return { search: typeof search === 'function' ? "
      "search : undefined, load: typeof load === 'function' ? load : undefined, loadStreams: typeof loadStreams === "
      "'function' ? loadStreams : undefined }; });\n"
      '})($manifestJson);\n';
}

class SkyStreamPluginError implements Exception {
  const SkyStreamPluginError(this.message);
  final String message;

  @override
  String toString() => message;
}

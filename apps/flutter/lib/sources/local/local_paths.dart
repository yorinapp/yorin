/// Where the local source's folder is (iOS `LocalSource.defaultRoot`, `LocalCoverPath`).
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where the local source's folder is, and the covers stored relative to it (iOS `LocalCoverPath`): `local://` and
/// the path under the folder, percent-encoded, so a cover survives the app's container moving.
abstract final class LocalPaths {
  static const scheme = 'local://';

  /// The folder once known (resolved at start-up by [localSourcesProvider]); tests set it.
  static String? root;

  static Future<Directory> resolveRoot() async {
    final known = root;
    if (known != null) return Directory(known);
    final documents = await getApplicationDocumentsDirectory();
    final folder = Directory('${documents.path}/local');
    root = folder.path;
    return folder;
  }

  /// The stored form of [file] inside [rootPath], or null when it lies outside.
  static String? reference(String file, String rootPath) {
    final base = rootPath.endsWith('/') ? rootPath : '$rootPath/';
    if (!file.startsWith(base)) return null;
    return scheme + file.substring(base.length).split('/').map(Uri.encodeComponent).join('/');
  }

  /// A `file://` URL for a stored `local://` reference; null for anything else or while the folder is unknown.
  static String? resolve(String stored) {
    final folder = root;
    if (!stored.startsWith(scheme) || folder == null) return null;
    final relative = Uri.decodeComponent(stored.substring(scheme.length));
    return Uri.file('$folder/$relative').toString();
  }
}

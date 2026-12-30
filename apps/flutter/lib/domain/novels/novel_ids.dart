/// Source ids, local book urls and sync keys for Novels. The rules and cases are
/// `contracts/fixtures/novels/ids.json`; iOS, Android and desktop implement the same.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

abstract final class NovelIds {
  /// The first 8 bytes of `md5(key)` read big-endian, sign bit cleared (the Stremio rule).
  static int sourceId(String key) {
    final digest = md5.convert(utf8.encode(key)).bytes;
    var high = 0;
    for (final b in digest.take(8)) {
      high = (high << 8) | b;
    }
    return high & 0x7FFFFFFFFFFFFFFF;
  }

  /// An LNReader plugin: `md5("lnreader|<pluginId>")`.
  static int lnreaderSourceId(String pluginId) => sourceId('lnreader|$pluginId');

  /// Books imported from a file: `md5("novel/local")`.
  static final int localSourceId = sourceId('novel/local');

  /// Project Gutenberg: `md5("novel/gutenberg")`.
  static final int gutenbergSourceId = sourceId('novel/gutenberg');

  /// A novel imported from an AniList/MAL list before it is matched to a source: `md5("novel/tracker")`.
  static final int trackerSourceId = sourceId('novel/tracker');

  /// An OPDS server: `md5("opds/<serverURL>/<user>")`. [serverUrl] as saved (trimmed, no trailing slash), [user]
  /// empty when anonymous.
  static int opdsSourceId(String serverUrl, {String user = ''}) => sourceId('opds/$serverUrl/$user');

  /// `sha256:<lowercase hex of the whole file>`: the url of a local book, equal on every device.
  static String localBookUrl(Uint8List fileData) => 'sha256:${sha256.convert(fileData)}';

  /// The account-sync key of a novel: `novel:<sourceId>:<url>`.
  static String itemKey(int sourceId, String url) => 'novel:$sourceId:$url';

  /// Splits an item key on its first two colons only (the url may hold more).
  static ({int sourceId, String url})? parseItemKey(String key) {
    final first = key.indexOf(':');
    if (first < 0) return null;
    final second = key.indexOf(':', first + 1);
    if (second < 0 || key.substring(0, first) != 'novel') return null;
    final id = int.tryParse(key.substring(first + 1, second));
    if (id == null) return null;
    return (sourceId: id, url: key.substring(second + 1));
  }

  /// The account-sync key of a chapter: `ch:<chapter url>`.
  static String unitKey(String chapterUrl) => 'ch:$chapterUrl';
}

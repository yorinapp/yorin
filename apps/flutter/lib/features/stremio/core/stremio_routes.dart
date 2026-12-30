/// Add-on URLs and request paths: `<base>/<resource>/<type>/<id>[/<extra>].json?<query>` (port of
/// `MediaCore/Stremio/StremioRoutes.swift`).
library;

import 'dart:convert';

import 'stremio_manifest.dart';

/// The file a stream plays, as its add-on described it; sent to subtitle add-ons to match a release.
class StremioFileHints {
  const StremioFileHints({this.filename, this.videoSize, this.videoHash});
  final String? filename;
  final int? videoSize;
  final String? videoHash;

  bool get isEmpty => filename == null && videoSize == null && videoHash == null;
}

abstract final class StremioRoutes {
  static const manifestSuffix = '/manifest.json';

  /// The base every resource hangs off: the manifest URL without its fragment, query, `/manifest.json` (any case)
  /// and trailing slashes, with `stremio://` read as `https://`. Idempotent.
  static String transportBase(String manifestUrl) {
    var base = _split(manifestUrl).path;
    if (base.toLowerCase().endsWith(manifestSuffix)) base = base.substring(0, base.length - manifestSuffix.length);
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base;
  }

  /// The manifest URL's query with its `?` ("?key=x"), empty when it has none. Every resource URL keeps it: add-ons
  /// keep the user's key there (`docs/streaming-reliability.md`, "Routes").
  static String query(String manifestUrl) => _split(manifestUrl).query;

  static ({String path, String query}) _split(String url) {
    var text = url.toLowerCase().startsWith('stremio://') ? 'https://${url.substring('stremio://'.length)}' : url;
    final hash = text.indexOf('#');
    if (hash >= 0) text = text.substring(0, hash);
    final mark = text.indexOf('?');
    if (mark < 0) return (path: text, query: '');
    final query = text.substring(mark);
    return (path: text.substring(0, mark), query: query == '?' ? '' : query);
  }

  /// `<base>/configure`, the add-on's own settings page.
  static String configureUrl(String manifestUrl) => '${transportBase(manifestUrl)}/configure';

  /// A resource request. [base] may be the manifest URL (its query is kept) or its transport base. The id and every extra are encoded
  /// (`:` stays, as Stremio ids use it); extras with an empty value are dropped, the rest go in one path segment.
  static String url({
    required String base,
    required String resource,
    required String type,
    required String id,
    List<StremioExtraValue> extras = const [],
  }) {
    final segment = [
      for (final e in extras)
        if (e.value.isNotEmpty) '${encode(e.name)}=${encode(e.value)}',
    ].join('&');
    final tail = segment.isEmpty ? '' : '/$segment';
    return '${transportBase(base)}/$resource/${encode(type)}/${encode(id)}$tail.json${query(base)}';
  }

  static String catalog(String manifestUrl, StremioCatalog catalog, {List<StremioExtraValue> extras = const []}) =>
      url(base: manifestUrl, resource: 'catalog', type: catalog.type, id: catalog.id, extras: extras);

  static String meta(String manifestUrl, {required String type, required String id}) =>
      url(base: manifestUrl, resource: 'meta', type: type, id: id);

  static String stream(String manifestUrl, {required String type, required String videoId}) =>
      url(base: manifestUrl, resource: 'stream', type: type, id: videoId);

  /// Subtitles for a video, with the file hints add-ons use to match a release when they are known.
  static String subtitles(
    String manifestUrl, {
    required String type,
    required String videoId,
    StremioFileHints? hints,
  }) {
    final extras = <StremioExtraValue>[
      if (hints?.videoHash != null) (name: 'videoHash', value: hints!.videoHash!),
      if (hints?.videoSize != null) (name: 'videoSize', value: '${hints!.videoSize}'),
      if (hints?.filename != null) (name: 'filename', value: hints!.filename!),
    ];
    return url(base: manifestUrl, resource: 'subtitles', type: type, id: videoId, extras: extras);
  }

  static final _unreserved = RegExp(r'[A-Za-z0-9\-_.*~:]');

  /// Like `encodeURIComponent` (as Java's URLEncoder with `%20`), keeping `:` readable.
  static String encode(String value) {
    final out = StringBuffer();
    for (final rune in value.runes) {
      final char = String.fromCharCode(rune);
      if (_unreserved.hasMatch(char)) {
        out.write(char);
      } else {
        for (final byte in utf8.encode(char)) {
          out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
        }
      }
    }
    return out.toString();
  }

  /// The manifest URL for what the user pasted: trimmed, `stremio://` becomes `https://`, a missing scheme gets
  /// `https://`, and `/manifest.json` is added when it is not there (a query string is kept after it). Null for
  /// anything else (another scheme, no host, empty).
  static String? normalizeInstallLink(String input) {
    var text = input.trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower.startsWith('stremio://')) {
      text = 'https://${text.substring('stremio://'.length)}';
    } else if (lower.startsWith('http://') || lower.startsWith('https://')) {
      // Already a web URL.
    } else if (text.contains('://')) {
      return null;
    } else {
      text = 'https://$text';
    }
    final host = Uri.tryParse(text)?.host ?? '';
    if (host.isEmpty) return null;
    final hash = text.indexOf('#');
    if (hash >= 0) text = text.substring(0, hash);
    var path = text;
    var query = '';
    final mark = text.indexOf('?');
    if (mark >= 0) {
      path = text.substring(0, mark);
      query = text.substring(mark);
      if (query == '?') query = '';
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (!path.toLowerCase().endsWith(manifestSuffix)) path += manifestSuffix;
    return path + query;
  }
}

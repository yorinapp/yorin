/// Which foreign source format a pasted link or deep link is (`contracts/fixtures/sources/format-links.json`, rules
/// 1 to 5): run before [SourceLinks.detectLink] and falling back to it. Pure: no network, so the shared cases run
/// against it. The Add sheet shows the format's name and, for a format this device doesn't run, the contract's
/// message.
library;

import 'dart:convert';

import 'source_links.dart';

/// What [SourceFormats.detect] found: the format's id (`sora`, `hayase`, `aidoku`, `mihon`, …) or null, and the
/// address to read. [via] is `detectLink` when that function answered; it is informational.
class DetectedFormat {
  const DetectedFormat({this.format, this.repoUrl, this.via});

  final String? format;
  final String? repoUrl;
  final String? via;

  @override
  bool operator ==(Object other) => other is DetectedFormat && other.format == format && other.repoUrl == repoUrl && other.via == via;

  @override
  int get hashCode => Object.hash(format, repoUrl, via);

  @override
  String toString() => 'DetectedFormat($format, $repoUrl, $via)';
}

abstract final class SourceFormats {
  static const _formatSchemes = {'aidoku', 'paperback', 'mana', 'suwatte', 'hayase', 'shosetsu', 'lnreader', 'aniyomi'};
  static const _unwrapSchemes = {'tachiyomi', 'mihon', 'yorin'};
  static const _kindFormat = {
    SourceLinkKind.aidokuList: 'aidoku',
    SourceLinkKind.novelRepo: 'lnreader',
    SourceLinkKind.nuvioRepo: 'nuvio',
    SourceLinkKind.stremioAddon: 'stremio',
    SourceLinkKind.skystreamRepo: 'cloudstream',
    SourceLinkKind.mangaRepo: 'yorin-js',
    SourceLinkKind.mediaRepo: 'yorin-js',
    SourceLinkKind.jellyfinServer: 'server',
    SourceLinkKind.opdsServer: 'server',
    SourceLinkKind.suwayomiServer: 'server',
  };

  /// Rules 1 to 5 of `format-links.json`.
  static DetectedFormat detect(String url, {String? fetched}) {
    final scheme = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):').firstMatch(url)?.group(1)?.toLowerCase();
    if (scheme != null && _formatSchemes.contains(scheme)) return DetectedFormat(format: scheme, repoUrl: _urlParam(url));
    var link = url;
    if (scheme != null && _unwrapSchemes.contains(scheme)) {
      link = _urlParam(url) ?? url;
    } else {
      final path = link.split(RegExp(r'[?#]')).first;
      if (RegExp(r'\.jar$', caseSensitive: false).hasMatch(path)) return DetectedFormat(format: 'kotatsu', repoUrl: link);
      if (RegExp(r'\.eapk$', caseSensitive: false).hasMatch(path)) return DetectedFormat(format: 'echo', repoUrl: link);
      if (RegExp(r'/versioning\.json$', caseSensitive: false).hasMatch(path)) {
        return DetectedFormat(format: 'paperback', repoUrl: path.replaceFirst(RegExp(r'/versioning\.json$', caseSensitive: false), ''));
      }
      if (fetched != null && fetched.isNotEmpty) {
        final format = _byBody(fetched);
        if (format != null) return DetectedFormat(format: format, repoUrl: link);
      }
    }
    final kind = SourceLinks.detectLink(link, fetched: fetched);
    final String? format;
    if (kind == SourceLinkKind.unsupported) {
      final family = RepositoryLinkCheck.familyOf(link, fetched == null ? null : utf8.encode(fetched)) ?? ApkFamily.mihon;
      format = family.name;
    } else {
      format = _kindFormat[kind];
    }
    return DetectedFormat(format: format, repoUrl: format == null ? null : link, via: 'detectLink');
  }

  static String? _urlParam(String url) {
    final q = url.indexOf('?');
    if (q < 0) return null;
    for (final part in url.substring(q + 1).split('&')) {
      final eq = part.indexOf('=');
      final key = eq < 0 ? part : part.substring(0, eq);
      if (key == 'url' || key == 'list') return Uri.decodeComponent(eq < 0 ? '' : part.substring(eq + 1));
    }
    return null;
  }

  static String? _byBody(String body) {
    final Object? v;
    try {
      v = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (v is List) {
      if (v.isNotEmpty && v.every((e) => e is Map && e.containsKey('type') && e.containsKey('code'))) return 'hayase';
      // A Seanime marketplace: a list of manifests (`id`, `type` and `manifestURI` or `payloadURI`).
      if (v.isNotEmpty && v.every((e) => e is Map && e.containsKey('id') && e.containsKey('type')) && v.any((e) => e is Map && (e.containsKey('manifestURI') || e.containsKey('payloadURI')))) {
        return 'seanime';
      }
      final mihon = [for (final e in v) if (e is Map && e.containsKey('pkg') && e.containsKey('apk')) e];
      if (mihon.isNotEmpty) {
        if (mihon.any((e) => e.containsKey('jar') || RegExp(r'^IReader:').hasMatch('${e['name'] ?? ''}') || '${e['pkg'] ?? ''}'.startsWith('ireader.'))) return 'ireader';
        if (mihon.any((e) =>
            RegExp(r'^Tsundoku:').hasMatch('${e['name'] ?? ''}') ||
            ((e['sources'] as List?) ?? const []).any((s) => s is Map && s['isNovelSource'] == true))) {
          return 'tsundoku';
        }
      }
      return null;
    }
    if (v is! Map) return null;
    if (v.containsKey('sourceName') && (v.containsKey('scriptUrl') || v.containsKey('searchBaseUrl'))) return 'sora';
    if (v['extensions'] is List && v.containsKey('manifestVersion')) return 'hayase';
    if (v.containsKey('builtWith') && v['sources'] is List) return 'paperback';
    if (v['sources'] is List && v.containsKey('repositoryName')) return 'mana';
    if (v.containsKey('manifestURI') && '${v['type'] ?? ''}'.endsWith('-provider')) return 'seanime';
    if (v['runners'] is List) return 'suwatte';
    if (v['sources'] is List && (v.containsKey('listName') || v.containsKey('catalogVersion'))) return 'suwatte';
    if (v['scripts'] is List && v['libraries'] is List) return 'shosetsu';
    return null;
  }
}

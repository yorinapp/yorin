/// Nuvio-format plugin repositories (port of `MediaCore/Nuvio/NuvioManifest.swift`, `docs/NUVIO_PLUGINS.md`).
library;

import 'dart:convert';

import 'skystream.dart';
import '../../../l10n/l10n.dart';

/// `movie` or `tv`, as Nuvio-format providers take it.
enum NuvioMediaType {
  movie('movie'),
  tv('tv');

  const NuvioMediaType(this.rawValue);
  final String rawValue;

  /// `movie`, `tv` (also `series`, `show`).
  static NuvioMediaType? parse(String text) => switch (text.trim().toLowerCase()) {
    'movie' || 'movies' || 'film' => movie,
    'tv' || 'series' || 'show' || 'shows' => tv,
    _ => null,
  };
}

/// What to find streams for: `getStreams(tmdbId, mediaType, season, episode)`.
class NuvioStreamRequest {
  const NuvioStreamRequest({required this.tmdbId, required this.mediaType, this.season, this.episode});

  factory NuvioStreamRequest.movie(String tmdbId) => NuvioStreamRequest(tmdbId: tmdbId, mediaType: NuvioMediaType.movie);

  factory NuvioStreamRequest.episode(String tmdbId, {required int season, required int episode}) =>
      NuvioStreamRequest(tmdbId: tmdbId, mediaType: NuvioMediaType.tv, season: season, episode: episode);

  final String tmdbId;
  final NuvioMediaType mediaType;

  /// TV only.
  final int? season;
  final int? episode;

  String get cacheSuffix => '$tmdbId|${mediaType.rawValue}|${season ?? -1}|${episode ?? -1}';
}

/// One provider (`scrapers[]`) of a repository manifest.
class NuvioProviderEntry {
  const NuvioProviderEntry({
    required this.id,
    required this.name,
    this.description,
    this.version,
    this.author,
    this.supportedTypes = const [],
    this.wantsSeries = false,
    required this.filename,
    this.enabled = true,
    this.hasSettings = false,
    this.logo,
    this.contentLanguage = const [],
    this.formats = const [],
    this.limited = false,
    this.supportedPlatforms = const [],
    this.disabledPlatforms = const [],
    this.skystreamJson,
  });

  final String id;
  final String name;
  final String? description;
  final String? version;
  final String? author;

  /// `movie` and/or `tv` (`series` reads as `tv`); empty in the manifest means both.
  final List<NuvioMediaType> supportedTypes;

  /// `supportedTypes` says `series`: episodes are asked for as `"series"` instead of `"tv"`.
  final bool wantsSeries;

  /// The script, relative to the manifest's folder (or an absolute http(s) URL); `<id>.js` when missing.
  final String filename;

  /// `false` keeps the provider off: the user can't turn it on.
  final bool enabled;

  /// It has settings (`onSettings()`); Yorin runs it with its defaults.
  final bool hasSettings;
  final String? logo;
  final List<String> contentLanguage;
  final List<String> formats;
  final bool limited;
  final List<String> supportedPlatforms;
  final List<String> disabledPlatforms;

  /// A SkyStream plugin (`filename` is its `.sky` file): the `manifest` it gets, as JSON object text.
  final String? skystreamJson;

  bool get isSkyStream => skystreamJson != null;

  bool supports(NuvioMediaType type) => supportedTypes.isEmpty || supportedTypes.contains(type);

  /// Whether the repository marks it as not working on [platform] (`ios`, `android`, `desktop`): through
  /// `disabledPlatforms`, or a `supportedPlatforms` list without it.
  bool disabled(String platform) {
    final lower = platform.toLowerCase();
    return disabledPlatforms.any((p) => p.toLowerCase() == lower) ||
        (supportedPlatforms.isNotEmpty && !supportedPlatforms.any((p) => p.toLowerCase() == lower));
  }

  /// The `mediaType` argument the provider gets for [type].
  String mediaTypeArgument(NuvioMediaType type) => type == NuvioMediaType.tv && wantsSeries ? 'series' : type.rawValue;
}

sealed class NuvioManifestError implements Exception {
  const NuvioManifestError();

  String get message;

  @override
  String toString() => message;
}

class NuvioInvalidManifest extends NuvioManifestError {
  const NuvioInvalidManifest(this.why);
  final String why;

  @override
  String get message => currentL10n().mediaNotPluginManifest(why);
}

class NuvioSchemeError extends NuvioManifestError {
  const NuvioSchemeError();

  @override
  String get message => currentL10n().mediaPluginRepoScheme;
}

/// A CloudStream repository: its extensions are Android code Yorin can't run.
class NuvioCloudStreamError extends NuvioManifestError {
  const NuvioCloudStreamError();

  @override
  String get message => currentL10n().mediaCloudStreamRepo;
}

/// A SkyStream repository whose plugins are all for other kinds (anime, live TV…).
class NuvioNoMediaPlugins extends NuvioManifestError {
  const NuvioNoMediaPlugins();

  @override
  String get message => currentL10n().mediaNoMoviePlugins;
}

/// The repository could not be downloaded: why.
class NuvioFetchError extends NuvioManifestError {
  const NuvioFetchError(this.why);
  final String why;

  @override
  String get message => why;
}

/// A plugin repository's `manifest.json`, read as the Nuvio app reads it, a little more leniently.
class NuvioManifest {
  const NuvioManifest({
    required this.name,
    this.version,
    this.description,
    this.author,
    this.format,
    this.providers = const [],
  });

  /// Largest manifest and provider script the app downloads.
  static const maxManifestBytes = 1024 * 1024;
  static const maxProviderBytes = 4 * 1024 * 1024;

  final String name;
  final String? version;
  final String? description;
  final String? author;

  /// `skystream` for the Yorin form of a SkyStream repository; null for Nuvio.
  final String? format;
  final List<NuvioProviderEntry> providers;

  bool get isSkyStream => format == SkyStream.format;

  /// Parses a manifest. Providers without a usable id are left out; a repeated id keeps the first. A bare array of
  /// providers (an old template) is read too.
  static NuvioManifest parse(String source) {
    final Object? root;
    try {
      root = jsonDecode(source);
    } on FormatException {
      throw const NuvioInvalidManifest('not JSON');
    }
    final object = root is Map<String, Object?> ? root : const <String, Object?>{};
    final List<Object?> list;
    if (root is List) {
      list = root.cast<Object?>();
    } else if (root is Map<String, Object?>) {
      final scrapers = object['scrapers'];
      if (scrapers is! List) throw const NuvioInvalidManifest('no "scrapers" list');
      list = scrapers.cast<Object?>();
    } else {
      throw const NuvioInvalidManifest('not a JSON object');
    }
    final providers = <NuvioProviderEntry>[];
    for (final item in list) {
      if (item is! Map<String, Object?>) continue;
      final id = jsonText(item, 'id');
      if (id == null || !_isSafeId(id) || providers.any((p) => p.id == id)) continue;
      final types = jsonStrings(item, 'supportedTypes');
      final supported = <NuvioMediaType>[];
      for (final type in types.map(NuvioMediaType.parse).whereType<NuvioMediaType>()) {
        if (!supported.contains(type)) supported.add(type);
      }
      final formats = jsonStrings(item, 'formats');
      final logo = jsonText(item, 'logo');
      final sky = item['skystream'];
      providers.add(
        NuvioProviderEntry(
          id: id,
          name: jsonText(item, 'name') ?? id,
          description: jsonText(item, 'description'),
          version: jsonText(item, 'version'),
          author: jsonText(item, 'author'),
          supportedTypes: supported,
          wantsSeries: types.any((t) => t.toLowerCase() == 'series'),
          filename: jsonText(item, 'filename') ?? '$id.js',
          enabled: jsonBool(item, 'enabled') ?? true,
          hasSettings: jsonBool(item, 'hasSettings') ?? false,
          logo: logo != null && (logo.startsWith('https://') || logo.startsWith('http://')) ? logo : null,
          contentLanguage: jsonStrings(item, 'contentLanguage'),
          formats: formats.isEmpty ? jsonStrings(item, 'supportedFormats') : formats,
          limited: jsonBool(item, 'limited') ?? false,
          supportedPlatforms: jsonStrings(item, 'supportedPlatforms'),
          disabledPlatforms: jsonStrings(item, 'disabledPlatforms'),
          skystreamJson: sky is Map<String, Object?> ? SkyStream.objectJson(sky) : null,
        ),
      );
    }
    return NuvioManifest(
      name: jsonText(object, 'name') ?? 'Plugin repository',
      version: jsonText(object, 'version'),
      description: jsonText(object, 'description'),
      author: jsonText(object, 'author'),
      format: jsonText(object, 'format'),
      providers: providers,
    );
  }

  // MARK: URLs

  /// The manifest URL for what the user pasted: `https://` added when no scheme is given, the `#fragment` dropped,
  /// `/manifest.json` appended unless the link already names a `.json` file (the query is kept). GitHub `blob`
  /// page links become their raw file.
  static String manifestUrl(String link) {
    final trimmed = link.trim();
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final parsed = Uri.tryParse(withScheme);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) throw const NuvioInvalidManifest('not a link');
    final scheme = parsed.scheme.toLowerCase();
    if (scheme != 'https' && scheme != 'http') throw const NuvioSchemeError();
    var host = parsed.host.toLowerCase();
    var path = parsed.path;
    var port = parsed.hasPort ? parsed.port : null;
    var outScheme = scheme;
    if (host == 'github.com') {
      // github.com/<owner>/<repo>/blob/<ref>/<path…> → raw.githubusercontent.com/<owner>/<repo>/<ref>/<path…>
      final parts = path.split('/').where((p) => p.isNotEmpty).toList();
      if (parts.length >= 5 && parts[2] == 'blob') {
        outScheme = 'https';
        host = 'raw.githubusercontent.com';
        port = null;
        path = '/${[...parts.sublist(0, 2), ...parts.sublist(3)].join('/')}';
      }
    }
    if (!path.toLowerCase().endsWith('.json')) {
      while (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
      path = '$path/manifest.json';
    }
    return Uri(
      scheme: outScheme,
      userInfo: parsed.userInfo.isEmpty ? null : parsed.userInfo,
      host: host,
      port: port,
      path: path,
      query: parsed.hasQuery ? parsed.query : null,
    ).toString();
  }

  /// A provider script's URL: an absolute http(s) `filename` stays; otherwise it goes under the manifest's folder
  /// (the manifest URL without its query and without `/manifest.json`), leading slashes dropped. `..` segments and
  /// other schemes are refused (null).
  static String? providerUrl({required String manifestUrl, required String filename}) {
    final name = filename.trim();
    final lower = name.toLowerCase();
    final String joined;
    if (lower.startsWith('https://') || lower.startsWith('http://')) {
      joined = name;
    } else {
      if (name.contains('://') || name.split('/').contains('..')) return null;
      final q = manifestUrl.indexOf('?');
      final base = q < 0 ? manifestUrl : manifestUrl.substring(0, q);
      final String folder;
      if (base.endsWith('/manifest.json')) {
        folder = base.substring(0, base.length - '/manifest.json'.length);
      } else {
        final slash = base.lastIndexOf('/');
        folder = slash >= 0 ? base.substring(0, slash) : base;
      }
      var relative = name;
      while (relative.startsWith('/')) {
        relative = relative.substring(1);
      }
      joined = '$folder/$relative';
    }
    final uri = Uri.tryParse(joined);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) return null;
    return uri.toString();
  }

  static bool _isSafeId(String id) => id.isNotEmpty && id.length <= 100 && RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id);
}

// MARK: Lenient JSON reading (also used by SkyStream and the streams)

/// A trimmed non-empty string; numbers read as their text, booleans as missing.
String? jsonText(Map<String, Object?> obj, String key) {
  final value = obj[key];
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  if (value is num) return value is int ? '$value' : _numberText(value);
  return null;
}

String _numberText(num value) => value == value.truncate() ? '${value.truncate()}' : '$value';

bool? jsonBool(Map<String, Object?> obj, String key) {
  final value = obj[key];
  return value is bool ? value : null;
}

/// A list of trimmed non-empty strings; a lone string is a list of one.
List<String> jsonStrings(Map<String, Object?> obj, String key) {
  final value = obj[key];
  if (value is List) {
    return [
      for (final item in value)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  }
  if (value is String) return value.trim().isEmpty ? const [] : [value.trim()];
  return const [];
}

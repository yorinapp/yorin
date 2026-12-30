/// Aniyomi extensions running on this device as Stremio add-ons, answered in process: the add-on client asks
/// `yorin-local://aniyomi/<pkg>/…` and gets what Yorin Server's AniyomiAddons.kt would send for the same extension, so
/// Discover, details and the player use them with no new screens. A port of the native `LocalAniyomiAddons`
/// (apps/ios/Packages/MangaKit/Sources/SourceRuntime/LocalExtensions/LocalAniyomiAddons.swift); the shared contract
/// is contracts/fixtures/extension-host/aniyomi-stremio.json.
///
/// - Ids: `aniyomi:<pkg>:<sourceId>:<base64url of the url>`, an anime's url (metas) or an episode's (videos, streams).
///   Everything is of type `series`: an anime's episodes are its videos.
/// - Catalogs per source: `<sourceId>-popular`, `<sourceId>-latest` (when the source has it), `<sourceId>-search`
///   (`search` required); `skip` becomes the extension's page by the first page's size.
/// - Meta: the details, with the episodes as videos.
/// - Streams: the episode's videos in the extension's order; headers become `behaviorHints.proxyHeaders.request`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:yorin_extensions/yorin_extensions.dart';

import '../../../domain/media/media_http.dart';
import '../../../sources/mihon/mihon_models.dart';
import 'iso_languages.dart';

class LocalAniyomiReply {
  const LocalAniyomiReply(this.status, this.body);
  final int status;
  final Map<String, Object?> body;

  Uint8List get bytes => Uint8List.fromList(utf8.encode(jsonEncode(body)));
}

class LocalAniyomiAddons {
  /// [extensions]: the installed extensions now (only the anime ones are served). [deviceName] ends the manifest's
  /// description ("running on this iPhone").
  LocalAniyomiAddons({
    required this.host,
    required this.extensions,
    this.deviceName = 'iPhone',
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const scheme = 'yorin-local';
  static const series = 'series';

  final ExtensionHost host;
  final List<MihonInstalledExtension> Function() extensions;
  final String deviceName;
  final DateTime Function() _now;
  final _pageSizes = <String, int>{};
  final _videoCache = <String, (DateTime, List<Map<String, Object?>>)>{};

  /// `yorin-local://aniyomi/<pkg>/manifest.json`.
  static String manifestUrl(String pkg) => '$scheme://aniyomi/$pkg/manifest.json';

  static bool isLocal(String url) => url.startsWith('$scheme://aniyomi/');

  static String prefix(String pkg) => 'aniyomi:$pkg:';

  /// `aniyomi:<pkg>:<sourceId>:<base64url of url>`.
  static String encode({required String pkg, required String sourceId, required String url}) =>
      '${prefix(pkg)}$sourceId:${base64Url.encode(utf8.encode(url)).replaceAll('=', '')}';

  static final _digits = RegExp(r'^[0-9]+$');
  static final _base64Url = RegExp(r'^[A-Za-z0-9_-]*={0,2}$');

  /// The source id and url of [id], or null when it isn't one of [pkg]'s.
  static ({String sourceId, String url})? decode({required String pkg, required String id}) {
    if (!id.startsWith(prefix(pkg))) return null;
    final rest = id.substring(prefix(pkg).length);
    final colon = rest.indexOf(':');
    if (colon < 0) return null;
    final sourceId = rest.substring(0, colon);
    if (!_digits.hasMatch(sourceId)) return null;
    var b64 = rest.substring(colon + 1);
    if (!_base64Url.hasMatch(b64)) return null;
    b64 = b64.replaceAll('=', '');
    if (b64.length % 4 == 1) return null;
    while (b64.length % 4 != 0) {
      b64 += '=';
    }
    try {
      final url = utf8.decode(base64Url.decode(b64));
      if (url.isEmpty) return null;
      return (sourceId: sourceId, url: url);
    } on FormatException {
      return null;
    }
  }

  // Requests

  /// Answers a `yorin-local://aniyomi/<pkg>/<resource>` request.
  Future<LocalAniyomiReply> handle(String url) async {
    if (!isLocal(url)) return _notFound('not a local add-on');
    final afterScheme = url.substring('$scheme://aniyomi/'.length);
    final mark = afterScheme.indexOf('?');
    final path = mark < 0 ? afterScheme : afterScheme.substring(0, mark);
    final query = mark < 0 ? const <String, String>{} : parseExtra(afterScheme.substring(mark + 1));
    final slash = path.indexOf('/');
    if (slash < 0) return _notFound('not found');
    final pkg = path.substring(0, slash);
    final resource = path.substring(slash + 1);
    final ext = extensions().where((e) => e.family == MihonFamily.anime && e.pkgName == pkg).firstOrNull;
    if (ext == null) return _notFound('no Aniyomi extension $pkg');
    try {
      if (resource == 'manifest.json') return LocalAniyomiReply(200, manifest(ext, deviceName: deviceName));
      final parsed = parseResource(resource);
      if (parsed == null) return _notFound('not found');
      final extra = {...query, ...parseExtra(parsed.extra ?? '')};
      return switch (parsed.kind) {
        'catalog' => await _catalog(ext, parsed.id, extra),
        'meta' => await _meta(ext, parsed.id),
        'stream' => await _streams(ext, parsed.id),
        _ => await _subtitles(ext, parsed.id),
      };
    } on ExtensionHostException catch (e) {
      return LocalAniyomiReply(e.code == 'unknownSource' ? 404 : 502, {'error': _firstLine(e.message)});
    } catch (e) {
      return LocalAniyomiReply(502, {'error': _firstLine('$e')});
    }
  }

  static String _firstLine(String message) {
    final line = message.split('\n').first.trim();
    return line.length > 300 ? line.substring(0, 300) : line;
  }

  // Manifest

  /// The add-on manifest of an installed anime extension.
  static Map<String, Object?> manifest(MihonInstalledExtension ext, {String deviceName = 'iPhone'}) {
    final multi = ext.sources.length > 1;
    final catalogs = <Map<String, Object?>>[];
    for (final source in ext.sources) {
      final label = multi ? '${source.name} (${source.lang.toUpperCase()})' : source.name;
      catalogs.add(_catalogEntry('${source.hostId}-popular', '$label: Popular', search: false));
      if (source.supportsLatest) catalogs.add(_catalogEntry('${source.hostId}-latest', '$label: Latest', search: false));
      catalogs.add(_catalogEntry('${source.hostId}-search', '$label: Search', search: true));
    }
    return {
      'id': 'app.yorin.aniyomi.${ext.pkgName}',
      'version': semver(ext.versionName),
      'name': ext.displayName,
      'description': 'Aniyomi extension ${ext.displayName}, running on this $deviceName.',
      'resources': const ['catalog', 'meta', 'stream', 'subtitles'],
      'types': const [series],
      'idPrefixes': [prefix(ext.pkgName)],
      'catalogs': catalogs,
    };
  }

  static Map<String, Object?> _catalogEntry(String id, String name, {required bool search}) => {
        'type': series,
        'id': id,
        'name': name,
        'extra': [
          if (search) {'name': 'search', 'isRequired': true},
          {'name': 'skip'},
        ],
      };

  // Catalog

  Future<LocalAniyomiReply> _catalog(MihonInstalledExtension ext, String catalogId, Map<String, String> extra) async {
    final dash = catalogId.lastIndexOf('-');
    if (dash < 0) return _notFound('unknown catalog $catalogId');
    final sourceId = catalogId.substring(0, dash);
    final kind = catalogId.substring(dash + 1);
    if (!ext.sources.any((s) => s.hostId == sourceId) || !const ['popular', 'latest', 'search'].contains(kind)) {
      return _notFound('unknown catalog $catalogId');
    }
    final query = extra['search'];
    if (kind == 'search' && (query?.trim().isEmpty ?? true)) return const LocalAniyomiReply(200, {'metas': []});
    final skip = int.tryParse(extra['skip'] ?? '') ?? 0;
    Future<List<Map<String, Object?>>> fetch(int page) async {
      final result = await host.result('anime.$kind', {
        'source': sourceId,
        'page': page,
        if (kind == 'search') 'query': query ?? '',
      });
      return _objects(result is Map ? result['animes'] : null);
    }

    final sizeKey = '${ext.pkgName}/$catalogId/${query ?? ''}';
    var page = 1;
    if (skip > 0) {
      var size = _pageSizes[sizeKey] ?? 0;
      if (size == 0) {
        size = (await fetch(1)).length;
        if (size > 0) _pageSizes[sizeKey] = size;
      }
      page = size <= 0 ? 1 : skip ~/ size + 1;
    }
    final animes = await fetch(page);
    if (page == 1 && animes.isNotEmpty) _pageSizes[sizeKey] = animes.length;
    return LocalAniyomiReply(200, {
      'metas': [
        for (final anime in animes)
          if (anime['url'] case final String url)
            {
              'id': encode(pkg: ext.pkgName, sourceId: sourceId, url: url),
              'type': series,
              'name': anime['title'] is String ? anime['title'] : '',
              'posterShape': 'poster',
              if (anime['thumbnailUrl'] case final String poster) 'poster': poster,
            },
      ],
    });
  }

  // Meta

  Future<LocalAniyomiReply> _meta(MihonInstalledExtension ext, String id) async {
    final decoded = _decode(ext, id);
    if (decoded == null) return _notFound('unknown id');
    final (sourceId, url) = decoded;
    final detailsResult = await host.result('anime.details', {
      'source': sourceId,
      'anime': {'url': url},
    });
    final details = detailsResult is Map ? Map<String, Object?>.from(detailsResult) : <String, Object?>{};
    final episodes = _objects(await host.result('anime.episodes', {'source': sourceId, 'anime': details}));
    final seasonNumber = details['seasonNumber'] is num ? (details['seasonNumber']! as num).toDouble() : 0.0;
    final season = seasonNumber > 0 ? seasonNumber.toInt() : 1;
    final videos = <Map<String, Object?>>[];
    for (var index = 0; index < episodes.length; index++) {
      final episode = episodes[index];
      final episodeUrl = episode['url'];
      if (episodeUrl is! String) continue;
      videos.add({
        'id': encode(pkg: ext.pkgName, sourceId: sourceId, url: episodeUrl),
        'title': episode['name'] is String ? episode['name'] : '',
        'season': season,
        'episode': episodeNumber((episode['episodeNumber'] as num?)?.toDouble(), episodes.length - index),
        if (episode['dateUpload'] case final num date when date > 0) 'released': isoDate(date.toInt()),
        if (episode['previewUrl'] case final String preview) 'thumbnail': preview,
        if (episode['summary'] case final String summary) 'overview': summary,
      });
    }
    final genres = [
      if (details['genre'] case final String genre)
        for (final g in genre.split(','))
          if (g.trim().isNotEmpty) g.trim(),
    ];
    final background = details['backgroundUrl'] is String ? details['backgroundUrl'] : details['thumbnailUrl'];
    return LocalAniyomiReply(200, {
      'meta': {
        'id': id,
        'type': series,
        'name': details['title'] is String ? details['title'] : '',
        'videos': videos,
        if (details['thumbnailUrl'] case final String poster) 'poster': poster,
        if (background case final String background) 'background': background,
        if (details['description'] case final String description) 'description': description,
        if (genres.isNotEmpty) 'genres': genres,
      },
    });
  }

  /// The episode's own number when it has one (whole numbers as integers), else its place in the list.
  static num episodeNumber(double? number, int position) {
    if (number == null || !(number > 0)) return position;
    return number == number.floorToDouble() ? number.toInt() : number;
  }

  // Streams and subtitles

  Future<List<Map<String, Object?>>> _videos(MihonInstalledExtension ext, String sourceId, String episodeUrl) async {
    final key = '${ext.pkgName}/$sourceId/$episodeUrl';
    if (_videoCache[key] case (final at, final videos) when _now().difference(at) < const Duration(seconds: 120)) {
      return videos;
    }
    final videos = _objects(await host.result('anime.videos', {
      'source': sourceId,
      'episode': {'url': episodeUrl},
    }));
    _videoCache[key] = (_now(), videos);
    return videos;
  }

  Future<LocalAniyomiReply> _streams(MihonInstalledExtension ext, String id) async {
    final decoded = _decode(ext, id);
    if (decoded == null) return _notFound('unknown id');
    final (sourceId, url) = decoded;
    final sourceName = ext.sources.where((s) => s.hostId == sourceId).firstOrNull?.name ?? ext.displayName;
    final streams = <Map<String, Object?>>[];
    for (final video in await _videos(ext, sourceId, url)) {
      final streamUrl = video['url'];
      if (streamUrl is! String || streamUrl.isEmpty || streamUrl == 'null') continue;
      final quality = video['quality'] is String ? video['quality']! as String : '';
      final hoster = video['hoster'] is String ? video['hoster']! as String : null;
      final headers = <String, String>{
        if (video['headers'] case final Map map)
          for (final MapEntry(:key, :value) in map.entries)
            if (key is String && value is String) key: value,
      };
      final subtitles = subtitlesOf([video]);
      streams.add({
        'name': hoster != null ? (quality.contains(hoster) ? quality : '$hoster $quality') : (quality.isEmpty ? sourceName : quality),
        'description': sourceName,
        'url': streamUrl,
        'behaviorHints': {
          'bingeGroup': 'aniyomi-${ext.pkgName}-$quality',
          if (headers.isNotEmpty) ...{
            'notWebReady': true,
            'proxyHeaders': {
              'request': {for (final MapEntry(:key, :value) in headers.entries) headerName(key): value},
            },
          },
        },
        if (subtitles.isNotEmpty) 'subtitles': subtitles,
      });
    }
    return LocalAniyomiReply(200, {'streams': streams});
  }

  Future<LocalAniyomiReply> _subtitles(MihonInstalledExtension ext, String id) async {
    final decoded = _decode(ext, id);
    if (decoded == null) return _notFound('unknown id');
    final (sourceId, url) = decoded;
    return LocalAniyomiReply(200, {'subtitles': subtitlesOf(await _videos(ext, sourceId, url))});
  }

  static List<Map<String, Object?>> subtitlesOf(List<Map<String, Object?>> videos) {
    final seen = <String>{};
    final out = <Map<String, Object?>>[];
    for (final video in videos) {
      for (final track in _objects(video['subtitles'])) {
        final url = track['url'];
        if (url is! String || !seen.add(url)) continue;
        out.add({
          'id': 'aniyomi-sub-${out.length}',
          'url': url,
          'lang': languageCode(track['lang'] is String ? track['lang']! as String : ''),
        });
      }
    }
    return out;
  }

  // Helpers

  (String, String)? _decode(MihonInstalledExtension ext, String id) {
    final decoded = decode(pkg: ext.pkgName, id: id);
    if (decoded == null || !ext.sources.any((s) => s.hostId == decoded.sourceId)) return null;
    return (decoded.sourceId, decoded.url);
  }

  /// `catalog|meta|stream|subtitles/<type>/<id>[/<extra>].json`.
  static ({String kind, String id, String? extra})? parseResource(String resource) {
    if (!resource.endsWith('.json')) return null;
    final body = resource.substring(0, resource.length - 5);
    final parts = <String>[];
    var rest = body;
    while (parts.length < 3) {
      final slash = rest.indexOf('/');
      if (slash < 0) break;
      parts.add(rest.substring(0, slash));
      rest = rest.substring(slash + 1);
    }
    parts.add(rest);
    if (parts.length < 3 || !const ['catalog', 'meta', 'stream', 'subtitles'].contains(parts[0])) return null;
    return (kind: parts[0], id: _percentDecode(parts[2]), extra: parts.length > 3 ? parts[3] : null);
  }

  /// Stremio's extra segment or a query string: `search=a%20b&skip=20`.
  static Map<String, String> parseExtra(String text) {
    final out = <String, String>{};
    for (final pair in text.split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      final key = eq < 0 ? pair : pair.substring(0, eq);
      if (key.isEmpty) continue;
      final value = eq < 0 ? '' : pair.substring(eq + 1);
      out[_percentDecode(key)] = _percentDecode(value.replaceAll('+', ' '));
    }
    return out;
  }

  static String _percentDecode(String text) {
    try {
      return Uri.decodeComponent(text);
    } on ArgumentError {
      return text;
    } on FormatException {
      return text;
    }
  }

  /// `x.y.z` from a version name (Stremio wants semver): `14.3` is `14.3.0`.
  static String semver(String versionName) {
    final parts = [
      for (final part in versionName.split('.'))
        if (part.isNotEmpty) RegExp(r'^[0-9]*').firstMatch(part)!.group(0)!.ifEmptyZero,
    ];
    while (parts.length < 3) {
      parts.add('0');
    }
    return parts.take(3).join('.');
  }

  /// Common header names in their usual spelling; HTTP ignores the case, some clients don't.
  static String headerName(String name) => switch (name.toLowerCase()) {
        'referer' => 'Referer',
        'user-agent' => 'User-Agent',
        'origin' => 'Origin',
        'cookie' => 'Cookie',
        _ => name,
      };

  /// A subtitle's language as a three-letter code when it can be told (`en`, `eng`, `English`,
  /// `Spanish (Latin America)`); anything else stays as it is.
  static String languageCode(String label) {
    final trimmed = label.trim();
    final lower = trimmed.toLowerCase();
    final letters = RegExp(r'^[a-z]*$').hasMatch(lower);
    if (lower.length == 3 && letters) return lower;
    if (lower.length == 2 && letters) return isoLanguages[lower]?.$1 ?? trimmed;
    final name = lower.split('(').first.split('-').first.trim();
    for (final (alpha3, english) in isoLanguages.values) {
      if (english == name) return alpha3;
    }
    return trimmed;
  }

  static String isoDate(int ms) {
    final iso = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
    // ISO8601DateFormatter's internet date time: no fractional seconds.
    return '${iso.substring(0, 19)}Z';
  }

  static LocalAniyomiReply _notFound(String message) => LocalAniyomiReply(404, {'error': message});

  static List<Map<String, Object?>> _objects(Object? value) => [
        if (value is List)
          for (final item in value)
            if (item is Map) Map<String, Object?>.from(item),
      ];
}

extension on String {
  String get ifEmptyZero => isEmpty ? '0' : this;
}

/// The add-on client's HTTP with the on-device Aniyomi add-ons answered in process (native `LocalAniyomiHTTP`).
class LocalAniyomiHttp extends MediaHttp {
  const LocalAniyomiHttp(this.inner, this.addons);

  final MediaHttp inner;

  /// Null while extensions do not run here: local requests are 404.
  final LocalAniyomiAddons? Function() addons;

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) async {
    if (!LocalAniyomiAddons.isLocal(url)) return inner.get(url, headers: headers);
    final local = addons();
    if (local == null) return MediaHttpResponse(status: 404, body: Uint8List(0));
    final reply = await local.handle(url);
    return MediaHttpResponse(status: reply.status, body: reply.bytes);
  }

  @override
  Future<MediaHttpResponse> send(
    MediaHttpMethod method,
    String url, {
    Map<String, String> headers = const {},
    Uint8List? body,
  }) {
    if (method == MediaHttpMethod.get) return get(url, headers: headers);
    return inner.send(method, url, headers: headers, body: body);
  }
}

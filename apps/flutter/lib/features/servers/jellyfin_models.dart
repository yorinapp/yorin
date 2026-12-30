/// Personal media servers, Jellyfin and Emby (port of `MediaCore/Jellyfin/JellyfinServer.swift` and
/// `JellyfinModels.swift`; `contracts/fixtures/jellyfin/expected.json` is the answer key). Plain Dart.
library;

import 'dart:convert';

import '../../domain/media/media_models.dart';
import '../../sources/runtime/source_ids.dart';

/// Loose readers over decoded JSON: a missing or mistyped field is skipped, never an error.
abstract final class JellyfinJson {
  static String? text(Map<String, Object?>? json, String key) {
    final value = json?[key];
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is num) return value is int || value == value.truncate() ? '${value.toInt()}' : '$value';
    return null;
  }

  static int? int_(Map<String, Object?>? json, String key) {
    final value = json?[key];
    return value is num ? value.toInt() : null;
  }

  static double? double_(Map<String, Object?>? json, String key) {
    final value = json?[key];
    return value is num ? value.toDouble() : null;
  }

  static bool? bool_(Map<String, Object?>? json, String key) {
    final value = json?[key];
    return value is bool ? value : null;
  }

  static Map<String, Object?>? object(Map<String, Object?>? json, String key) {
    final value = json?[key];
    return value is Map ? value.cast<String, Object?>() : null;
  }

  static List<Map<String, Object?>> objects(Map<String, Object?>? json, String key) => [
        for (final item in (json?[key] as List?) ?? const [])
          if (item is Map) item.cast<String, Object?>(),
      ];

  /// A list answer's items (`{"Items": […]}`), or a bare array.
  static List<Map<String, Object?>> items(Object? json) {
    if (json is List) {
      return [
        for (final item in json)
          if (item is Map) item.cast<String, Object?>(),
      ];
    }
    return objects(json is Map ? json.cast<String, Object?>() : null, 'Items');
  }

  static Object? parse(List<int> data) {
    try {
      return jsonDecode(utf8.decode(data, allowMalformed: true));
    } on FormatException {
      return null;
    }
  }
}

enum JellyfinKind { movie, tv }

enum JellyfinServerKind {
  jellyfin('Jellyfin'),
  emby('Emby');

  const JellyfinServerKind(this.title);
  final String title;

  static JellyfinServerKind fromRaw(String? raw) => raw == 'emby' ? emby : jellyfin;
}

/// What `GET /System/Info/Public` says about a server.
class JellyfinServerInfo {
  const JellyfinServerInfo({required this.id, required this.name, this.version, required this.kind});

  final String id;
  final String name;
  final String? version;
  final JellyfinServerKind kind;

  /// Null when the answer isn't a Jellyfin or Emby server (no `Id`).
  static JellyfinServerInfo? fromJson(Map<String, Object?> json) {
    final id = JellyfinJson.text(json, 'Id');
    if (id == null) return null;
    final product = JellyfinJson.text(json, 'ProductName') ?? '';
    return JellyfinServerInfo(
      id: id,
      name: JellyfinJson.text(json, 'ServerName') ?? 'Media server',
      version: JellyfinJson.text(json, 'Version'),
      kind: product.toLowerCase().contains('jellyfin') ? JellyfinServerKind.jellyfin : JellyfinServerKind.emby,
    );
  }
}

abstract final class JellyfinServer {
  /// `md5("jellyfin/<serverId>/<userId>")` as a Tachiyomi source id. Emby servers use the same prefix.
  static int sourceId(String serverId, String userId) => md5SourceId('jellyfin/$serverId/$userId');

  /// A typed server address as the base URL every request starts from: trimmed; no scheme gives `http://` on a home
  /// network (localhost, private IPv4, `.local`, `.lan`, port 8096), else `https://`; http(s) only; scheme and host
  /// lower-cased; query and fragment dropped; a pasted web-app URL cut at `/web`; no trailing slash.
  static String? normalizeUrl(String input) {
    final raw = input.trim();
    if (raw.isEmpty) return null;
    var scheme = '';
    var rest = raw;
    final schemeEnd = raw.indexOf('://');
    if (schemeEnd >= 0) {
      scheme = raw.substring(0, schemeEnd).toLowerCase();
      rest = raw.substring(schemeEnd + 3);
    }
    final cut = rest.indexOf(RegExp('[?#]'));
    if (cut >= 0) rest = rest.substring(0, cut);
    String authority;
    var path = '';
    final slash = rest.indexOf('/');
    if (slash >= 0) {
      authority = rest.substring(0, slash).toLowerCase();
      path = rest.substring(slash);
    } else {
      authority = rest.toLowerCase();
    }
    if (authority.isEmpty || authority.contains(RegExp(r'\s'))) return null;
    if (scheme.isEmpty) scheme = isHomeNetwork(authority) ? 'http' : 'https';
    if (scheme != 'http' && scheme != 'https') return null;
    final web = path.indexOf('/web/');
    if (web >= 0) {
      path = path.substring(0, web);
    } else if (path.endsWith('/web')) {
      path = path.substring(0, path.length - 4);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return '$scheme://$authority$path';
  }

  static bool isHomeNetwork(String authority) {
    var host = authority;
    String? port;
    final colon = authority.lastIndexOf(':');
    if (colon >= 0) {
      final candidate = authority.substring(colon + 1);
      if (candidate.isNotEmpty && candidate.codeUnits.every((c) => c >= 0x30 && c <= 0x39)) {
        host = authority.substring(0, colon);
        port = candidate;
      }
    }
    if (port == '8096' || host == 'localhost' || host.endsWith('.local') || host.endsWith('.lan')) return true;
    final parts = host.split('.');
    final numbers = [for (final p in parts) int.tryParse(p)];
    if (parts.length != 4 || numbers.any((n) => n == null || n < 0 || n > 255)) return false;
    final a = numbers[0]!;
    final b = numbers[1]!;
    return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
  }
}

/// Who is asking. The device name is fixed per platform ("Yorin iOS"), so no device name leaves the phone.
class JellyfinClientInfo {
  const JellyfinClientInfo({
    this.client = 'Yorin',
    this.device = 'Yorin',
    required this.deviceId,
    required this.version,
  });

  final String client;
  final String device;
  final String deviceId;
  final String version;

  static String _clean(String value) => value.replaceAll('"', '').replaceAll(',', '');

  String get described =>
      'MediaBrowser Client="${_clean(client)}", Device="${_clean(device)}", DeviceId="${_clean(deviceId)}", '
      'Version="${_clean(version)}"';

  /// The auth headers for requests and for the player: Jellyfin's `Authorization: MediaBrowser …, Token="…"`, or
  /// Emby's `X-Emby-Authorization` plus `X-Emby-Token`.
  Map<String, String> headers(JellyfinServerKind kind, String? token) => switch (kind) {
        JellyfinServerKind.jellyfin => {
            'Authorization': token == null ? described : '$described, Token="${_clean(token)}"',
          },
        JellyfinServerKind.emby => {
            'X-Emby-Authorization': described,
            'X-Emby-Token': ?token,
          },
      };
}

/// Request paths, relative to the server's base URL.
abstract final class JellyfinPaths {
  static const systemInfo = '/System/Info/Public';
  static const authenticate = '/Users/AuthenticateByName';
  static const logout = '/Sessions/Logout';
  static const playing = '/Sessions/Playing';
  static const progress = '/Sessions/Playing/Progress';
  static const stopped = '/Sessions/Playing/Stopped';
  static const pageSize = 60;
  static const _types = 'IncludeItemTypes=Movie,Series,Video';

  /// Percent-encodes a query value (unreserved characters stay; a space is `%20`).
  static String encode(String value) {
    final out = StringBuffer();
    for (final byte in utf8.encode(value)) {
      final c = String.fromCharCode(byte);
      final unreserved = byte < 128 && RegExp(r'[A-Za-z0-9\-_.~]').hasMatch(c);
      if (unreserved) {
        out.write(c);
      } else {
        out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  static String views(String user) => '/Users/$user/Views';

  static String library(String user, String parent, int start) =>
      '/Users/$user/Items?ParentId=$parent&$_types&Recursive=true&SortBy=SortName&SortOrder=Ascending'
      '&Fields=ProductionYear&StartIndex=$start&Limit=$pageSize';

  static String latest(String user, String parent) =>
      '/Users/$user/Items?ParentId=$parent&$_types&Recursive=true&SortBy=DateCreated&SortOrder=Descending'
      '&Fields=ProductionYear&StartIndex=0&Limit=20';

  static String resume(String user) => '/Users/$user/Items/Resume?MediaTypes=Video&Fields=ProductionYear&Limit=20';

  static String nextUp(String user) => '/Shows/NextUp?UserId=$user&Fields=ProductionYear&Limit=20';

  static String search(String user, String query) {
    final term = encode(query.trim());
    return '/Users/$user/Items?SearchTerm=$term&$_types&Recursive=true&Fields=ProductionYear&Limit=40';
  }

  static String item(String user, String id) => '/Users/$user/Items/$id';

  static String episodes(String user, String series) =>
      '/Shows/$series/Episodes?UserId=$user&Fields=Overview,PremiereDate';

  static String playbackInfo(String user, String id) => '/Items/$id/PlaybackInfo?UserId=$user';

  static String played(String user, String id) => '/Users/$user/PlayedItems/$id';

  static String counts(String user) => '/Items/Counts?UserId=$user';

  /// One page of a library with only these item types, by name.
  static String items(String user, String parent, List<String> types, int start) =>
      '/Users/$user/Items?ParentId=$parent&IncludeItemTypes=${types.join(',')}&Recursive=true'
      '&SortBy=SortName&SortOrder=Ascending&Fields=ProductionYear&StartIndex=$start&Limit=$pageSize';

  static String poster(String base, String id, String tag) =>
      '$base/Items/$id/Images/Primary?tag=${encode(tag)}&maxHeight=600&quality=90';

  static String backdrop(String base, String id, String tag) =>
      '$base/Items/$id/Images/Backdrop/0?tag=${encode(tag)}&maxWidth=1280&quality=85';

  static String still(String base, String id, String tag) =>
      '$base/Items/$id/Images/Primary?tag=${encode(tag)}&maxWidth=640&quality=85';

  /// The original file, as is (direct play).
  static String stream(String base, String item, String mediaSource, String container) =>
      '$base/Videos/$item/stream.$container?static=true&mediaSourceId=$mediaSource';

  /// An external text subtitle track, converted to WebVTT by the server.
  static String subtitle(String base, String item, String mediaSource, int index) =>
      '$base/Videos/$item/$mediaSource/Subtitles/$index/Stream.vtt';
}

/// A library the user can browse.
class JellyfinLibrary {
  const JellyfinLibrary({required this.id, required this.name, this.collectionType});
  final String id;
  final String name;
  final String? collectionType;

  @override
  bool operator ==(Object other) =>
      other is JellyfinLibrary && other.id == id && other.name == name && other.collectionType == collectionType;

  @override
  int get hashCode => Object.hash(id, name, collectionType);
}

/// A poster in a row or grid. An episode stands for its show ([episodeId] says which episode to start).
class JellyfinCard {
  const JellyfinCard({
    required this.url,
    required this.title,
    required this.kind,
    this.year,
    this.posterUrl,
    this.caption,
    this.episodeId,
  });

  final String url;
  final String title;
  final JellyfinKind kind;
  final int? year;
  final String? posterUrl;
  final String? caption;
  final String? episodeId;
}

class JellyfinCastMember {
  const JellyfinCastMember({required this.name, this.role});
  final String name;
  final String? role;
}

/// A title's page.
class JellyfinDetails {
  const JellyfinDetails({
    required this.title,
    required this.kind,
    this.year,
    this.description,
    this.genres = const [],
    this.rating,
    this.certification,
    this.status,
    this.posterUrl,
    this.backdropUrl,
    this.externalIds = const {},
    this.cast = const [],
    this.director,
    this.studio,
    this.runtimeMinutes,
  });

  final String title;
  final JellyfinKind kind;
  final int? year;
  final String? description;
  final List<String> genres;
  final double? rating;
  final String? certification;
  final String? status;
  final String? posterUrl;
  final String? backdropUrl;
  final Map<String, String> externalIds;
  final List<JellyfinCastMember> cast;
  final String? director;
  final String? studio;
  final int? runtimeMinutes;
}

/// An episode, with the server's watch state.
class JellyfinEpisode {
  const JellyfinEpisode({
    required this.url,
    this.season,
    required this.number,
    required this.title,
    this.stillUrl,
    this.summary,
    this.airDateMs,
    this.durationMs,
    this.positionMs = 0,
    this.played = false,
  });

  final String url;
  final int? season;
  final double number;
  final String title;
  final String? stillUrl;
  final String? summary;
  final int? airDateMs;
  final int? durationMs;
  final int positionMs;
  final bool played;
}

class JellyfinSubtitle {
  const JellyfinSubtitle({required this.label, this.lang, required this.url, this.isDefault = false});
  final String label;
  final String? lang;
  final String url;
  final bool isDefault;
}

/// One media source (a version of the file) as a direct stream.
class JellyfinStream {
  const JellyfinStream({
    required this.mediaSourceId,
    required this.url,
    required this.container,
    this.quality,
    this.label,
    this.sizeBytes,
    this.audioLangs = const [],
    this.subtitles = const [],
  });

  final String mediaSourceId;
  final String url;
  final String container;
  final String? quality;
  final String? label;
  final int? sizeBytes;
  final List<String> audioLangs;
  final List<JellyfinSubtitle> subtitles;

  /// The player's stream, with the auth headers (the token never goes in the URL).
  MediaStream mediaStream(Map<String, String> headers) => MediaStream(
        url: url,
        quality: quality,
        label: label,
        container: StreamContainer.fromRaw(container) ?? StreamContainer.unknown,
        headers: headers,
        kind: StreamKind.raw,
        audioLang: audioLangs.firstOrNull,
        subtitles: [
          for (final s in subtitles)
            SubtitleRef(url: s.url, label: s.label, lang: s.lang, format: 'vtt', isDefault: s.isDefault),
        ],
      );
}

class JellyfinPlaybackInfo {
  const JellyfinPlaybackInfo({this.playSessionId, required this.streams});
  final String? playSessionId;
  final List<JellyfinStream> streams;
}

/// `POST /Users/AuthenticateByName`'s answer.
class JellyfinAuthResult {
  const JellyfinAuthResult({required this.token, required this.userId, required this.userName, this.serverId});
  final String token;
  final String userId;
  final String userName;
  final String? serverId;
}

/// What a playback report is about.
class JellyfinReport {
  const JellyfinReport({
    required this.itemId,
    required this.mediaSourceId,
    this.playSessionId,
    required this.positionMs,
  });

  final String itemId;
  final String mediaSourceId;
  final String? playSessionId;
  final int positionMs;

  Map<String, Object?> get _base => {
        'ItemId': itemId,
        'MediaSourceId': mediaSourceId,
        'PositionTicks': JellyfinMapping.msToTicks(positionMs < 0 ? 0 : positionMs),
        'PlaySessionId': ?playSessionId,
      };

  /// `POST /Sessions/Playing`.
  Map<String, Object?> get playing => {..._base, 'IsPaused': false, 'CanSeek': true, 'PlayMethod': 'DirectStream'};

  /// `POST /Sessions/Playing/Progress`.
  Map<String, Object?> progress({required bool paused}) => {
        ..._base,
        'IsPaused': paused,
        'CanSeek': true,
        'PlayMethod': 'DirectStream',
        'EventName': paused ? 'Pause' : 'TimeUpdate',
      };

  /// `POST /Sessions/Playing/Stopped`.
  Map<String, Object?> get stopped => _base;
}

/// `GET /Items/Counts?UserId=…`: how many movies and shows a server account can see (one cheap call).
class JellyfinCounts {
  const JellyfinCounts({required this.movies, required this.shows});
  final int movies;
  final int shows;

  static JellyfinCounts? fromJson(Object? json) {
    if (json is! Map) return null;
    final object = json.cast<String, Object?>();
    final movies = JellyfinJson.int_(object, 'MovieCount');
    final shows = JellyfinJson.int_(object, 'SeriesCount');
    if (movies == null && shows == null) return null;
    return JellyfinCounts(movies: movies ?? 0, shows: shows ?? 0);
  }
}

/// Parsing and mapping of server answers (`docs/MEDIA_SERVERS.md`, Shared rules).
abstract final class JellyfinMapping {
  static int ticksToMs(int ticks) => ticks ~/ 10000;
  static int msToTicks(int ms) => ms * 10000;

  /// An ISO date (`2021-09-03T00:00:00.0000000Z`) as UTC epoch ms, read from its first 19 characters.
  static int? dateMs(String raw) {
    if (raw.length < 19) return null;
    int? num(int a, int b) => int.tryParse(raw.substring(a, b));
    final y = num(0, 4);
    final mo = num(5, 7);
    final d = num(8, 10);
    final h = num(11, 13);
    final mi = num(14, 16);
    final s = num(17, 19);
    if (y == null || mo == null || d == null || h == null || mi == null || s == null) return null;
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    return DateTime.utc(y, mo, d, h, mi, s).millisecondsSinceEpoch;
  }

  static String? _primaryTag(Map<String, Object?> item) =>
      JellyfinJson.text(JellyfinJson.object(item, 'ImageTags'), 'Primary');

  /// Movies, shows, home videos, mixed folders; never music, books, photos, playlists or live TV.
  static List<JellyfinLibrary> libraries(Object? json) => [
        for (final item in JellyfinJson.items(json)) ?_library(item),
      ];

  static JellyfinLibrary? _library(Map<String, Object?> item) {
    final kind = JellyfinJson.text(item, 'CollectionType')?.toLowerCase();
    final id = JellyfinJson.text(item, 'Id');
    if (id == null) return null;
    if (kind != null && !const ['movies', 'tvshows', 'homevideos', 'mixed'].contains(kind)) return null;
    return JellyfinLibrary(id: id, name: JellyfinJson.text(item, 'Name') ?? '', collectionType: kind);
  }

  static JellyfinCard? card(String base, Map<String, Object?> item) {
    final type = JellyfinJson.text(item, 'Type');
    if (type == null) return null;
    final year = JellyfinJson.int_(item, 'ProductionYear');
    switch (type) {
      case 'Movie' || 'Video' || 'Series':
        final id = JellyfinJson.text(item, 'Id');
        final title = JellyfinJson.text(item, 'Name');
        if (id == null || title == null) return null;
        final tag = _primaryTag(item);
        return JellyfinCard(
          url: id,
          title: title,
          kind: type == 'Series' ? JellyfinKind.tv : JellyfinKind.movie,
          year: year,
          posterUrl: tag == null ? null : JellyfinPaths.poster(base, id, tag),
        );
      case 'Episode':
        final series = JellyfinJson.text(item, 'SeriesId');
        final title = JellyfinJson.text(item, 'SeriesName') ?? JellyfinJson.text(item, 'Name');
        if (series == null || title == null) return null;
        final s = JellyfinJson.int_(item, 'ParentIndexNumber');
        final e = JellyfinJson.int_(item, 'IndexNumber');
        final caption = e == null ? null : (s == null ? 'E$e' : 'S$s · E$e');
        final tag = JellyfinJson.text(item, 'SeriesPrimaryImageTag');
        return JellyfinCard(
          url: series,
          title: title,
          kind: JellyfinKind.tv,
          year: year,
          posterUrl: tag == null ? null : JellyfinPaths.poster(base, series, tag),
          caption: caption,
          episodeId: JellyfinJson.text(item, 'Id'),
        );
      default:
        return null;
    }
  }

  /// Cards for a list answer, de-duplicated by url (first wins).
  static List<JellyfinCard> cards(String base, Object? json) {
    final out = <JellyfinCard>[];
    for (final item in JellyfinJson.items(json)) {
      final c = card(base, item);
      if (c != null && !out.any((o) => o.url == c.url)) out.add(c);
    }
    return out;
  }

  static JellyfinDetails? details(String base, Map<String, Object?> item) {
    final id = JellyfinJson.text(item, 'Id');
    final title = JellyfinJson.text(item, 'Name');
    if (id == null || title == null) return null;
    final everyone = JellyfinJson.objects(item, 'People');
    List<JellyfinCastMember> people(String type) => [
          for (final p in everyone)
            if (JellyfinJson.text(p, 'Type') == type && JellyfinJson.text(p, 'Name') != null)
              JellyfinCastMember(name: JellyfinJson.text(p, 'Name')!, role: JellyfinJson.text(p, 'Role')),
        ];
    final external = <String, String>{};
    final providers = JellyfinJson.object(item, 'ProviderIds') ?? const {};
    for (final MapEntry(:key, :value) in providers.entries) {
      final k = key.toLowerCase();
      if (const ['imdb', 'tmdb', 'tvdb'].contains(k) && value is String && value.isNotEmpty) external[k] = value;
    }
    final series = JellyfinJson.text(item, 'Type') == 'Series';
    final backdrops = item['BackdropImageTags'];
    final backdrop = backdrops is List && backdrops.isNotEmpty && backdrops.first is String ? backdrops.first as String : null;
    final tag = _primaryTag(item);
    final ticks = JellyfinJson.int_(item, 'RunTimeTicks');
    final studios = JellyfinJson.objects(item, 'Studios');
    return JellyfinDetails(
      title: title,
      kind: series ? JellyfinKind.tv : JellyfinKind.movie,
      year: JellyfinJson.int_(item, 'ProductionYear'),
      description: JellyfinJson.text(item, 'Overview'),
      genres: [
        for (final g in (item['Genres'] as List?) ?? const [])
          if (g is String) g,
      ],
      rating: JellyfinJson.double_(item, 'CommunityRating'),
      certification: JellyfinJson.text(item, 'OfficialRating'),
      status: series ? JellyfinJson.text(item, 'Status') : null,
      posterUrl: tag == null ? null : JellyfinPaths.poster(base, id, tag),
      backdropUrl: backdrop == null ? null : JellyfinPaths.backdrop(base, id, backdrop),
      externalIds: external,
      cast: people('Actor'),
      director: people('Director').firstOrNull?.name,
      studio: studios.isEmpty ? null : JellyfinJson.text(studios.first, 'Name'),
      runtimeMinutes: ticks != null && ticks > 0 ? (ticks / 600000000).round() : null,
    );
  }

  static (int, bool) _userData(Map<String, Object?> item) {
    final data = JellyfinJson.object(item, 'UserData');
    final ticks = JellyfinJson.int_(data, 'PlaybackPositionTicks');
    return (ticks == null ? 0 : ticksToMs(ticks), JellyfinJson.bool_(data, 'Played') ?? false);
  }

  static int? _duration(Map<String, Object?> item) {
    final ticks = JellyfinJson.int_(item, 'RunTimeTicks');
    return ticks != null && ticks > 0 ? ticksToMs(ticks) : null;
  }

  /// A show's episodes in the server's order, without specials (season 0) and missing ones (`Virtual`).
  static List<JellyfinEpisode> episodes(String base, Object? json) {
    final out = <JellyfinEpisode>[];
    final items = JellyfinJson.items(json);
    for (final (index, item) in items.indexed) {
      if (JellyfinJson.int_(item, 'ParentIndexNumber') == 0) continue;
      if (JellyfinJson.text(item, 'LocationType') == 'Virtual') continue;
      final id = JellyfinJson.text(item, 'Id');
      if (id == null) continue;
      final (position, played) = _userData(item);
      final tag = _primaryTag(item);
      final air = JellyfinJson.text(item, 'PremiereDate');
      out.add(JellyfinEpisode(
        url: id,
        season: JellyfinJson.int_(item, 'ParentIndexNumber'),
        number: (JellyfinJson.int_(item, 'IndexNumber') ?? (index + 1)).toDouble(),
        title: JellyfinJson.text(item, 'Name') ?? '',
        stillUrl: tag == null ? null : JellyfinPaths.still(base, id, tag),
        summary: JellyfinJson.text(item, 'Overview'),
        airDateMs: air == null ? null : dateMs(air),
        durationMs: _duration(item),
        positionMs: position,
        played: played,
      ));
    }
    return out;
  }

  /// A movie (or video) as its single episode.
  static JellyfinEpisode? movieEpisode(Map<String, Object?> item) {
    final id = JellyfinJson.text(item, 'Id');
    if (id == null) return null;
    final (position, played) = _userData(item);
    final air = JellyfinJson.text(item, 'PremiereDate');
    return JellyfinEpisode(
      url: id,
      number: 1,
      title: JellyfinJson.text(item, 'Name') ?? '',
      airDateMs: air == null ? null : dateMs(air),
      durationMs: _duration(item),
      positionMs: position,
      played: played,
    );
  }

  /// A local episode's watch state after a refresh: seen is never undone; the server's position wins when it has one.
  static ({bool seen, int positionMs}) mergeWatchState({
    required bool localSeen,
    required int localPositionMs,
    required bool played,
    required int serverPositionMs,
  }) {
    final seen = localSeen || played;
    final position = seen ? 0 : (serverPositionMs > 0 ? serverPositionMs : localPositionMs);
    return (seen: seen, positionMs: position);
  }

  /// The server's container list as one name: `mp4` when the list names it, else its first entry.
  static String container(String raw) {
    final list = [
      for (final part in raw.split(','))
        if (part.trim().isNotEmpty) part.trim().toLowerCase(),
    ];
    if (list.contains('mp4')) return 'mp4';
    return list.firstOrNull ?? 'mkv';
  }

  /// The height bucket a video track's size falls in.
  static String? quality(int width, int height) {
    if (width >= 3800 || height >= 2000) return '2160p';
    if (width >= 1900 || height >= 1000) return '1080p';
    if (width >= 1260 || height >= 700) return '720p';
    return height > 0 ? '${height}p' : null;
  }

  /// `PlaybackInfo` (or an item that carries `MediaSources`): the streams and the play session.
  static JellyfinPlaybackInfo playbackInfo(String base, String itemId, Map<String, Object?> json) {
    final streams = <JellyfinStream>[];
    for (final source in JellyfinJson.objects(json, 'MediaSources')) {
      final sourceId = JellyfinJson.text(source, 'Id');
      if (sourceId == null) continue;
      final container = JellyfinMapping.container(JellyfinJson.text(source, 'Container') ?? '');
      final tracks = JellyfinJson.objects(source, 'MediaStreams');
      List<Map<String, Object?>> of(String type) => [
            for (final t in tracks)
              if (JellyfinJson.text(t, 'Type') == type) t,
          ];
      final video = of('Video').firstOrNull;
      final audio = <String>[];
      for (final track in of('Audio')) {
        final lang = JellyfinJson.text(track, 'Language');
        if (lang != null && !audio.contains(lang)) audio.add(lang);
      }
      final subtitles = <JellyfinSubtitle>[];
      for (final s in of('Subtitle')) {
        if (JellyfinJson.bool_(s, 'IsExternal') != true || JellyfinJson.bool_(s, 'IsTextSubtitleStream') != true) continue;
        final index = JellyfinJson.int_(s, 'Index');
        if (index == null) continue;
        final lang = JellyfinJson.text(s, 'Language');
        subtitles.add(JellyfinSubtitle(
          label: JellyfinJson.text(s, 'DisplayTitle') ?? JellyfinJson.text(s, 'Title') ?? lang ?? 'Track $index',
          lang: lang,
          url: JellyfinPaths.subtitle(base, itemId, sourceId, index),
          isDefault: JellyfinJson.bool_(s, 'IsDefault') ?? false,
        ));
      }
      streams.add(JellyfinStream(
        mediaSourceId: sourceId,
        url: JellyfinPaths.stream(base, itemId, sourceId, container),
        container: container,
        quality: video == null
            ? null
            : quality(JellyfinJson.int_(video, 'Width') ?? 0, JellyfinJson.int_(video, 'Height') ?? 0),
        label: JellyfinJson.text(source, 'Name'),
        sizeBytes: JellyfinJson.int_(source, 'Size'),
        audioLangs: audio,
        subtitles: subtitles,
      ));
    }
    return JellyfinPlaybackInfo(playSessionId: JellyfinJson.text(json, 'PlaySessionId'), streams: streams);
  }

  static JellyfinAuthResult? authResult(Map<String, Object?> json) {
    final user = JellyfinJson.object(json, 'User');
    final token = JellyfinJson.text(json, 'AccessToken');
    final userId = JellyfinJson.text(user, 'Id');
    if (user == null || token == null || userId == null) return null;
    return JellyfinAuthResult(
      token: token,
      userId: userId,
      userName: JellyfinJson.text(user, 'Name') ?? '',
      serverId: JellyfinJson.text(json, 'ServerId') ?? JellyfinJson.text(user, 'ServerId'),
    );
  }
}

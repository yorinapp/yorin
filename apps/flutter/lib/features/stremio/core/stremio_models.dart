/// Stremio models and the response parsers (port of `MediaCore/Stremio/StremioModels.swift`). All parsers skip
/// entries they cannot use.
library;

import 'stremio_json.dart';

/// A catalog entry (`metas[]`): enough for a poster and to open the show page.
class StremioMetaPreview {
  const StremioMetaPreview({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.description,
    this.releaseInfo,
    this.imdbRating,
    this.genres = const [],
  });

  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final String? description;
  final String? releaseInfo;

  /// Out of 10; null when missing or zero.
  final double? imdbRating;
  final List<String> genres;

  int? get year => StremioJson.year(releaseInfo);

  /// The library url `type/id`.
  StremioRef get ref => StremioRef(type, id);
}

/// An episode (or a movie's video) in a meta's `videos`.
class StremioVideo {
  const StremioVideo({
    required this.id,
    this.title,
    this.season,
    this.episode,
    this.releasedMs,
    this.thumbnail,
    this.overview,
    this.rating,
  });

  final String id;
  final String? title;
  final int? season;
  final int? episode;
  final int? releasedMs;
  final String? thumbnail;
  final String? overview;
  final double? rating;
}

/// A meta link (`links[]`): IMDb, genres, cast, share.
class StremioMetaLink {
  const StremioMetaLink({required this.name, required this.category, required this.url});
  final String name;
  final String category;
  final String url;
}

/// A full `meta`.
class StremioMeta {
  const StremioMeta({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.logo,
    this.description,
    this.releaseInfo,
    this.released,
    this.runtime,
    this.imdbRating,
    this.genres = const [],
    this.cast = const [],
    this.directors = const [],
    this.writers = const [],
    this.country,
    this.awards,
    this.status,
    this.imdbId,
    this.tmdbId,
    this.videos = const [],
    this.links = const [],
    this.trailers = const [],
    this.defaultVideoId,
  });

  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? logo;
  final String? description;
  final String? releaseInfo;

  /// The `released` date as given (ISO 8601).
  final String? released;
  final String? runtime;
  final double? imdbRating;
  final List<String> genres;
  final List<String> cast;
  final List<String> directors;
  final List<String> writers;
  final String? country;
  final String? awards;
  final String? status;
  final String? imdbId;

  /// Cinemeta's `moviedb_id`.
  final int? tmdbId;
  final List<StremioVideo> videos;
  final List<StremioMetaLink> links;

  /// YouTube ids of trailers.
  final List<String> trailers;

  /// `behaviorHints.defaultVideoId`: a movie's one playable video.
  final String? defaultVideoId;

  int? get year => StremioJson.year(releaseInfo);

  bool get isMovie => type == 'movie';

  /// The video a movie plays: `defaultVideoId`, its only video, else the meta id.
  String get movieVideoId => defaultVideoId ?? (videos.length == 1 ? videos[0].id : id);

  List<String> get trailerUrls => [for (final id in trailers) youTubeUrl(id)];
}

String youTubeUrl(String ytId) => 'https://www.youtube.com/watch?v=$ytId';

/// A subtitle track from a subtitles add-on or a stream.
class StremioSubtitle {
  const StremioSubtitle({this.id, required this.url, this.lang, this.label});
  final String? id;
  final String url;
  final String? lang;
  final String? label;
}

/// A stream as an add-on returned it; `StremioStreams.map` decides what the app can do with it.
class StremioStream {
  const StremioStream({
    this.url,
    this.ytId,
    this.externalUrl,
    this.infoHash,
    this.fileIdx,
    this.sources = const [],
    this.name,
    this.title,
    this.description,
    this.headers = const {},
    this.notWebReady = false,
    this.bingeGroup,
    this.filename,
    this.videoSize,
    this.videoHash,
    this.subtitles = const [],
    this.responseHeaders = const {},
  });

  final String? url;
  final String? ytId;
  final String? externalUrl;
  final String? infoHash;
  final int? fileIdx;
  final List<String> sources;
  final String? name;
  final String? title;
  final String? description;
  final Map<String, String> headers;
  final bool notWebReady;
  final String? bingeGroup;
  final String? filename;
  final int? videoSize;
  final String? videoHash;
  final List<StremioSubtitle> subtitles;

  /// `behaviorHints.proxyHeaders.response`: headers the add-on wants on the answer the player sees.
  final Map<String, String> responseHeaders;
}

/// `type/id`, how Stremio entries (and episodes, with a video id) are stored in the library.
class StremioRef {
  const StremioRef(this.type, this.id);
  final String type;
  final String id;

  String get url => '$type/$id';

  /// Splits at the first `/`; ids may hold `:` and further `/`.
  static StremioRef? parse(String url) {
    final slash = url.indexOf('/');
    if (slash <= 0) return null;
    final id = url.substring(slash + 1);
    if (id.isEmpty) return null;
    return StremioRef(url.substring(0, slash), id);
  }

  @override
  bool operator ==(Object other) => other is StremioRef && other.type == type && other.id == id;

  @override
  int get hashCode => Object.hash(type, id);

  @override
  String toString() => url;
}

/// Parsers for catalog, meta, stream and subtitles responses.
abstract final class StremioParser {
  /// Catalog `metas[]`, duplicates by id dropped.
  static List<StremioMetaPreview> catalog(List<int> data) {
    final seen = <String>{};
    return [
      for (final obj in StremioJson.objects(StremioJson.object(data), 'metas'))
        if (preview(obj) case final item? when seen.add(item.id)) item,
    ];
  }

  static StremioMetaPreview? preview(Map<String, Object?> obj) {
    final id = StremioJson.text(obj, 'id') ?? StremioJson.text(obj, 'imdb_id');
    final name = StremioJson.text(obj, 'name');
    if (id == null || name == null) return null;
    final genres = StremioJson.list(obj, 'genres');
    return StremioMetaPreview(
      id: id,
      type: StremioJson.text(obj, 'type') ?? 'movie',
      name: name,
      poster: StremioJson.text(obj, 'poster'),
      background: StremioJson.text(obj, 'background'),
      logo: StremioJson.text(obj, 'logo'),
      description: StremioJson.text(obj, 'description'),
      releaseInfo: StremioJson.text(obj, 'releaseInfo') ?? StremioJson.text(obj, 'year'),
      imdbRating: _positive(StremioJson.number(obj, 'imdbRating')),
      genres: genres.isEmpty ? StremioJson.list(obj, 'genre') : genres,
    );
  }

  /// The `meta` object, or null when missing or without an id.
  static StremioMeta? meta(List<int> data) {
    final root = StremioJson.object(data);
    final obj = root?['meta'];
    if (obj is! Map) return null;
    return metaFrom(obj.cast<String, Object?>());
  }

  static StremioMeta? metaFrom(Map<String, Object?> obj) {
    final id = StremioJson.text(obj, 'id') ?? StremioJson.text(obj, 'imdb_id');
    if (id == null) return null;
    final links = <StremioMetaLink>[];
    for (final link in StremioJson.objects(obj, 'links')) {
      final name = StremioJson.text(link, 'name');
      final url = StremioJson.text(link, 'url');
      if (name == null || url == null) continue;
      links.add(StremioMetaLink(name: name, category: StremioJson.text(link, 'category') ?? '', url: url));
    }
    List<String> linked(String category) => [
      for (final l in links)
        if (l.category.toLowerCase() == category.toLowerCase()) l.name,
    ];
    List<String> listOrLinks(List<String> keys, String category) {
      for (final key in keys) {
        final values = StremioJson.list(obj, key);
        if (values.isNotEmpty) return values;
      }
      return linked(category);
    }

    final imdb = StremioJson.text(obj, 'imdb_id') ?? (isImdbId(id) ? id : null);
    final hints = obj['behaviorHints'];
    return StremioMeta(
      id: id,
      type: StremioJson.text(obj, 'type') ?? 'movie',
      name: StremioJson.text(obj, 'name') ?? id,
      poster: StremioJson.text(obj, 'poster'),
      background: StremioJson.text(obj, 'background'),
      logo: StremioJson.text(obj, 'logo'),
      description: StremioJson.text(obj, 'description'),
      releaseInfo: StremioJson.text(obj, 'releaseInfo') ?? StremioJson.text(obj, 'year'),
      released: StremioJson.text(obj, 'released'),
      runtime: StremioJson.text(obj, 'runtime'),
      imdbRating: _positive(StremioJson.number(obj, 'imdbRating')),
      genres: listOrLinks(['genres', 'genre'], 'genres'),
      cast: listOrLinks(['cast'], 'cast'),
      directors: listOrLinks(['director'], 'directors'),
      writers: listOrLinks(['writer'], 'writers'),
      country: StremioJson.text(obj, 'country'),
      awards: StremioJson.text(obj, 'awards'),
      status: StremioJson.text(obj, 'status'),
      imdbId: imdb,
      tmdbId: StremioJson.integer(obj, 'moviedb_id'),
      videos: [
        for (final v in StremioJson.objects(obj, 'videos'))
          ?_video(v),
      ],
      links: links,
      trailers: _trailerIds(obj),
      defaultVideoId: StremioJson.text(hints is Map ? hints.cast<String, Object?>() : null, 'defaultVideoId'),
    );
  }

  static List<String> _trailerIds(Map<String, Object?> obj) {
    var trailers = [
      for (final t in StremioJson.objects(obj, 'trailerStreams'))
        ?StremioJson.text(t, 'ytId'),
    ];
    if (trailers.isEmpty) {
      trailers = [
        for (final t in StremioJson.objects(obj, 'trailers'))
          ?StremioJson.text(t, 'source'),
      ];
    }
    final seen = <String>{};
    return [
      for (final id in trailers)
        if (seen.add(id)) id,
    ];
  }

  static StremioVideo? _video(Map<String, Object?> obj) {
    final id = StremioJson.text(obj, 'id');
    if (id == null) return null;
    return StremioVideo(
      id: id,
      title: StremioJson.text(obj, 'name') ?? StremioJson.text(obj, 'title'),
      season: StremioJson.integer(obj, 'season'),
      episode: StremioJson.integer(obj, 'episode') ?? StremioJson.integer(obj, 'number'),
      releasedMs: StremioJson.dateMs(StremioJson.text(obj, 'released') ?? StremioJson.text(obj, 'firstAired')),
      thumbnail: StremioJson.text(obj, 'thumbnail'),
      overview: StremioJson.text(obj, 'overview') ?? StremioJson.text(obj, 'description'),
      rating: _positive(StremioJson.number(obj, 'rating')),
    );
  }

  /// `streams[]`; entries with none of url, ytId, externalUrl or infoHash are dropped.
  static List<StremioStream> streams(List<int> data) => [
    for (final obj in StremioJson.objects(StremioJson.object(data), 'streams'))
      ?_stream(obj),
  ];

  static StremioStream? _stream(Map<String, Object?> obj) {
    final hintsRaw = obj['behaviorHints'];
    final hints = hintsRaw is Map ? hintsRaw.cast<String, Object?>() : const <String, Object?>{};
    final proxy = hints['proxyHeaders'];
    Map<String, String> stringMap(String key) {
      final map = <String, String>{};
      final raw = proxy is Map ? proxy[key] : null;
      if (raw is Map) {
        raw.forEach((k, v) {
          if (v is String) map['$k'] = v;
        });
      }
      return map;
    }
    final stream = StremioStream(
      url: StremioJson.text(obj, 'url'),
      ytId: StremioJson.text(obj, 'ytId'),
      externalUrl: StremioJson.text(obj, 'externalUrl'),
      infoHash: StremioJson.text(obj, 'infoHash'),
      fileIdx: StremioJson.integer(obj, 'fileIdx'),
      sources: StremioJson.strings(obj, 'sources') ?? const [],
      name: StremioJson.text(obj, 'name'),
      title: StremioJson.text(obj, 'title'),
      description: StremioJson.text(obj, 'description'),
      headers: stringMap('request'),
      notWebReady: StremioJson.boolean(hints, 'notWebReady') ?? false,
      bingeGroup: StremioJson.text(hints, 'bingeGroup'),
      filename: StremioJson.text(hints, 'filename'),
      videoSize: StremioJson.integer(hints, 'videoSize'),
      videoHash: StremioJson.text(hints, 'videoHash'),
      subtitles: _subtitleList(obj['subtitles']),
      responseHeaders: stringMap('response'),
    );
    final usable = stream.url != null || stream.ytId != null || stream.externalUrl != null || stream.infoHash != null;
    return usable ? stream : null;
  }

  /// `subtitles[]`, entries without a url and repeated urls dropped.
  static List<StremioSubtitle> subtitles(List<int> data) => _subtitleList(StremioJson.object(data)?['subtitles']);

  static List<StremioSubtitle> _subtitleList(Object? value) {
    final seen = <String>{};
    final result = <StremioSubtitle>[];
    if (value is! List) return result;
    for (final item in value) {
      if (item is! Map) continue;
      final obj = item.cast<String, Object?>();
      final url = StremioJson.text(obj, 'url');
      if (url == null || !seen.add(url)) continue;
      final label = StremioJson.text(obj, 'label');
      // The language under any of the keys add-ons use, else the label.
      final lang = ['lang', 'language', 'languageCode', 'locale']
              .map((k) => StremioJson.text(obj, k))
              .firstWhere((v) => v != null, orElse: () => null) ??
          label;
      result.add(StremioSubtitle(id: StremioJson.text(obj, 'id'), url: url, lang: lang, label: label));
    }
    return result;
  }

  /// `tt` followed by digits only.
  static bool isImdbId(String id) {
    if (id.length <= 2 || !id.startsWith('tt')) return false;
    return id.substring(2).codeUnits.every((c) => c >= 0x30 && c <= 0x39);
  }

  static double? _positive(double? value) => value != null && value > 0 ? value : null;
}

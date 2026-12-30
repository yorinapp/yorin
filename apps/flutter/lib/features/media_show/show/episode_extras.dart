/// Extra facts about episodes from the source, ani.zip and Cinemeta, and the Cinemeta meta (port of
/// `EpisodeExtras.swift`).
library;

import 'dart:convert';

import '../../../domain/media/media_http.dart';
import '../../../sources/media/media_models.dart';

class EpisodeExtra {
  const EpisodeExtra({this.airDate, this.runtimeMinutes, this.rating, this.title, this.image});

  final DateTime? airDate;
  final int? runtimeMinutes;
  final double? rating;
  final String? title;
  final String? image;

  bool get isEmpty => airDate == null && runtimeMinutes == null && rating == null && title == null && image == null;

  EpisodeExtra orElse(EpisodeExtra? other) => other == null
      ? this
      : EpisodeExtra(
          airDate: airDate ?? other.airDate,
          runtimeMinutes: runtimeMinutes ?? other.runtimeMinutes,
          rating: rating ?? other.rating,
          title: title ?? other.title,
          image: image ?? other.image,
        );

  EpisodeExtra copyWith({double? rating}) => EpisodeExtra(
        airDate: airDate,
        runtimeMinutes: runtimeMinutes,
        rating: rating ?? this.rating,
        title: title,
        image: image,
      );
}

abstract final class EpisodeExtras {
  /// ani.zip's `/mappings` answer: episodes keyed by number.
  static Map<int, EpisodeExtra> fromAniZip(String body) {
    final Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return const {};
    }
    final episodes = root is Map ? root['episodes'] : null;
    if (episodes is! Map) return const {};
    final result = <int, EpisodeExtra>{};
    for (final entry in episodes.entries) {
      final number = int.tryParse('${entry.key}');
      final item = entry.value;
      if (number == null || item is! Map) continue;
      final titles = item['title'] is Map ? item['title'] as Map : const {};
      final title = _text(titles['en']) ?? _text(titles['x-jat']);
      final runtime = _number(item['runtime']) ?? _number(item['length']);
      final rating = _number(item['rating']);
      result[number] = EpisodeExtra(
        airDate: parseDate(_text(item['airDateUtc']) ?? _text(item['airDate']) ?? _text(item['airdate'])),
        runtimeMinutes: runtime != null && runtime > 0 ? runtime.toInt() : null,
        rating: rating != null && rating > 0 && rating <= 10 ? rating : null,
        title: title != null && !isGeneric(title) ? title : null,
        image: _text(item['image']),
      );
    }
    return result;
  }

  static EpisodeExtra fromSource(MediaEpisode episode) {
    final raw = episode.airDate ?? _text(episode.extra['aired']) ?? _text(episode.extra['releaseDate']);
    final score = _number(episode.extra['rating']) ?? _number(episode.extra['score']);
    final rating = score == null ? null : (score > 10 ? score / 10 : score);
    return EpisodeExtra(airDate: parseDate(raw), rating: rating != null && rating > 0 ? rating : null);
  }

  static DateTime? parseDate(String? raw) {
    final text = raw?.trim();
    if (text == null || text.isEmpty) return null;
    return DateTime.tryParse(text.length <= 10 ? '${text}T00:00:00Z' : text);
  }

  static final _genericTitle = RegExp(r'^(episode|ep\.?)\s*\d+$', caseSensitive: false);

  static bool isGeneric(String title) => _genericTitle.hasMatch(title.trim());

  /// ani.zip: the episode's number, Cinemeta: (season, episode).
  static EpisodeExtra? merged({
    required String url,
    required double number,
    required double season,
    required Map<String, EpisodeExtra> source,
    required Map<int, EpisodeExtra> aniZip,
    required Map<(int, int), EpisodeExtra> cinemeta,
  }) {
    final whole = number == number.roundToDouble() && number >= 0 ? number.toInt() : null;
    final catalogue = whole == null ? null : aniZip[whole] ?? cinemeta[((season < 1 ? 1 : season.toInt()), whole)];
    final own = source[url];
    return own == null ? catalogue : own.orElse(catalogue);
  }

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

  static double? _number(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);
}

/// ani.zip, the anime id mapper that also carries episode titles, stills and ratings.
abstract final class AniZipClient {
  static Future<Map<int, EpisodeExtra>> episodes(MediaHttp http, {int? anilistId, int? malId}) async {
    final query = anilistId != null ? 'anilist_id=$anilistId' : (malId != null ? 'mal_id=$malId' : null);
    if (query == null) return const {};
    try {
      final response = await http.get('https://api.ani.zip/mappings?$query');
      return response.status == 200 ? EpisodeExtras.fromAniZip(response.text) : const {};
    } on Object {
      return const {};
    }
  }
}

class CinemetaMeta {
  const CinemetaMeta({
    required this.imdbId,
    this.cast = const [],
    this.directors = const [],
    this.writers = const [],
    this.genres = const [],
    this.imdbRating,
    this.runtime,
    this.releaseInfo,
    this.country,
    this.awards,
    this.background,
    this.logo,
    this.name,
    this.poster,
    this.description,
    this.tmdbId,
    this.trailers = const [],
    this.videos = const {},
  });

  final String imdbId;
  final List<String> cast;
  final List<String> directors;
  final List<String> writers;
  final List<String> genres;
  final double? imdbRating;
  final String? runtime;
  final String? releaseInfo;
  final String? country;
  final String? awards;
  final String? background;

  /// The transparent title wordmark Stremio shows over the backdrop.
  final String? logo;
  final String? name;
  final String? poster;
  final String? description;
  final int? tmdbId;
  final List<String> trailers;
  final Map<(int, int), EpisodeExtra> videos;

  CinemetaMeta withVideos(Map<(int, int), EpisodeExtra> videos) => CinemetaMeta(
        imdbId: imdbId,
        cast: cast,
        directors: directors,
        writers: writers,
        genres: genres,
        imdbRating: imdbRating,
        runtime: runtime,
        releaseInfo: releaseInfo,
        country: country,
        awards: awards,
        background: background,
        logo: logo,
        name: name,
        poster: poster,
        description: description,
        tmdbId: tmdbId,
        trailers: trailers,
        videos: videos,
      );

  static const baseUrl = 'https://v3-cinemeta.strem.io';

  /// `/meta/{series|movie}/{imdbId}.json`.
  static Future<CinemetaMeta?> fetch(MediaHttp http, String imdbId, {required bool movie}) async {
    try {
      final response = await http.get('$baseUrl/meta/${movie ? 'movie' : 'series'}/$imdbId.json');
      return response.status == 200 ? parse(response.text) : null;
    } on Object {
      return null;
    }
  }

  static CinemetaMeta? parse(String body) {
    final Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return null;
    }
    final meta = root is Map ? root['meta'] : null;
    if (meta is! Map) return null;
    final id = _text(meta['imdb_id']) ?? _text(meta['id']);
    if (id == null) return null;
    final rating = double.tryParse('${meta['imdbRating'] ?? ''}');
    final tmdb = meta['moviedb_id'] is num ? (meta['moviedb_id'] as num).toInt() : null;
    final trailers = <String>[];
    for (final t in _objects(meta['trailerStreams'])) {
      final y = _text(t['ytId']);
      if (y != null) trailers.add(y);
    }
    for (final t in _objects(meta['trailers'])) {
      final type = _text(t['type']);
      final source = _text(t['source']);
      if ((type == null || type.toLowerCase() == 'trailer') && source != null) trailers.add(source);
    }
    final videos = <(int, int), EpisodeExtra>{};
    for (final v in _objects(meta['videos'])) {
      final season = _int(v['season']);
      final episode = _int(v['episode']) ?? _int(v['number']);
      if (season == null || episode == null) continue;
      final r = _double(v['rating']);
      videos[(season, episode)] = EpisodeExtra(
        airDate: EpisodeExtras.parseDate(_text(v['released']) ?? _text(v['firstAired'])),
        rating: r != null && r > 0 ? r : null,
        title: _text(v['name']) ?? _text(v['title']),
        image: _text(v['thumbnail']),
      );
    }
    final runtime = _text(meta['runtime']);
    return CinemetaMeta(
      imdbId: id,
      cast: _list(meta['cast']),
      directors: _list(meta['director']).isNotEmpty ? _list(meta['director']) : _list(meta['directors']),
      writers: _list(meta['writer']).isNotEmpty ? _list(meta['writer']) : _list(meta['writers']),
      genres: _list(meta['genres']).isNotEmpty ? _list(meta['genres']) : _list(meta['genre']),
      imdbRating: rating != null && rating > 0 ? rating : null,
      runtime: runtime,
      releaseInfo: _text(meta['releaseInfo']) ?? _text(meta['year']),
      country: _text(meta['country']),
      awards: _text(meta['awards']),
      background: _text(meta['background']),
      logo: _text(meta['logo']),
      name: _text(meta['name']),
      poster: _text(meta['poster']),
      description: _text(meta['description']),
      tmdbId: tmdb != null && tmdb > 0 ? tmdb : null,
      trailers: trailers.toSet().toList(),
      videos: videos,
    );
  }

  /// A source detail's IMDb id (`tt123`) from its extra fields or its id.
  static String? imdbIdOf(MediaDetail detail) {
    final candidates = [
      _text(detail.extra['imdbId']),
      _text(detail.extra['imdb_id']),
      _text(detail.extra['imdb']),
      detail.item.id,
    ];
    return candidates.whereType<String>().where((c) => RegExp(r'^tt\d+$').hasMatch(c)).firstOrNull;
  }

  static List<String> _list(Object? v) => switch (v) {
        final List<dynamic> l => [for (final s in l) if (s is String && s.isNotEmpty) s],
        final String s => [for (final p in s.split(',')) if (p.trim().isNotEmpty) p.trim()],
        _ => const [],
      };

  static List<Map> _objects(Object? v) => [if (v is List) for (final o in v) if (o is Map) o];
  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
  static int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
  static double? _double(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
}

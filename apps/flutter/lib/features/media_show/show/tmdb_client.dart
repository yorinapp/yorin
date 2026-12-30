/// TMDB for movie and show pages: cast, certification, networks, season art, recommendations, trailers (port of
/// `TMDB.swift`). The read token comes from config (`--dart-define=TMDB_READ_TOKEN=...`), never from source.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media/media_http.dart';

class TmdbCastMember {
  const TmdbCastMember({required this.id, required this.name, this.character, this.profileUrl});
  final int id;
  final String name;
  final String? character;
  final String? profileUrl;
}

class TmdbTitle {
  const TmdbTitle({required this.id, required this.isTv, required this.title, this.year, this.posterUrl});
  final int id;
  final bool isTv;
  final String title;
  final int? year;
  final String? posterUrl;
}

class TmdbSeasonArt {
  const TmdbSeasonArt({this.name, this.posterUrl});
  final String? name;
  final String? posterUrl;
}

class TmdbDetails {
  const TmdbDetails({
    required this.id,
    required this.isTv,
    this.runtimeMinutes,
    this.tagline,
    this.voteAverage,
    this.voteCount = 0,
    this.certification,
    this.networks = const [],
    this.seasons,
    this.seasonArt = const {},
    this.episodes,
    this.firstYear,
    this.lastYear,
    this.status,
    this.cast = const [],
    this.recommendations = const [],
    this.trailerKey,
  });

  final int id;
  final bool isTv;
  final int? runtimeMinutes;
  final String? tagline;
  final double? voteAverage;
  final int voteCount;
  final String? certification;
  final List<String> networks;
  final int? seasons;
  final Map<int, TmdbSeasonArt> seasonArt;
  final int? episodes;
  final int? firstYear;
  final int? lastYear;
  final String? status;
  final List<TmdbCastMember> cast;
  final List<TmdbTitle> recommendations;
  final String? trailerKey;

  /// Out of 10; a handful of votes isn't a rating.
  double? get rating => voteAverage != null && voteAverage! > 0 && voteCount >= 20 ? voteAverage : null;

  String get webUrl => 'https://www.themoviedb.org/${isTv ? 'tv' : 'movie'}/$id';
}

class TmdbClient {
  TmdbClient({required this.http, this.token});

  static const base = 'https://api.themoviedb.org/3';
  static const imageBase = 'https://image.tmdb.org/t/p/';

  final MediaHttp http;
  final String? token;

  bool get isAvailable => (token ?? '').trim().isNotEmpty;

  final _details = <String, TmdbDetails>{};
  final _find = <String, int>{};

  Future<int?> find(String imdbId, {required bool isTv}) async {
    final key = '$imdbId:$isTv';
    if (_find[key] != null) return _find[key];
    final root = await _get('/find/$imdbId', {'external_source': 'imdb_id'});
    final results = root?[isTv ? 'tv_results' : 'movie_results'];
    final id = results is List && results.isNotEmpty && results.first is Map ? (results.first as Map)['id'] : null;
    if (id is! int) return null;
    return _find[key] = id;
  }

  Future<TmdbDetails?> details(int id, {required bool isTv}) async {
    final key = '$id:$isTv';
    final hit = _details[key];
    if (hit != null) return hit;
    final extras = 'credits,recommendations,videos,${isTv ? 'content_ratings' : 'release_dates'}';
    final root = await _get('/${isTv ? 'tv' : 'movie'}/$id', {'append_to_response': extras});
    if (root == null) return null;
    return _details[key] = parseDetails(root, id: id, isTv: isTv);
  }

  static TmdbDetails parseDetails(Map root, {required int id, required bool isTv}) {
    final runtimes = [if (root['episode_run_time'] is List) for (final r in root['episode_run_time'] as List) if (r is int) r];
    final runtime = root['runtime'] is int && (root['runtime'] as int) > 0 ? root['runtime'] as int : runtimes.firstOrNull;
    final credits = root['credits'] is Map ? (root['credits'] as Map)['cast'] : null;
    final recommended = root['recommendations'] is Map ? (root['recommendations'] as Map)['results'] : null;
    final videos = root['videos'] is Map ? (root['videos'] as Map)['results'] : null;
    final trailers = [
      if (videos is List)
        for (final v in videos)
          if (v is Map && v['site'] == 'YouTube' && v['type'] == 'Trailer') v,
    ];
    final trailer = trailers.where((v) => v['official'] == true).firstOrNull ?? trailers.firstOrNull;
    final tagline = root['tagline'];
    return TmdbDetails(
      id: id,
      isTv: isTv,
      runtimeMinutes: runtime,
      tagline: tagline is String && tagline.isNotEmpty ? tagline : null,
      voteAverage: (root['vote_average'] as num?)?.toDouble(),
      voteCount: root['vote_count'] is int ? root['vote_count'] as int : 0,
      networks: [
        if (root['networks'] is List)
          for (final n in root['networks'] as List) if (n is Map && n['name'] is String) n['name'] as String,
      ],
      seasons: root['number_of_seasons'] as int?,
      seasonArt: _seasonArt(root['seasons']),
      episodes: root['number_of_episodes'] as int?,
      firstYear: _year(root['first_air_date'] ?? root['release_date']),
      lastYear: isTv ? _year(root['last_air_date']) : null,
      status: root['status'] as String?,
      certification: isTv ? _tvCertification(root) : _movieCertification(root),
      cast: [
        if (credits is List)
          for (final m in credits.take(30))
            if (m is Map && m['id'] is int && m['name'] is String)
              TmdbCastMember(
                id: m['id'] as int,
                name: m['name'] as String,
                character: m['character'] is String && (m['character'] as String).isNotEmpty ? m['character'] as String : null,
                profileUrl: _image(m['profile_path'], 'w185'),
              ),
      ],
      recommendations: [
        if (recommended is List)
          for (final r in recommended) ?(r is Map ? titleFrom(r, defaultTv: isTv) : null),
      ],
      trailerKey: trailer?['key'] as String?,
    );
  }

  /// Episode ratings of a show's seasons, by (season, episode).
  Future<Map<(int, int), double>> episodeRatings(int id, List<int> seasons) async {
    final ratings = <(int, int), double>{};
    final wanted = seasons.where((s) => s > 0).toList()..sort();
    for (var start = 0; start < wanted.length; start += 20) {
      final chunk = wanted.sublist(start, start + 20 > wanted.length ? wanted.length : start + 20);
      final root = await _get('/tv/$id', {'append_to_response': chunk.map((s) => 'season/$s').join(',')});
      if (root == null) continue;
      for (final season in chunk) {
        final data = root['season/$season'];
        final episodes = data is Map ? data['episodes'] : null;
        if (episodes is! List) continue;
        for (final e in episodes) {
          if (e is! Map) continue;
          final number = e['episode_number'];
          final average = (e['vote_average'] as num?)?.toDouble();
          if (number is int && average != null && average > 0 && (e['vote_count'] as int? ?? 0) >= 1) {
            ratings[(season, number)] = average;
          }
        }
      }
    }
    return ratings;
  }

  Future<String?> imdbId(TmdbTitle title) async {
    final root = await _get('/${title.isTv ? 'tv' : 'movie'}/${title.id}/external_ids', const {});
    final id = root?['imdb_id'];
    return id is String && id.startsWith('tt') ? id : null;
  }

  static TmdbTitle? titleFrom(Map item, {required bool defaultTv}) {
    final id = item['id'];
    if (id is! int) return null;
    final type = item['media_type'];
    final isTv = type is String ? type == 'tv' : defaultTv;
    final name = item['title'] ?? item['name'];
    if (name is! String) return null;
    return TmdbTitle(
      id: id,
      isTv: isTv,
      title: name,
      year: _year(item['release_date'] ?? item['first_air_date']),
      posterUrl: _image(item['poster_path'], 'w342'),
    );
  }

  static Map<int, TmdbSeasonArt> _seasonArt(Object? value) {
    final result = <int, TmdbSeasonArt>{};
    if (value is! List) return result;
    for (final s in value) {
      if (s is! Map || s['season_number'] is! int) continue;
      final number = s['season_number'] as int;
      final name = (s['name'] as String? ?? '').trim();
      final generic = name.isEmpty || name == 'Specials' || name == 'Season $number';
      final art = TmdbSeasonArt(name: generic ? null : name, posterUrl: _image(s['poster_path'], 'w342'));
      if (art.name != null || art.posterUrl != null) result[number] = art;
    }
    return result;
  }

  static String? _image(Object? path, String size) =>
      path is String && path.isNotEmpty ? '$imageBase$size$path' : null;

  static int? _year(Object? value) => value is String && value.length >= 4 ? int.tryParse(value.substring(0, 4)) : null;

  static String? _movieCertification(Map root) {
    final results = root['release_dates'] is Map ? (root['release_dates'] as Map)['results'] : null;
    if (results is! List) return null;
    for (final r in results) {
      if (r is Map && r['iso_3166_1'] == 'US' && r['release_dates'] is List) {
        for (final d in r['release_dates'] as List) {
          final c = d is Map ? d['certification'] : null;
          if (c is String && c.isNotEmpty) return c;
        }
      }
    }
    return null;
  }

  static String? _tvCertification(Map root) {
    final results = root['content_ratings'] is Map ? (root['content_ratings'] as Map)['results'] : null;
    if (results is! List) return null;
    for (final r in results) {
      if (r is Map && r['iso_3166_1'] == 'US' && r['rating'] is String && (r['rating'] as String).isNotEmpty) {
        return r['rating'] as String;
      }
    }
    return null;
  }

  Future<Map?> _get(String path, Map<String, String> query) async {
    final token = this.token;
    if (token == null || token.trim().isEmpty) return null;
    final uri = Uri.parse('$base$path').replace(queryParameters: query.isEmpty ? null : query);
    try {
      final response = await http.get(uri.toString(),
          headers: {'Authorization': 'Bearer ${token.trim()}', 'Accept': 'application/json'});
      if (response.status != 200) return null;
      final json = jsonDecode(response.text);
      return json is Map ? json : null;
    } on Object {
      return null;
    }
  }
}

/// The TMDB read token from config; empty when the build has none (TMDB extras are then left out).
const tmdbReadToken = String.fromEnvironment('TMDB_READ_TOKEN');

final showHttpProvider = Provider<MediaHttp>((ref) => DioMediaHttp());

final tmdbClientProvider = Provider<TmdbClient>(
  (ref) => TmdbClient(http: ref.watch(showHttpProvider), token: tmdbReadToken),
);

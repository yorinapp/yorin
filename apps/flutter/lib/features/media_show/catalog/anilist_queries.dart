/// AniList GraphQL requests and lenient parsing (port of `AniListQueries` and `AniListParser`).
library;

import 'dart:convert';

import '../../../domain/discover/see_all.dart' show anilistDecadeRange;
import 'catalog_models.dart';

abstract final class AniListQueries {
  static const endpoint = 'https://graphql.anilist.co/';

  static const _fields = '''
id idMal title { romaji english native userPreferred } synonyms format status episodes season seasonYear startDate { year } averageScore popularity genres isAdult coverImage { extraLarge large color } bannerImage description(asHtml: false) nextAiringEpisode { episode airingAt }''';

  static const _browse = '''
query (\$page: Int, \$perPage: Int, \$sort: [MediaSort], \$season: MediaSeason, \$seasonYear: Int, \$format: MediaFormat, \$genre: String, \$search: String, \$isAdult: Boolean, \$startDate_greater: FuzzyDateInt, \$startDate_lesser: FuzzyDateInt) { Page(page: \$page, perPage: \$perPage) { pageInfo { hasNextPage } media(type: ANIME, sort: \$sort, season: \$season, seasonYear: \$seasonYear, format: \$format, genre: \$genre, search: \$search, isAdult: \$isAdult, startDate_greater: \$startDate_greater, startDate_lesser: \$startDate_lesser) { $_fields } } }''';

  static const _recommendations = '''
query (\$id: Int) { Media(id: \$id, type: ANIME) { recommendations(sort: RATING_DESC, perPage: 15) { nodes { mediaRecommendation { $_fields } } } } }''';

  static const _schedule = '''
query (\$page: Int, \$from: Int, \$to: Int) { Page(page: \$page, perPage: 50) { pageInfo { hasNextPage } airingSchedules(airingAt_greater: \$from, airingAt_lesser: \$to, sort: TIME) { id episode airingAt media { $_fields } } } }''';

  static const _media = 'query (\$id: Int) { Media(id: \$id, type: ANIME) { $_fields } }';

  static const _nextAiring = '''
query (\$ids: [Int]) { Page(perPage: 50) { media(id_in: \$ids, type: ANIME) { id nextAiringEpisode { episode airingAt } } } }''';

  static String browse(CatalogQuery query, {required int page, required int perPage}) {
    final v = <String, Object?>{'page': page, 'perPage': perPage, 'sort': [query.sort.rawValue]};
    if (query.season != null) v['season'] = query.season!.rawValue;
    if (query.year != null) v['seasonYear'] = query.year;
    if (query.decade != null) {
      final range = anilistDecadeRange(query.decade!);
      v['startDate_greater'] = range.greater;
      v['startDate_lesser'] = range.lesser;
    }
    if (query.format != null) v['format'] = query.format!.rawValue;
    if (query.genre != null) v['genre'] = query.genre;
    final s = query.search;
    if (s != null && s.trim().isNotEmpty) v['search'] = s;
    // Unset means both; the adult switch is off unless the user turned it on.
    if (!query.adult) v['isAdult'] = false;
    return _body(_browse, v);
  }

  static String recommendations(int id) => _body(_recommendations, {'id': id});

  /// Epoch seconds, both exclusive as AniList treats them.
  static String schedule({required int from, required int to, required int page}) =>
      _body(_schedule, {'page': page, 'from': from, 'to': to});

  static String media(int id) => _body(_media, {'id': id});

  /// The next airing episode of up to 50 AniList ids (iOS `AniListAiringClient.query`).
  static String nextAiring(List<int> ids) => _body(_nextAiring, {'ids': ids});

  /// Sorted keys, so the same request always hashes to the same cache key.
  static String _body(String query, Map<String, Object?> variables) {
    final sorted = Map.fromEntries(variables.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
    return jsonEncode({'query': query, 'variables': sorted});
  }

  /// The AniList season a date falls in: Winter is January to March.
  static (CatalogSeason, int) season(DateTime date) {
    final season = switch (date.month) {
      <= 3 => CatalogSeason.winter,
      <= 6 => CatalogSeason.spring,
      <= 9 => CatalogSeason.summer,
      _ => CatalogSeason.fall,
    };
    return (season, date.year);
  }

  /// The genres AniList offers, in the order the chips show them.
  static const genres = [
    'Action', 'Adventure', 'Comedy', 'Drama', 'Fantasy', 'Romance', 'Sci-Fi', 'Slice of Life', 'Mystery', //
    'Supernatural', 'Sports', 'Psychological', 'Thriller', 'Horror', 'Mecha', 'Music', 'Mahou Shoujo',
  ];
}

/// Lenient parsing of AniList responses: anything missing or malformed is skipped, never thrown.
abstract final class AniListParser {
  static CatalogPage page(String body) {
    final page = _data(body)?['Page'];
    if (page is! Map) return const CatalogPage(items: [], hasNextPage: false);
    final items = [
      for (final m in (page['media'] as List?) ?? const []) ?media(m),
    ];
    final info = page['pageInfo'];
    return CatalogPage(items: items, hasNextPage: info is Map && info['hasNextPage'] == true);
  }

  static List<CatalogMedia> recommendations(String body) {
    final media = _data(body)?['Media'];
    final nodes = media is Map && media['recommendations'] is Map ? (media['recommendations'] as Map)['nodes'] : null;
    return [
      if (nodes is List)
        for (final n in nodes)
          if (n is Map) ?AniListParser.media(n['mediaRecommendation']),
    ];
  }

  /// The entries and whether AniList has another page.
  static (List<AiringEntry>, bool) schedule(String body) {
    final page = _data(body)?['Page'];
    if (page is! Map) return (const [], false);
    final entries = <AiringEntry>[];
    for (final e in (page['airingSchedules'] as List?) ?? const []) {
      if (e is! Map) continue;
      final m = media(e['media']);
      final id = _int(e['id']);
      final ep = _int(e['episode']);
      final at = _int(e['airingAt']);
      if (m == null || id == null || ep == null || at == null) continue;
      entries.add(AiringEntry(
        id: id,
        episode: ep,
        airingAt: DateTime.fromMillisecondsSinceEpoch(at * 1000),
        media: m,
      ));
    }
    final info = page['pageInfo'];
    return (entries, info is Map && info['hasNextPage'] == true);
  }

  static CatalogMedia? single(String body) => media(_data(body)?['Media']);

  static CatalogMedia? media(Object? element) {
    if (element is! Map) return null;
    final id = _int(element['id']);
    if (id == null) return null;
    final title = element['title'] is Map ? element['title'] as Map : const {};
    final cover = element['coverImage'] is Map ? element['coverImage'] as Map : const {};
    final next = element['nextAiringEpisode'] is Map ? element['nextAiringEpisode'] as Map : const {};
    final start = element['startDate'] is Map ? element['startDate'] as Map : const {};
    final airing = _int(next['airingAt']);
    return CatalogMedia(
      id: id,
      idMal: _int(element['idMal']),
      romaji: _string(title['romaji']),
      english: _string(title['english']),
      native: _string(title['native']),
      userPreferred: _string(title['userPreferred']),
      synonyms: [for (final s in (element['synonyms'] as List?) ?? const []) ?_string(s)],
      format: _string(element['format']),
      status: _string(element['status']),
      episodes: _int(element['episodes']),
      season: _string(element['season']),
      seasonYear: _int(element['seasonYear']),
      year: _int(start['year']),
      averageScore: _int(element['averageScore']),
      popularity: _int(element['popularity']),
      genres: [for (final g in (element['genres'] as List?) ?? const []) ?_string(g)],
      isAdult: element['isAdult'] == true,
      cover: _string(cover['extraLarge']) ?? _string(cover['large']),
      color: _string(cover['color']),
      banner: _string(element['bannerImage']),
      description: _string(element['description']) == null ? null : plainText(element['description'] as String),
      nextEpisode: _int(next['episode']),
      nextAiringAt: airing == null ? null : DateTime.fromMillisecondsSinceEpoch(airing * 1000),
    );
  }

  /// AniList descriptions carry `<br>` and `<i>`; Discover shows plain text.
  static String plainText(String html) {
    var text = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    text = text.replaceAll(RegExp('<[^>]+>'), '');
    for (final (entity, value) in const [
      ('&amp;', '&'), ('&quot;', '"'), ('&#039;', "'"), ('&lt;', '<'), ('&gt;', '>'), //
    ]) {
      text = text.replaceAll(entity, value);
    }
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return text.trim();
  }

  /// AniList id to (episode, airing time) for a [AniListQueries.nextAiring] answer; titles without a next episode
  /// are left out (iOS `AniListAiringClient.parse`).
  static Map<int, ({int episode, DateTime airingAt})> nextAiring(String body) {
    final media = (_data(body)?['Page'] as Map?)?['media'];
    final result = <int, ({int episode, DateTime airingAt})>{};
    if (media is! List) return result;
    for (final entry in media) {
      if (entry is! Map) continue;
      final id = _int(entry['id']);
      final next = entry['nextAiringEpisode'];
      if (id == null || next is! Map) continue;
      final episode = _int(next['episode']);
      final at = _int(next['airingAt']);
      if (episode == null || at == null) continue;
      result.putIfAbsent(id, () => (episode: episode, airingAt: DateTime.fromMillisecondsSinceEpoch(at * 1000)));
    }
    return result;
  }

  static Map? _data(String body) {
    try {
      final root = jsonDecode(body);
      return root is Map && root['data'] is Map ? root['data'] as Map : null;
    } on FormatException {
      return null;
    }
  }

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  static String? _string(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
}

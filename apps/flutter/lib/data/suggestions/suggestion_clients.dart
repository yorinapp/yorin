/// The three public APIs behind the Recommended row (docs/suggestions.md): AniList (GraphQL), MangaUpdates v1 and
/// Jikan v4 (MyAnimeList). No login. Each client reads one answer and maps it onto [SuggestionRecommendation]; the
/// parsers are static so tests feed them recorded JSON.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/media/media_http.dart';
import '../../domain/suggestions/suggestions.dart';

/// Thrown when a provider answers with an error status or something that is not JSON.
class SuggestionProviderException implements Exception {
  const SuggestionProviderException(this.provider, this.detail);
  final SuggestionProvider provider;
  final String detail;

  @override
  String toString() => 'SuggestionProviderException(${provider.name}): $detail';
}

Object? _json(SuggestionProvider provider, MediaHttpResponse response) {
  if (response.status < 200 || response.status >= 300) {
    throw SuggestionProviderException(provider, 'status ${response.status}');
  }
  try {
    return jsonDecode(response.text);
  } on FormatException {
    throw SuggestionProviderException(provider, 'not JSON');
  }
}

int? _int(Object? value) => value is num ? value.toInt() : null;

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

/// AniList's GraphQL endpoint.
class AniListSuggestionsClient {
  const AniListSuggestionsClient(this._http);

  static const endpoint = 'https://graphql.anilist.co';

  /// One search for the series; [type] is `MANGA` or `ANIME`.
  static const searchQuery = r'''
query ($search: String, $type: MediaType) {
  Page(perPage: 6) {
    media(search: $search, type: $type, format_not_in: [NOVEL]) {
      id idMal title { romaji english native } synonyms
    }
  }
}''';

  static const recommendationsQuery = r'''
query ($id: Int, $type: MediaType) {
  Media(id: $id, type: $type) {
    recommendations(sort: [RATING_DESC], perPage: 25) {
      nodes {
        rating
        mediaRecommendation { id idMal title { userPreferred romaji english native } synonyms coverImage { large } }
      }
    }
  }
}''';

  final MediaHttp _http;

  Future<Object?> _post(String query, Map<String, Object?> variables) async {
    final response = await _http.send(
      MediaHttpMethod.post,
      endpoint,
      headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: Uint8List.fromList(utf8.encode(jsonEncode({'query': query, 'variables': variables}))),
    );
    return _json(SuggestionProvider.anilist, response);
  }

  Future<List<AniListCandidate>> search(String title, {required bool anime}) async =>
      parseSearch(await _post(searchQuery, {'search': title, 'type': anime ? 'ANIME' : 'MANGA'}));

  Future<List<SuggestionRecommendation>> recommendations(int id, {required bool anime}) async =>
      parseRecommendations(await _post(recommendationsQuery, {'id': id, 'type': anime ? 'ANIME' : 'MANGA'}));

  static List<AniListCandidate> parseSearch(Object? root) {
    final page = root is Map && root['data'] is Map ? (root['data'] as Map)['Page'] : null;
    final media = page is Map ? page['media'] : null;
    return [
      for (final m in media is List ? media : const [])
        if (m is Map && _int(m['id']) != null)
          AniListCandidate(
            id: _int(m['id'])!,
            idMal: _int(m['idMal']),
            romaji: _text(_map(m['title'])['romaji']),
            english: _text(_map(m['title'])['english']),
            native: _text(_map(m['title'])['native']),
            synonyms: [for (final s in m['synonyms'] is List ? m['synonyms'] as List : const []) ?_text(s)],
          ),
    ];
  }

  /// The rated recommendations in AniList's order (the query sorts by rating); down-voted ones are dropped later by
  /// `mergeRecommendations`, which reads [SuggestionRecommendation.rating].
  static List<SuggestionRecommendation> parseRecommendations(Object? root) {
    final data = root is Map ? _map(root['data']) : const <Object?, Object?>{};
    final recs = _map(data['Media'])['recommendations'];
    final nodes = recs is Map && recs['nodes'] is List ? recs['nodes'] as List : const [];
    final out = <SuggestionRecommendation>[];
    for (final node in nodes) {
      if (node is! Map) continue;
      final entry = node['mediaRecommendation'];
      if (entry is! Map) continue;
      final id = _int(entry['id']);
      final title = _map(entry['title']);
      final main = _text(title['userPreferred']) ?? _text(title['romaji']) ?? _text(title['english']);
      if (id == null || main == null) continue;
      out.add(
        SuggestionRecommendation(
          id: id,
          malId: _int(entry['idMal']),
          title: main,
          altTitles: [
            ?_text(title['romaji']),
            ?_text(title['english']),
            ?_text(title['native']),
            for (final s in entry['synonyms'] is List ? entry['synonyms'] as List : const []) ?_text(s),
          ],
          cover: _text(_map(entry['coverImage'])['large']),
          rating: _int(node['rating']),
        ),
      );
    }
    return out;
  }

  static Map<Object?, Object?> _map(Object? value) => value is Map ? value : const {};
}

/// MangaUpdates' public v1 API.
class MangaUpdatesSuggestionsClient {
  const MangaUpdatesSuggestionsClient(this._http);

  static const base = 'https://api.mangaupdates.com/v1';

  final MediaHttp _http;

  /// The id of the best title match, or null.
  Future<int?> search(String title) async {
    final response = await _http.send(
      MediaHttpMethod.post,
      '$base/series/search',
      headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: Uint8List.fromList(utf8.encode(jsonEncode({'search': title, 'perpage': 5}))),
    );
    return parseSearch(_json(SuggestionProvider.mangaupdates, response), title);
  }

  Future<List<SuggestionRecommendation>> recommendations(int id) async {
    final response = await _http.get('$base/series/$id', headers: const {'Accept': 'application/json'});
    return parseSeries(_json(SuggestionProvider.mangaupdates, response));
  }

  /// The first result whose title matches [title] once normalised, else the first result when it is the only one.
  static int? parseSearch(Object? root, String title) {
    final results = root is Map && root['results'] is List ? root['results'] as List : const [];
    final records = [
      for (final r in results)
        if (r is Map && r['record'] is Map) r['record'] as Map,
    ];
    final wanted = normaliseSuggestionTitle(title);
    for (final record in records) {
      final name = _text(record['title']);
      if (name != null && normaliseSuggestionTitle(name) == wanted) return _int(record['series_id']);
    }
    return records.length == 1 ? _int(records.single['series_id']) : null;
  }

  /// `recommendations`, then `category_recommendations`, once each id.
  static List<SuggestionRecommendation> parseSeries(Object? root) {
    if (root is! Map) return const [];
    final seen = <int>{};
    final out = <SuggestionRecommendation>[];
    for (final key in const ['recommendations', 'category_recommendations']) {
      final list = root[key];
      for (final item in list is List ? list : const []) {
        if (item is! Map) continue;
        final id = _int(item['series_id']);
        final name = _text(item['series_name']);
        if (id == null || name == null || !seen.add(id)) continue;
        out.add(SuggestionRecommendation(id: id, title: name));
      }
    }
    return out;
  }
}

/// Jikan v4, the public MyAnimeList API.
class JikanSuggestionsClient {
  const JikanSuggestionsClient(this._http);

  static const base = 'https://api.jikan.moe/v4';

  final MediaHttp _http;

  Future<List<SuggestionRecommendation>> recommendations(int malId, {required bool anime}) async {
    final response = await _http.get(
      '$base/${anime ? 'anime' : 'manga'}/$malId/recommendations',
      headers: const {'Accept': 'application/json'},
    );
    // Jikan answers 404 for an id it does not know: nothing to recommend, not a failure.
    if (response.status == 404) return const [];
    return parse(_json(SuggestionProvider.myanimelist, response));
  }

  /// Most votes first; the series is its own `mal_id`, the entry's.
  static List<SuggestionRecommendation> parse(Object? root) {
    final data = root is Map && root['data'] is List ? root['data'] as List : const [];
    final rows = [
      for (final (i, item) in data.indexed)
        if (item is Map && item['entry'] is Map) (i, item),
    ]..sort((a, b) {
        final left = _int(a.$2['votes']) ?? 0;
        final right = _int(b.$2['votes']) ?? 0;
        return left == right ? a.$1.compareTo(b.$1) : right.compareTo(left);
      });
    final out = <SuggestionRecommendation>[];
    for (final (_, item) in rows) {
      final entry = item['entry'] as Map;
      final id = _int(entry['mal_id']);
      final title = _text(entry['title']);
      if (id == null || title == null) continue;
      final jpg = entry['images'] is Map ? (entry['images'] as Map)['jpg'] : null;
      out.add(
        SuggestionRecommendation(
          id: id,
          title: title,
          cover: jpg is Map ? _text(jpg['large_image_url']) ?? _text(jpg['image_url']) : null,
          rating: _int(item['votes']),
        ),
      );
    }
    return out;
  }
}

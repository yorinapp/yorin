// The pure rules of the series page's Suggestions section (docs/suggestions.md; rules in
// contracts/fixtures/suggestions/README.md). iOS and Android `Suggestions` and desktop `suggestions.rs` are the same,
// checked against contracts/fixtures/suggestions/cases.json.

/// Keyword searches per series page.
const int suggestionsMaxSearches = 6;

/// Keyword searches in flight at once.
const int suggestionsMaxConcurrent = 3;

/// Cards in either row.
const int suggestionsRowCap = 20;

/// Titles in a full list (the Suggestions and Recommendations pages).
const int suggestionsFullCap = 300;

/// Pages the full From <source> list asks each keyword query for.
const int suggestionsFullPages = 5;

/// The lowest AniList match score that counts.
const double suggestionsAniListThreshold = 0.8;

/// Score added per extra provider recommending the same title.
const int suggestionsAgreeBonus = 10;

/// The weight of a provider's first recommendation; each next one weighs 1 less, never under 1.
const int suggestionsRankWeightTop = 25;

const int suggestionsRecommendedTtl = 604800;
const int suggestionsSourceTtl = 86400;
const int suggestionsEmptyTtl = 86400;

const List<String> suggestionsStopwords = [
  'a',
  'an',
  'and',
  'the',
  'of',
  'to',
  'in',
  'on',
  'at',
  'for',
  'with',
  'by',
  'from',
  'or',
  'is',
  'are',
  'was', //
  'be',
  'as',
  'it',
  'its',
  'my',
  'your',
  'his',
  'her',
  'our',
  'their',
  'this',
  'that',
  'no',
  'wa',
  'ga',
  'wo', //
  'ni', 'de', 'mo', 'na', 'ka', 'ya',
];
final Set<String> _stopwords = suggestionsStopwords.toSet();

final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{Nd}]', unicode: true);
final RegExp _digits = RegExp(r'^\p{Nd}+$', unicode: true);

/// Lowercase, apostrophes dropped, everything but letters and digits as spaces, spaces collapsed.
String normaliseSuggestionTitle(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    if (rune == 0x27 || rune == 0x2019) continue;
    final char = String.fromCharCode(rune);
    out.write(_letterOrDigit.hasMatch(char) ? char : ' ');
  }
  return out.toString().split(' ').where((w) => w.isNotEmpty).join(' ');
}

/// The search queries for the From <source> row, at most [suggestionsMaxSearches].
List<String> suggestionKeywords(String title, List<String> altTitles) {
  final out = <String>[];
  final seen = <String>{};
  bool add(String query) {
    final q = query.trim();
    final key = normaliseSuggestionTitle(q);
    if (key.isEmpty ||
        seen.contains(key) ||
        out.length >= suggestionsMaxSearches) {
      return false;
    }
    seen.add(key);
    out.add(q);
    return true;
  }

  add(title);
  for (final alt in altTitles) {
    if (add(alt)) break;
  }
  final words = <String>[];
  for (final word in normaliseSuggestionTitle(title).split(' ')) {
    if (_stopwords.contains(word) ||
        _digits.hasMatch(word) ||
        word.runes.length < 2 ||
        words.contains(word)) {
      continue;
    }
    words.add(word);
  }
  final ordered = [for (var i = 0; i < words.length; i++) (i, words[i])]
    ..sort((a, b) {
      final byLength = b.$2.runes.length.compareTo(a.$2.runes.length);
      return byLength != 0 ? byLength : a.$1.compareTo(b.$1);
    });
  for (final (_, word) in ordered) {
    add(word);
  }
  return out;
}

class SuggestionSourceEntry {
  const SuggestionSourceEntry({required this.url, required this.title});

  final String url;
  final String title;
}

class SourceSuggestion {
  const SourceSuggestion({
    required this.url,
    required this.title,
    required this.hits,
    required this.inLibrary,
  });

  final String url;
  final String title;

  /// How many searches found it.
  final int hits;
  final bool inLibrary;
}

class _SourceGroup {
  _SourceGroup(this.entry, this.order);

  final SuggestionSourceEntry entry;
  final int order;
  final Set<int> hits = {};
}

/// One row from the related list (if any, first) and the keyword searches: the series dropped, deduped by URL and
/// title, ranked by hits then source order, at most [cap] ([suggestionsFullCap] for the full list).
List<SourceSuggestion> mergeSourceResults(
  SuggestionSourceEntry series,
  List<List<SuggestionSourceEntry>> searches,
  Set<String> library, {
  int cap = suggestionsRowCap,
}) {
  final selfKey = normaliseSuggestionTitle(series.title);
  final groups = <_SourceGroup>[];
  final byUrl = <String, _SourceGroup>{};
  final byTitle = <String, _SourceGroup>{};
  for (var index = 0; index < searches.length; index++) {
    for (final entry in searches[index]) {
      if (entry.url.trim().isEmpty) continue;
      final key = normaliseSuggestionTitle(entry.title);
      if (entry.url == series.url || (key.isNotEmpty && key == selfKey)) {
        continue;
      }
      var group = byUrl[entry.url] ?? (key.isNotEmpty ? byTitle[key] : null);
      if (group == null) {
        group = _SourceGroup(entry, groups.length);
        groups.add(group);
      }
      final found = group;
      found.hits.add(index);
      byUrl.putIfAbsent(entry.url, () => found);
      if (key.isNotEmpty) byTitle.putIfAbsent(key, () => found);
    }
  }
  groups.sort((a, b) {
    final byHits = b.hits.length.compareTo(a.hits.length);
    return byHits != 0 ? byHits : a.order.compareTo(b.order);
  });
  return [
    for (final g in groups.take(cap))
      SourceSuggestion(
        url: g.entry.url,
        title: g.entry.title,
        hits: g.hits.length,
        inLibrary: library.contains(g.entry.url),
      ),
  ];
}

class AniListCandidate {
  const AniListCandidate({
    required this.id,
    this.idMal,
    this.romaji,
    this.english,
    this.native,
    this.synonyms = const [],
  });

  final int id;
  final int? idMal;
  final String? romaji;
  final String? english;
  final String? native;
  final List<String> synonyms;
}

class AniListMatch {
  const AniListMatch({
    required this.id,
    required this.idMal,
    required this.score,
  });

  final int id;
  final int? idMal;
  final double score;
}

/// Sørensen–Dice over character bigrams of two normalised titles, spaces removed; equal is 1.
double suggestionSimilarity(String a, String b) {
  final left = a.replaceAll(' ', '').runes.toList();
  final right = b.replaceAll(' ', '').runes.toList();
  if (left.length == right.length && _sameRunes(left, right)) {
    return left.isEmpty ? 0 : 1;
  }
  if (left.length < 2 || right.length < 2) return 0;
  final rest = <(int, int), int>{};
  for (var i = 0; i < right.length - 1; i++) {
    final pair = (right[i], right[i + 1]);
    rest[pair] = (rest[pair] ?? 0) + 1;
  }
  var shared = 0;
  for (var i = 0; i < left.length - 1; i++) {
    final pair = (left[i], left[i + 1]);
    final count = rest[pair] ?? 0;
    if (count > 0) {
      rest[pair] = count - 1;
      shared++;
    }
  }
  return (2 * shared) / (left.length - 1 + right.length - 1);
}

bool _sameRunes(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The AniList search result for this series, or null when none reaches [suggestionsAniListThreshold].
AniListMatch? matchAniList(
  List<AniListCandidate> candidates,
  String title,
  List<String> synonyms,
) {
  final names = [
    title,
    ...synonyms,
  ].map(normaliseSuggestionTitle).where((n) => n.isNotEmpty).toList();
  AniListCandidate? best;
  var bestScore = -1.0;
  for (final candidate in candidates) {
    final theirs = [
      ?candidate.romaji,
      ?candidate.english,
      ?candidate.native,
      ...candidate.synonyms,
    ].map(normaliseSuggestionTitle).where((n) => n.isNotEmpty).toList();
    var score = 0.0;
    for (final name in names) {
      for (final other in theirs) {
        final s = suggestionSimilarity(name, other);
        if (s > score) score = s;
      }
    }
    if (score > bestScore) {
      best = candidate;
      bestScore = score;
    }
  }
  if (best == null || bestScore < suggestionsAniListThreshold) return null;
  return AniListMatch(id: best.id, idMal: best.idMal, score: bestScore);
}

/// The recommendation providers in the fixed order rows are merged and marks are shown in.
enum SuggestionProvider { anilist, mangaupdates, myanimelist }

/// One provider's recommendation; [malId] is AniList's `idMal`, [rating] its net votes (below 0 is dropped).
class SuggestionRecommendation {
  const SuggestionRecommendation({
    required this.id,
    this.malId,
    required this.title,
    this.altTitles = const [],
    this.cover,
    this.rating,
  });

  final int id;
  final int? malId;
  final String title;
  final List<String> altTitles;
  final String? cover;
  final int? rating;
}

class MergedRecommendation {
  const MergedRecommendation({
    required this.title,
    required this.cover,
    required this.ids,
    required this.malId,
    required this.providers,
    required this.score,
  });

  final String title;
  final String? cover;
  final Map<SuggestionProvider, int> ids;
  final int? malId;

  /// The providers that recommend it, in the fixed order.
  final List<SuggestionProvider> providers;
  final int score;
}

class _RecGroup {
  _RecGroup(this.title, this.order);

  final String title;
  final int order;
  String? cover;
  final Map<SuggestionProvider, int> ids = {};
  int? malId;
  final Set<String> titles = {};
  int weight = 0;
}

/// The Recommended list from the providers' lists, at most [cap] (the row, or [suggestionsFullCap]).
List<MergedRecommendation> mergeRecommendations(
  Map<SuggestionProvider, List<SuggestionRecommendation>> providers, {
  int cap = suggestionsRowCap,
}) {
  final groups = <_RecGroup>[];
  for (final provider in SuggestionProvider.values) {
    var position = 0;
    for (final item
        in providers[provider] ?? const <SuggestionRecommendation>[]) {
      final rating = item.rating;
      if (rating != null && rating < 0) continue;
      if (groups.any((g) => g.ids[provider] == item.id)) continue;
      final mal = switch (provider) {
        SuggestionProvider.anilist => item.malId,
        SuggestionProvider.myanimelist => item.id,
        SuggestionProvider.mangaupdates => null,
      };
      final titles = [
        item.title,
        ...item.altTitles,
      ].map(normaliseSuggestionTitle).where((n) => n.isNotEmpty).toSet();
      _RecGroup? group;
      if (mal != null) {
        group = groups
            .where((g) => !g.ids.containsKey(provider) && g.malId == mal)
            .firstOrNull;
      }
      group ??= groups
          .where(
            (g) =>
                !g.ids.containsKey(provider) &&
                g.titles.any(titles.contains) &&
                !(mal != null && g.malId != null && g.malId != mal),
          )
          .firstOrNull;
      if (group == null) {
        group = _RecGroup(item.title, groups.length);
        groups.add(group);
      }
      group.ids[provider] = item.id;
      final weight = suggestionsRankWeightTop - position;
      group.weight += weight < 1 ? 1 : weight;
      position++;
      group.titles.addAll(titles);
      group.malId ??= mal;
      group.cover ??= item.cover;
    }
  }
  final merged =
      [
        for (final g in groups)
          (
            g.order,
            MergedRecommendation(
              title: g.title,
              cover: g.cover,
              ids: Map.unmodifiable(g.ids),
              malId: g.malId,
              providers: [
                for (final p in SuggestionProvider.values)
                  if (g.ids.containsKey(p)) p,
              ],
              score: g.weight + suggestionsAgreeBonus * (g.ids.length - 1),
            ),
          ),
      ]..sort((a, b) {
        final byScore = b.$2.score.compareTo(a.$2.score);
        return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
      });
  return [for (final (_, m) in merged.take(cap)) m];
}

enum SuggestionRow { recommended, source }

/// The Recommended cache key, or null when no id is resolved. [kind] is `manga` or `anime`.
String? recommendedCacheKey(
  String kind, {
  int? anilistId,
  int? malId,
  int? mangaupdatesId,
}) {
  if (anilistId == null && malId == null && mangaupdatesId == null) return null;
  String part(int? v) => v?.toString() ?? '-';
  return 'suggestions:rec:$kind:al${part(anilistId)}:mal${part(malId)}:mu${part(mangaupdatesId)}';
}

String sourceCacheKey(String sourceId, String url) =>
    'suggestions:src:$sourceId:$url';

/// Seconds a cached row lives.
int suggestionsTtl(SuggestionRow row, {required bool empty}) {
  if (empty) return suggestionsEmptyTtl;
  return row == SuggestionRow.recommended
      ? suggestionsRecommendedTtl
      : suggestionsSourceTtl;
}

bool suggestionsCacheFresh(int storedAt, int now, int ttl) {
  final age = now - storedAt;
  return age >= 0 && age < ttl;
}

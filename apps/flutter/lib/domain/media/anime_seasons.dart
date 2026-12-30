/// The anime season row from the AniList franchise graph (`docs/anime-seasons.md`, port of
/// `MediaCore/AnimeSeasons.swift`, checked against `contracts/fixtures/anilist-seasons`).
library;

import 'dart:convert';

import 'package:collection/collection.dart';

import 'media_text.dart';
import '../../l10n/l10n.dart';

class FranchiseEdge {
  const FranchiseEdge({required this.relation, required this.target});

  final String relation;
  final int target;

  Map<String, Object?> toJson() => {'relation': relation, 'target': target};

  @override
  bool operator ==(Object other) => other is FranchiseEdge && other.relation == relation && other.target == target;

  @override
  int get hashCode => Object.hash(relation, target);
}

/// One AniList entry as the season walk sees it. `edges` is null while the entry's relations are unknown (a leaf
/// of a nested response), empty when AniList says it has none.
class AnimeFranchiseNode {
  const AnimeFranchiseNode({
    required this.id,
    this.malId,
    this.type,
    this.format,
    this.status,
    this.episodes,
    this.year,
    this.startYear,
    this.startMonth,
    this.startDay,
    this.romaji,
    this.english,
    this.synonyms = const [],
    this.cover,
    this.edges,
  });

  final int id;
  final int? malId;
  final String? type;
  final String? format;
  final String? status;
  final int? episodes;
  final int? year;
  final int? startYear;
  final int? startMonth;
  final int? startDay;
  final String? romaji;
  final String? english;
  final List<String> synonyms;
  final String? cover;
  final List<FranchiseEdge>? edges;

  String get title => romaji ?? english ?? '#$id';

  AnimeFranchiseNode withEdges(List<FranchiseEdge> edges) => AnimeFranchiseNode(
    id: id,
    malId: malId,
    type: type,
    format: format,
    status: status,
    episodes: episodes,
    year: year,
    startYear: startYear,
    startMonth: startMonth,
    startDay: startDay,
    romaji: romaji,
    english: english,
    synonyms: synonyms,
    cover: cover,
    edges: edges,
  );
}

/// The franchise graph built up over the walk's rounds (docs/anime-seasons.md, section 1).
class AnimeFranchiseGraph {
  static const maxHops = 12;
  static const maxRounds = 6;

  final Map<int, AnimeFranchiseNode> _nodes = {};

  Map<int, AnimeFranchiseNode> get nodes => Map.unmodifiable(_nodes);

  /// The GraphQL query: the asked entries with their relations two levels deep.
  static const query = '''
query (\$ids: [Int]) {
  Page(perPage: 50) {
    media(id_in: \$ids, type: ANIME) {
      ...F
      relations { edges { relationType(version: 2) node { ...F
        relations { edges { relationType(version: 2) node { ...F } } }
      } } }
    }
  }
}
fragment F on Media { id idMal type format status episodes seasonYear startDate { year month day } title { romaji english } synonyms coverImage { large } }''';

  /// The request body for one round.
  static String body(List<int> ids) => jsonEncode({
    'query': query,
    'variables': {'ids': ids},
  });

  /// Adds one round's response body. False when it isn't a usable answer (GraphQL errors, no `Page`).
  bool merge(String response) {
    Object? root;
    try {
      root = jsonDecode(response);
    } on FormatException {
      return false;
    }
    return mergeJson(root);
  }

  /// Adds one round's already decoded response.
  bool mergeJson(Object? root) {
    if (root is! Map) return false;
    final data = root['data'];
    if (data is! Map) return false;
    final page = data['Page'];
    if (page is! Map) return false;
    final media = page['media'];
    if (media is! List) return false;
    for (final item in media) {
      if (item is Map) _visit(item);
    }
    return true;
  }

  void _visit(Map item) {
    final id = jsonInt(item['id']);
    if (id == null) return;
    final relations = item['relations'];
    final edgeItems = relations is Map && relations['edges'] is List
        ? (relations['edges'] as List).whereType<Map>().toList()
        : const <Map>[];
    if (relations is Map) {
      if (_nodes[id]?.edges == null) {
        final edges = <FranchiseEdge>[];
        for (final edge in edgeItems) {
          final node = edge['node'];
          final target = node is Map ? jsonInt(node['id']) : null;
          if (target == null) continue;
          final relation = edge['relationType'];
          edges.add(FranchiseEdge(relation: relation is String ? relation : 'OTHER', target: target));
        }
        _nodes[id] = _node(item, id).withEdges(edges);
      }
      for (final edge in edgeItems) {
        final child = edge['node'];
        if (child is Map) _visit(child);
      }
    } else if (!_nodes.containsKey(id)) {
      _nodes[id] = _node(item, id);
    }
  }

  static AnimeFranchiseNode _node(Map item, int id) {
    final title = item['title'] is Map ? item['title'] as Map : const {};
    final start = item['startDate'] is Map ? item['startDate'] as Map : const {};
    final cover = item['coverImage'] is Map ? item['coverImage'] as Map : const {};
    final synonyms = item['synonyms'] is List ? item['synonyms'] as List : const [];
    return AnimeFranchiseNode(
      id: id,
      malId: jsonInt(item['idMal']),
      type: jsonText(item['type']),
      format: jsonText(item['format']),
      status: jsonText(item['status']),
      episodes: jsonInt(item['episodes']),
      year: jsonInt(item['seasonYear']),
      startYear: jsonInt(start['year']),
      startMonth: jsonInt(start['month']),
      startDay: jsonInt(start['day']),
      romaji: jsonText(title['romaji']),
      english: jsonText(title['english']),
      synonyms: synonyms.map(jsonText).whereType<String>().toList(),
      cover: jsonText(cover['large']),
    );
  }

  /// Every entry reachable from `current` over PREQUEL/SEQUEL edges (both ways, anime only, `maxHops` at most),
  /// with its signed position (+1 per sequel step, −1 per prequel step).
  Map<int, int> walk(int current, {int maxHops = AnimeFranchiseGraph.maxHops}) {
    if (!_nodes.containsKey(current)) return const {};
    final position = <int, int>{current: 0};
    final hops = <int, int>{current: 0};
    final queue = <int>[current];
    var index = 0;
    while (index < queue.length) {
      final id = queue[index++];
      final edges = _nodes[id]?.edges;
      final hop = hops[id];
      if (edges == null || hop == null || hop >= maxHops) continue;
      for (final edge in edges) {
        final int step;
        switch (edge.relation) {
          case 'SEQUEL':
            step = 1;
          case 'PREQUEL':
            step = -1;
          default:
            continue;
        }
        final target = _nodes[edge.target];
        if (hops.containsKey(edge.target) || target == null) continue;
        if (target.type != null && target.type != 'ANIME') continue;
        hops[edge.target] = hop + 1;
        position[edge.target] = (position[id] ?? 0) + step;
        queue.add(edge.target);
      }
    }
    return position;
  }

  /// The ids the next round asks for: reached entries whose relations are still unknown.
  List<int> frontier(int current) {
    final node = _nodes[current];
    if (node == null || node.edges == null) return [current];
    return walk(current).keys.where((id) => _nodes[id]?.edges == null).toList()..sort();
  }
}

enum AnimeSeasonKind { main, movie, special, ova, ona }

/// One chip of the season row.
class AnimeSeason {
  const AnimeSeason({
    required this.id,
    this.malId,
    required this.kind,
    required this.label,
    this.number,
    this.part,
    this.format,
    required this.title,
    this.englishTitle,
    this.synonyms = const [],
    this.episodes,
    this.year,
    this.cover,
  });

  final int id;
  final int? malId;
  final AnimeSeasonKind kind;

  /// "S1", "S3 P2", "Movie 2".
  final String label;

  /// The season number (main seasons only).
  final int? number;

  /// The part, 2 or more, when this continues the previous main season.
  final int? part;
  final String? format;
  final String title;
  final String? englishTitle;
  final List<String> synonyms;
  final int? episodes;
  final int? year;
  final String? cover;

  bool get isMain => kind == AnimeSeasonKind.main;

  /// Every title to search a source with, romaji first.
  List<String> get searchTitles {
    final seen = <String>{};
    return [title, ?englishTitle, ...synonyms].where((t) => seen.add(t.toLowerCase())).toList();
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'malID': malId,
    'kind': kind.name,
    'label': label,
    'number': number,
    'part': part,
    'format': format,
    'title': title,
    'englishTitle': englishTitle,
    'synonyms': synonyms,
    'episodes': episodes,
    'year': year,
    'cover': cover,
  };

  static AnimeSeason fromJson(Map<String, Object?> json) => AnimeSeason(
    id: jsonInt(json['id']) ?? 0,
    malId: jsonInt(json['malID']),
    kind: AnimeSeasonKind.values.firstWhereOrNull((k) => k.name == json['kind']) ?? AnimeSeasonKind.main,
    label: json['label'] as String? ?? '',
    number: jsonInt(json['number']),
    part: jsonInt(json['part']),
    format: json['format'] as String?,
    title: json['title'] as String? ?? '',
    englishTitle: json['englishTitle'] as String?,
    synonyms: (json['synonyms'] as List? ?? const []).whereType<String>().toList(),
    episodes: jsonInt(json['episodes']),
    year: jsonInt(json['year']),
    cover: json['cover'] as String?,
  );

  @override
  bool operator ==(Object other) =>
      other is AnimeSeason &&
      other.id == id &&
      other.malId == malId &&
      other.kind == kind &&
      other.label == label &&
      other.number == number &&
      other.part == part &&
      other.format == format &&
      other.title == title &&
      other.englishTitle == englishTitle &&
      const ListEquality<String>().equals(other.synonyms, synonyms) &&
      other.episodes == episodes &&
      other.year == year &&
      other.cover == cover;

  @override
  int get hashCode => Object.hash(id, malId, kind, label, number, part, format, title, englishTitle,
      Object.hashAll(synonyms), episodes, year, cover);
}

/// A franchise's season row: main seasons in order, then the extras.
class AnimeSeasonList {
  const AnimeSeasonList({required this.seasons, required this.extras});

  final List<AnimeSeason> seasons;
  final List<AnimeSeason> extras;

  List<AnimeSeason> get all => [...seasons, ...extras];

  List<int> get memberIds => [for (final s in all) s.id];

  /// The smallest AniList id among the main seasons: the franchise's key in the library.
  int? get key => (seasons.isEmpty ? extras : seasons).map((s) => s.id).minOrNull;

  AnimeSeason? season(int id) => all.firstWhereOrNull((s) => s.id == id);

  /// Whether the page shows the row for `current`: two main seasons, or one plus extras when an extra is open.
  bool isShown(int current) {
    if (season(current) == null) return false;
    if (seasons.length >= 2) return true;
    return seasons.isNotEmpty && extras.any((s) => s.id == current);
  }

  /// "Season 2 of 3", "Season 3 of 4 · Part 2"; null for extras.
  String? headerText(int id) {
    final season = seasons.firstWhereOrNull((s) => s.id == id);
    final number = season?.number;
    if (season == null || number == null) return null;
    final total = seasons.map((s) => s.number).whereType<int>().maxOrNull ?? number;
    final text = currentL10n().coreSeasonOf(number, total);
    return season.part == null ? text : '$text · ${currentL10n().corePart('${season.part}')}';
  }

  /// The summed AniList episode counts of the main seasons before `id`; null when one is unknown or `id` isn't a
  /// main season.
  int? priorEpisodes(int id) {
    final index = seasons.indexWhere((s) => s.id == id);
    if (index < 0) return null;
    var total = 0;
    for (final season in seasons.take(index)) {
      final count = season.episodes;
      if (count == null) return null;
      total += count;
    }
    return total;
  }

  Map<String, Object?> toJson() => {
    'seasons': [for (final s in seasons) s.toJson()],
    'extras': [for (final s in extras) s.toJson()],
  };

  static AnimeSeasonList fromJson(Map<String, Object?> json) => AnimeSeasonList(
    seasons: [
      for (final s in (json['seasons'] as List? ?? const []).whereType<Map>())
        AnimeSeason.fromJson(s.cast<String, Object?>()),
    ],
    extras: [
      for (final s in (json['extras'] as List? ?? const []).whereType<Map>())
        AnimeSeason.fromJson(s.cast<String, Object?>()),
    ],
  );

  @override
  bool operator ==(Object other) =>
      other is AnimeSeasonList &&
      const ListEquality<AnimeSeason>().equals(other.seasons, seasons) &&
      const ListEquality<AnimeSeason>().equals(other.extras, extras);

  @override
  int get hashCode => Object.hash(Object.hashAll(seasons), Object.hashAll(extras));
}

class TitleNumbers {
  const TitleNumbers({this.season, this.part});

  final int? season;
  final int? part;

  TitleNumbers merged(TitleNumbers other) => TitleNumbers(season: season ?? other.season, part: part ?? other.part);

  @override
  bool operator ==(Object other) => other is TitleNumbers && other.season == season && other.part == part;

  @override
  int get hashCode => Object.hash(season, part);
}

/// Builds the season row from the walk (docs/anime-seasons.md, section 2).
abstract final class AnimeSeasons {
  static const _mainFormats = {'TV', 'TV_SHORT', 'ONA'};
  static const _extraFormats = {
    'MOVIE': AnimeSeasonKind.movie,
    'SPECIAL': AnimeSeasonKind.special,
    'OVA': AnimeSeasonKind.ova,
    'ONA': AnimeSeasonKind.ona,
  };

  static AnimeSeasonList build(AnimeFranchiseGraph graph, int current) {
    final seasons = <AnimeSeason>[];
    final extras = <(AnimeFranchiseNode, AnimeSeasonKind)>[];
    var last = 0;
    for (final node in _ordered(graph, current)) {
      final format = node.format ?? 'TV';
      final episodes = node.episodes;
      final shortOna = format == 'ONA' && episodes != null && episodes >= 1 && episodes <= 3;
      if (_mainFormats.contains(format) && !shortOna) {
        final parsed = parse(node.english).merged(parse(node.romaji));
        var number = last + 1;
        int? part;
        final explicit = parsed.season;
        if (explicit != null && explicit > last) number = explicit;
        final piece = parsed.part;
        if (piece != null && piece >= 2 && last > 0 && (parsed.season == null || parsed.season == last)) {
          number = last;
          part = piece;
        }
        last = number;
        final label = part == null ? 'S$number' : 'S$number P$part';
        seasons.add(_season(node, AnimeSeasonKind.main, label, number, part));
      } else {
        final kind = _extraFormats[format];
        if (kind != null) extras.add((node, kind));
      }
    }
    return AnimeSeasonList(seasons: seasons, extras: _labelled(extras));
  }

  /// The walk's released entries by start date, then position in the chain, then id.
  static List<AnimeFranchiseNode> _ordered(AnimeFranchiseGraph graph, int current) {
    final positions = graph.walk(current);
    final nodes = graph.nodes;
    final list = positions.keys
        .map((id) => nodes[id])
        .whereType<AnimeFranchiseNode>()
        .where((n) => n.status != 'NOT_YET_RELEASED' && n.format != 'MUSIC')
        .toList();
    list.sort((a, b) {
      final d = compareIntLists(_dateKey(a), _dateKey(b));
      if (d != 0) return d;
      final p = (positions[a.id] ?? 0).compareTo(positions[b.id] ?? 0);
      if (p != 0) return p;
      return a.id.compareTo(b.id);
    });
    return list;
  }

  /// "Movie", or "Movie 1", "Movie 2" when the kind has more than one.
  static List<AnimeSeason> _labelled(List<(AnimeFranchiseNode, AnimeSeasonKind)> extras) {
    final counts = <AnimeSeasonKind, int>{};
    for (final (_, kind) in extras) {
      counts[kind] = (counts[kind] ?? 0) + 1;
    }
    final seen = <AnimeSeasonKind, int>{};
    return [
      for (final (node, kind) in extras)
        () {
          seen[kind] = (seen[kind] ?? 0) + 1;
          final name = switch (kind) {
            AnimeSeasonKind.movie => 'Movie',
            AnimeSeasonKind.special => 'Special',
            AnimeSeasonKind.ova => 'OVA',
            AnimeSeasonKind.ona => 'ONA',
            AnimeSeasonKind.main => 'Season',
          };
          final label = (counts[kind] ?? 0) > 1 ? '$name ${seen[kind]}' : name;
          return _season(node, kind, label, null, null);
        }(),
    ];
  }

  static AnimeSeason _season(AnimeFranchiseNode node, AnimeSeasonKind kind, String label, int? number, int? part) =>
      AnimeSeason(
        id: node.id,
        malId: node.malId,
        kind: kind,
        label: label,
        number: number,
        part: part,
        format: node.format,
        title: node.title,
        englishTitle: node.english == node.romaji ? null : node.english,
        synonyms: node.synonyms,
        episodes: node.episodes,
        year: node.year ?? node.startYear,
        cover: node.cover,
      );

  /// Missing parts sort after known ones.
  static List<int> _dateKey(AnimeFranchiseNode node) =>
      [node.startYear ?? 99999, node.startMonth ?? 99, node.startDay ?? 99];

  // MARK: Titles

  static const _ordinals = {
    'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6, 'seventh': 7, 'eighth': 8,
    'ninth': 9, 'tenth': 10,
  };

  static const _romans = {'i': 1, 'ii': 2, 'iii': 3, 'iv': 4};

  /// The season and part a title states: "Season 3", "2nd Season", "Third Season"; "Part 2", "2nd Cour",
  /// "Cour 2", romaji "Kouhen"/"Chuuhen" (part 2).
  static TitleNumbers parse(String? title) {
    if (title == null) return const TitleNumbers();
    final text = title.toLowerCase();
    int? season;
    int? part;
    final seasonDigits = _capture(text, r'\bseason\s*(\d+)\b') ?? _capture(text, r'\b(\d+)(?:st|nd|rd|th)\s+season\b');
    if (seasonDigits != null) {
      season = int.tryParse(seasonDigits);
    } else {
      final word = _capture(text, r'\b([a-z]+)\s+season\b');
      if (word != null) season = _ordinals[word];
    }
    final partValue = _capture(text, r'\bpart\s*(\d+|iv|i{1,3})\b');
    if (partValue != null) {
      part = int.tryParse(partValue) ?? _romans[partValue];
    } else {
      final cour = _capture(text, r'\b(\d+)(?:st|nd|rd|th)\s+(?:cour|part)\b') ?? _capture(text, r'\bcour\s*(\d+)\b');
      if (cour != null) {
        part = int.tryParse(cour);
      } else if (_capture(text, r'\b(kouhen|chuuhen)\b') != null) {
        part = 2;
      }
    }
    return TitleNumbers(season: season, part: part);
  }

  static String? _capture(String text, String pattern) => RegExp(pattern).firstMatch(text)?.group(1);

  // MARK: Episode numbers

  /// What to subtract from a source's episode numbers so a continuously numbered season starts at 1
  /// (docs/anime-seasons.md, "Episode numbers").
  static int episodeOffset({required List<double> numbers, int? count, int? prior}) {
    final whole = numbers.where((n) => n >= 1 && n.roundToDouble() == n).map((n) => n.toInt()).toList();
    if (whole.isEmpty) return 0;
    final low = whole.min;
    final high = whole.max;
    if (low <= 1) return 0;
    if (prior != null && prior > 0 && low == prior + 1) return prior;
    if (count != null && count > 0 && high > count && high - low < count) return low - 1;
    return 0;
  }
}

/// The AniList page data of an anime: cast, relations, tags, links (port of `AniListShow.swift`).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/media/media_http.dart';

class ShowPerson {
  const ShowPerson({required this.id, required this.name, this.image});
  final int id;
  final String name;
  final String? image;
}

class ShowCharacter {
  const ShowCharacter({required this.person, this.role, this.voiceActor});
  final ShowPerson person;
  final String? role;
  final ShowPerson? voiceActor;
}

class ShowRelation {
  const ShowRelation({
    required this.anilistId,
    this.malId,
    required this.relation,
    this.type,
    required this.title,
    this.altTitle,
    this.cover,
    this.format,
    this.status,
    this.year,
    this.episodes,
  });

  final int anilistId;
  final int? malId;
  final String relation;
  final String? type;
  final String title;
  final String? altTitle;
  final String? cover;
  final String? format;
  final String? status;
  final int? year;
  final int? episodes;
}

class ShowTag {
  const ShowTag({required this.name, required this.rank, required this.spoiler});
  final String name;
  final int rank;
  final bool spoiler;
}

class ShowLink {
  const ShowLink({required this.site, required this.url});
  final String site;
  final String url;

  @override
  bool operator ==(Object other) => other is ShowLink && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

class ShowDate {
  const ShowDate({required this.year, this.month, this.day});
  final int year;
  final int? month;
  final int? day;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  String get text {
    final m = month;
    if (m == null || m < 1 || m > 12) return '$year';
    final name = _months[m - 1];
    return day == null ? '$name $year' : '$name $day, $year';
  }

  @override
  bool operator ==(Object other) => other is ShowDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

class AniListShow {
  const AniListShow({
    required this.id,
    this.malId,
    this.siteUrl,
    required this.title,
    this.englishTitle,
    this.nativeTitle,
    this.synonyms = const [],
    this.cover,
    this.color,
    this.banner,
    this.description,
    this.format,
    this.status,
    this.season,
    this.seasonYear,
    this.episodes,
    this.durationMinutes,
    this.source,
    this.averageScore,
    this.meanScore,
    this.genres = const [],
    this.tags = const [],
    this.startDate,
    this.endDate,
    this.studios = const [],
    this.links = const [],
    this.characters = const [],
    this.relations = const [],
  });

  final int id;
  final int? malId;
  final String? siteUrl;
  final String title;
  final String? englishTitle;
  final String? nativeTitle;
  final List<String> synonyms;
  final String? cover;
  final String? color;
  final String? banner;
  final String? description;
  final String? format;
  final String? status;
  final String? season;
  final int? seasonYear;
  final int? episodes;
  final int? durationMinutes;
  final String? source;
  final int? averageScore;
  final int? meanScore;
  final List<String> genres;
  final List<ShowTag> tags;
  final ShowDate? startDate;
  final ShowDate? endDate;
  final List<String> studios;
  final List<ShowLink> links;
  final List<ShowCharacter> characters;
  final List<ShowRelation> relations;

  /// Out of 10.
  double? get rating {
    final score = averageScore ?? meanScore;
    return score == null || score <= 0 ? null : score / 10;
  }

  String get webUrl => siteUrl ?? 'https://anilist.co/anime/$id';
}

abstract final class AniListShowClient {
  static const endpoint = 'https://graphql.anilist.co';

  static const query = r'''
query ($id: Int, $idMal: Int, $search: String) {
  Media(id: $id, idMal: $idMal, search: $search, type: ANIME) {
    id idMal siteUrl
    title { romaji english native }
    synonyms
    coverImage { large color }
    bannerImage
    description(asHtml: false)
    format status season seasonYear episodes duration source
    averageScore meanScore
    genres
    tags { name rank isMediaSpoiler isGeneralSpoiler }
    startDate { year month day }
    endDate { year month day }
    studios(isMain: true) { nodes { name } }
    externalLinks { site url }
    characters(sort: [ROLE, RELEVANCE, ID], perPage: 25) {
      edges {
        role
        node { id name { full } image { medium } }
        voiceActors(language: JAPANESE, sort: [RELEVANCE, ID]) { id name { full } image { medium } }
      }
    }
    relations {
      edges {
        relationType(version: 2)
        node { id idMal type format status seasonYear episodes title { romaji english } coverImage { medium } }
      }
    }
  }
}''';

  static const relationOrder = [
    'PREQUEL', 'SEQUEL', 'PARENT', 'SIDE_STORY', 'SPIN_OFF', 'ALTERNATIVE', 'SUMMARY', 'COMPILATION', //
    'CONTAINS', 'CHARACTER', 'OTHER',
  ];

  /// By AniList id, MAL id or title; null when nothing answers.
  static Future<AniListShow?> fetch(MediaHttp http, {int? anilistId, int? malId, String? title}) async {
    final Map<String, Object?> variables;
    if (anilistId != null) {
      variables = {'id': anilistId};
    } else if (malId != null) {
      variables = {'idMal': malId};
    } else if (title != null && title.trim().isNotEmpty) {
      variables = {'search': title};
    } else {
      return null;
    }
    try {
      final response = await http.send(
        MediaHttpMethod.post,
        endpoint,
        headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: Uint8List.fromList(utf8.encode(jsonEncode({'query': query, 'variables': variables}))),
      );
      if (response.status != 200) return null;
      return parse(response.text);
    } on Object {
      return null;
    }
  }

  static AniListShow? parse(String body) {
    final Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return null;
    }
    final data = root is Map ? root['data'] : null;
    final media = data is Map ? data['Media'] : null;
    if (media is! Map) return null;
    final id = _int(media['id']);
    if (id == null) return null;
    final title = media['title'] is Map ? media['title'] as Map : const {};
    final romaji = _text(title['romaji']);
    final english = _text(title['english']);
    final cover = media['coverImage'] is Map ? media['coverImage'] as Map : const {};
    final description = _text(media['description']);
    return AniListShow(
      id: id,
      malId: _int(media['idMal']),
      siteUrl: _text(media['siteUrl']),
      title: romaji ?? english ?? _text(title['native']) ?? '',
      englishTitle: english == romaji ? null : english,
      nativeTitle: _text(title['native']),
      synonyms: _strings(media['synonyms']),
      cover: _text(cover['large']),
      color: _text(cover['color']),
      banner: _text(media['bannerImage']),
      description: description == null ? null : stripHtml(description),
      format: _text(media['format']),
      status: _text(media['status']),
      season: _text(media['season']),
      seasonYear: _int(media['seasonYear']),
      episodes: _int(media['episodes']),
      durationMinutes: _int(media['duration']),
      source: _text(media['source']),
      averageScore: _int(media['averageScore']),
      meanScore: _int(media['meanScore']),
      genres: _strings(media['genres']),
      tags: [
        for (final t in _objects(media['tags']))
          if (_text(t['name']) != null)
            ShowTag(
              name: _text(t['name'])!,
              rank: _int(t['rank']) ?? 0,
              spoiler: t['isMediaSpoiler'] == true || t['isGeneralSpoiler'] == true,
            ),
      ],
      startDate: _date(media['startDate']),
      endDate: _date(media['endDate']),
      studios: [
        if (media['studios'] is Map)
          for (final n in _objects((media['studios'] as Map)['nodes'])) ?_text(n['name']),
      ],
      links: [
        for (final l in _objects(media['externalLinks']))
          if (_text(l['url']) != null) ShowLink(site: _text(l['site']) ?? _text(l['url'])!, url: _text(l['url'])!),
      ],
      characters: [
        if (media['characters'] is Map)
          for (final e in _objects((media['characters'] as Map)['edges'])) ?_character(e),
      ],
      relations: [
        if (media['relations'] is Map)
          for (final e in _objects((media['relations'] as Map)['edges'])) ?_relation(e),
      ],
    );
  }

  static ShowCharacter? _character(Map edge) {
    final person = _person(edge['node']);
    if (person == null) return null;
    ShowPerson? voice;
    for (final v in _objects(edge['voiceActors'])) {
      voice = _person(v);
      if (voice != null) break;
    }
    return ShowCharacter(person: person, role: _text(edge['role']), voiceActor: voice);
  }

  static ShowPerson? _person(Object? value) {
    if (value is! Map) return null;
    final id = _int(value['id']);
    final name = value['name'] is Map ? _text((value['name'] as Map)['full']) : null;
    if (id == null || name == null) return null;
    return ShowPerson(
      id: id,
      name: name,
      image: value['image'] is Map ? _text((value['image'] as Map)['medium']) : null,
    );
  }

  static ShowRelation? _relation(Map edge) {
    final node = edge['node'];
    if (node is! Map) return null;
    final id = _int(node['id']);
    if (id == null) return null;
    final title = node['title'] is Map ? node['title'] as Map : const {};
    final romaji = _text(title['romaji']);
    final english = _text(title['english']);
    final shown = english ?? romaji;
    if (shown == null) return null;
    return ShowRelation(
      anilistId: id,
      malId: _int(node['idMal']),
      relation: _text(edge['relationType']) ?? 'OTHER',
      type: _text(node['type']),
      title: shown,
      altTitle: english != null && romaji != english ? romaji : null,
      cover: node['coverImage'] is Map ? _text((node['coverImage'] as Map)['medium']) : null,
      format: _text(node['format']),
      status: _text(node['status']),
      year: _int(node['seasonYear']),
      episodes: _int(node['episodes']),
    );
  }

  static ShowDate? _date(Object? value) {
    if (value is! Map) return null;
    final year = _int(value['year']);
    return year == null ? null : ShowDate(year: year, month: _int(value['month']), day: _int(value['day']));
  }

  /// The anime relations in AniList's display order (Prequel, Sequel, ...), without music.
  static List<ShowRelation> watchable(List<ShowRelation> relations) {
    int rank(ShowRelation r) {
      final i = relationOrder.indexOf(r.relation);
      return i < 0 ? relationOrder.length : i;
    }

    final kept = [
      for (final (i, r) in relations.indexed)
        if ((r.type == null || r.type == 'ANIME') && r.format != 'MUSIC') (i, r),
    ]..sort((a, b) {
        final byRank = rank(a.$2).compareTo(rank(b.$2));
        return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
      });
    return [for (final e in kept) e.$2];
  }

  /// "TV_SHORT" -> "Tv short"; short words stay as they are ("OVA").
  static String? humanize(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    if (raw.length <= 3) return raw;
    final lowered = raw.toLowerCase().replaceAll('_', ' ');
    return lowered.substring(0, 1).toUpperCase() + lowered.substring(1);
  }

  static String stripHtml(String text) => text
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp('<[^>]+>'), '')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  static int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

  static List<String> _strings(Object? v) => [if (v is List) for (final s in v) if (s is String && s.isNotEmpty) s];

  static List<Map> _objects(Object? v) => [if (v is List) for (final o in v) if (o is Map) o];
}

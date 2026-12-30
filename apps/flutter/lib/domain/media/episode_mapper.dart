/// Converts between entry-relative, absolute and TVDB season numbering using ani.zip (port of
/// `MediaCore/EpisodeMapper.swift`).
library;

import 'dart:convert';

import 'media_text.dart';

/// One episode in ani.zip's `episodes` map, seen from the AniList/MAL entry, absolute numbering and TVDB.
class EpisodeMapping {
  const EpisodeMapping({
    required this.key,
    this.entryEpisode,
    this.absolute,
    this.tvdbSeason,
    this.tvdbEpisode,
    required this.isSpecial,
  });

  /// The map key ("1", "S1").
  final String key;

  /// Episode number within the AniList/MAL entry; null for specials.
  final int? entryEpisode;
  final int? absolute;
  final int? tvdbSeason;
  final int? tvdbEpisode;
  final bool isSpecial;

  /// What trackers and AniSkip get: the entry-relative number. Specials are never sent.
  int? get trackerEpisode => isSpecial ? null : entryEpisode;

  @override
  bool operator ==(Object other) =>
      other is EpisodeMapping &&
      other.key == key &&
      other.entryEpisode == entryEpisode &&
      other.absolute == absolute &&
      other.tvdbSeason == tvdbSeason &&
      other.tvdbEpisode == tvdbEpisode &&
      other.isSpecial == isSpecial;

  @override
  int get hashCode => Object.hash(key, entryEpisode, absolute, tvdbSeason, tvdbEpisode, isSpecial);
}

class EpisodeMapperException implements Exception {
  const EpisodeMapperException();

  @override
  String toString() => 'EpisodeMapperException: invalid ani.zip JSON';
}

/// `https://api.ani.zip/mappings?anilist_id=…`, with a prequel-chain fallback when ani.zip has nothing.
class EpisodeMapper {
  const EpisodeMapper({required this.mappings, this.episodeCount});

  /// Parses an ani.zip response body. Keys that are not plain numbers, or entries in TVDB season 0, are specials.
  factory EpisodeMapper.fromAniZipJson(String body) {
    Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      throw const EpisodeMapperException();
    }
    if (root is! Map) throw const EpisodeMapperException();
    return EpisodeMapper.fromAniZip(root.cast<String, Object?>());
  }

  /// From an already decoded ani.zip object.
  factory EpisodeMapper.fromAniZip(Map<String, Object?> root) {
    final episodes = root['episodes'];
    final result = <EpisodeMapping>[];
    if (episodes is Map) {
      episodes.forEach((rawKey, value) {
        if (value is! Map) return;
        final key = rawKey.toString();
        final season = jsonInt(value['seasonNumber']);
        final entry = key.isEmpty || isAsciiDigits(key) ? int.tryParse(key) : null;
        final special = entry == null || season == 0;
        result.add(
          EpisodeMapping(
            key: key,
            entryEpisode: special ? null : entry,
            absolute: jsonInt(value['absoluteEpisodeNumber']),
            tvdbSeason: season,
            tvdbEpisode: jsonInt(value['episodeNumber']),
            isSpecial: special,
          ),
        );
      });
    }
    result.sort((lhs, rhs) {
      if (lhs.isSpecial != rhs.isSpecial) return lhs.isSpecial ? 1 : -1;
      final l = lhs.entryEpisode;
      final r = rhs.entryEpisode;
      if (l != null && r != null && l != r) return l.compareTo(r);
      return lhs.key.compareTo(rhs.key);
    });
    return EpisodeMapper(mappings: result, episodeCount: jsonInt(root['episodeCount']));
  }

  final List<EpisodeMapping> mappings;
  final int? episodeCount;

  EpisodeMapping? forEntry(int episode) {
    for (final m in mappings) {
      if (!m.isSpecial && m.entryEpisode == episode) return m;
    }
    return null;
  }

  EpisodeMapping? forAbsolute(int absolute) {
    for (final m in mappings) {
      if (!m.isSpecial && m.absolute == absolute) return m;
    }
    return null;
  }

  EpisodeMapping? forTvdb({required int season, required int episode}) {
    for (final m in mappings) {
      if (m.tvdbSeason == season && m.tvdbEpisode == episode) return m;
    }
    return null;
  }

  List<EpisodeMapping> get specials => mappings.where((m) => m.isSpecial).toList();

  /// The entry episode for a number a source shows: kept when it is within the entry, else read as absolute.
  int? resolveSourceNumber(int number) {
    if (number < 1) return null;
    if (number <= (episodeCount ?? mediaIntMax) && forEntry(number) != null) return number;
    return forAbsolute(number)?.entryEpisode;
  }

  /// Without ani.zip: a number within the entry's own count is already relative; otherwise subtract the episode
  /// counts of the prequel chain (oldest first). Null when the result falls outside the entry.
  static int? entryFromAbsolute(int number, {required List<int> prequelCounts, int? entryCount}) {
    if (entryCount != null && number >= 1 && number <= entryCount) return number;
    final relative = number - prequelCounts.fold<int>(0, (a, b) => a + b);
    if (relative < 1 || relative > (entryCount ?? mediaIntMax)) return null;
    return relative;
  }
}

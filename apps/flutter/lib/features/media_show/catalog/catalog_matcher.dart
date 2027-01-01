/// Finding an AniList title on the installed anime sources (port of `CatalogMatcher`).
library;

import '../../../data/db/media_records.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../domain/media/anime_match.dart';
import '../../../sources/media/media_models.dart';
import '../../../sources/media/media_source_host.dart';
import '../media_target.dart';
import 'catalog_models.dart';
import 'seanime_media.dart';

class CatalogMatch {
  const CatalogMatch({
    required this.sourceId,
    required this.sourceName,
    required this.url,
    required this.title,
    this.cover,
    this.verified = false,
    this.score,
  });

  final int sourceId;
  final String sourceName;
  final String url;
  final String title;
  final String? cover;
  final bool verified;
  final int? score;

  MediaTarget get target => MediaTarget(sourceId: sourceId, url: url, title: title, coverUrl: cover);
}

/// An installed source as the matcher uses it.
class MatchableSource {
  const MatchableSource({required this.id, required this.name, required this.host, this.iconUrl, this.isAniyomi = false});
  final int id;

  /// The source's own icon address and whether it is an Aniyomi extension on this device (the Watching from badge).
  final String? iconUrl;
  final bool isAniyomi;
  final String name;
  final MediaSourceHost host;

  /// [media] is the AniList entry the words are searched for, when it is known.
  Future<List<MediaItem>> search(String query, {CatalogMedia? media}) => host.search(
        query,
        options: media == null ? MediaCallOptions.none : MediaCallOptions(media: SeanimeMedia.of(media)),
      );

  Future<int?> malId(String url) async => (await host.getDetail(url)).malId;
}

abstract final class CatalogMatchScoring {
  static AnimeIdentity identity(CatalogMedia media) => AnimeIdentity(
        anilistId: media.id,
        malId: media.idMal,
        romaji: media.romaji ?? media.userPreferred ?? (media.english == null ? media.title : null),
        english: media.english,
        native: media.native,
        synonyms: media.synonyms,
        year: media.startYear,
        format: media.format,
        episodes: media.episodes,
      );

  static AnimeCandidate candidate(MediaItem item) {
    final episodes = item.extra['episodes'];
    return AnimeCandidate(
      url: item.url,
      title: item.title,
      englishTitle: item.englishTitle,
      year: item.year,
      type: item.type,
      // Only a count the source states as the entry's; sub/dub counts can be numbered from the series' start.
      episodes: episodes is num ? episodes.toInt() : null,
    );
  }

  static int score(CatalogMedia media, MediaItem item) => AnimeMatch.score(identity(media), candidate(item));

  static Future<(CatalogMatch, int)?> bestOn(CatalogMedia media, MatchableSource source) async {
    final id = identity(media);
    final items = <MediaItem>[];
    for (final query in id.queries()) {
      try {
        items.addAll((await source.search(query, media: media)).take(8));
      } on Object {
        // A failing source is skipped.
      }
      if (items.any((i) => AnimeMatch.score(id, candidate(i)) >= AnimeMatch.accept)) break;
    }
    final match = await AnimeMatch.pick(id, [for (final i in items) candidate(i)], (found) async {
      try {
        return await source.malId(found.url);
      } on Object {
        return null;
      }
    });
    if (match == null) return null;
    final item = items.firstWhere((i) => i.url == match.url);
    return (
      CatalogMatch(
        sourceId: source.id,
        sourceName: source.name,
        url: item.url,
        title: item.title,
        cover: item.cover,
        verified: match.verified,
        score: match.score,
      ),
      match.score,
    );
  }

  static Future<CatalogMatch?> findBest(CatalogMedia media, List<MatchableSource> sources) async {
    final results = await Future.wait([for (final s in sources) bestOn(media, s)]);
    (CatalogMatch, int)? best;
    for (final r in results) {
      if (r == null) continue;
      if (best == null) {
        best = r;
      } else if (r.$1.verified != best.$1.verified ? r.$1.verified : r.$2 > best.$2) {
        best = r;
      }
    }
    return best?.$1;
  }
}

/// The matcher with its sources and the mapping store.
class CatalogMatcher {
  CatalogMatcher({required this.repository, required this.sources});

  static const provider = 'anilist';

  final MediaRepository repository;
  final List<MatchableSource> sources;

  CatalogMatch? stored(CatalogMedia catalog) {
    for (final row in repository.mappings(provider, '${catalog.id}')) {
      final source = sources.where((s) => s.id == row.sourceId).firstOrNull;
      if (source != null) {
        return CatalogMatch(
          sourceId: row.sourceId,
          sourceName: source.name,
          url: row.url,
          title: catalog.title,
          cover: catalog.cover,
        );
      }
    }
    return null;
  }

  Future<CatalogMatch?> match(CatalogMedia catalog) async {
    final saved = stored(catalog);
    if (saved != null) return saved;
    final found = await CatalogMatchScoring.findBest(catalog, sources);
    if (found == null) return null;
    _remember(catalog, found.sourceId, found.url, manual: false);
    return found;
  }

  /// The saved match first, then the best of every other source.
  Future<List<CatalogMatch>> matchAll(CatalogMedia catalog) async {
    final saved = stored(catalog);
    final others = [for (final s in sources) if (s.id != saved?.sourceId) s];
    final found = [
      for (final r in await Future.wait([for (final s in others) CatalogMatchScoring.bestOn(catalog, s)]))
        if (r != null) r.$1,
    ]..sort((a, b) => a.sourceName.compareTo(b.sourceName));
    return [?saved, ...found];
  }

  Future<CatalogMatch?> matchOn(CatalogMedia catalog, int sourceId) async {
    final source = sources.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) return null;
    return (await CatalogMatchScoring.bestOn(catalog, source))?.$1;
  }

  void choose(CatalogMedia catalog, int sourceId, String url) => _remember(catalog, sourceId, url, manual: true);

  /// Free-text search on every source, each source's results best match first.
  Future<List<({MatchableSource source, List<MediaItem> items})>> searchAll(CatalogMedia catalog, String query) async {
    final results = await Future.wait([
      for (final s in sources)
        () async {
          try {
            final items = await s.search(query);
            items.sort((a, b) => CatalogMatchScoring.score(catalog, b).compareTo(CatalogMatchScoring.score(catalog, a)));
            return (source: s, items: items);
          } on Object {
            return (source: s, items: <MediaItem>[]);
          }
        }(),
    ]);
    return [for (final r in results) if (r.items.isNotEmpty) r];
  }

  void _remember(CatalogMedia catalog, int sourceId, String url, {required bool manual}) {
    repository.saveMapping(MediaMappingRecord(
      catalogProvider: provider,
      catalogId: '${catalog.id}',
      sourceId: sourceId,
      url: url,
      manual: manual,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    ));
  }
}

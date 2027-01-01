/// The `media` a Seanime streaming provider's `search(opts)` reads: the AniList entry under Seanime's field names
/// (desktop `AnimeIdentity::media_object`, `media_for_search`; contracts/source-shims/README.md).
library;

import '../../../domain/media/anime_match.dart';
import '../detail/media_detail_parts.dart' show rankAniListMatches;
import 'anilist_client.dart';
import 'catalog_models.dart';

abstract final class SeanimeMedia {
  /// AniList may be rate limited: a search goes on without the entry rather than wait.
  static const lookupTimeout = Duration(seconds: 6);

  static Map<String, Object?> of(CatalogMedia media) => {
        'id': media.id,
        'idMal': media.idMal,
        'romajiTitle': media.romaji ?? media.userPreferred,
        'englishTitle': media.english,
        'synonyms': media.synonyms,
        'status': media.status,
        'format': media.format,
        'episodeCount': media.episodes,
        'startDate': {'year': media.startYear},
      };

  /// The entry the words name, else AniList's first answer; null when AniList has nothing.
  static Future<Map<String, Object?>?> forSearch(AniListCatalogClient client, String query) async =>
      pick(await client.search(query.trim()).timeout(lookupTimeout), query);

  static Map<String, Object?>? pick(List<CatalogMedia> found, String query) {
    if (found.isEmpty) return null;
    final best = rankAniListMatches(found, [query]).firstOrNull;
    return of(best != null && best.score >= AnimeMatch.accept ? best.media : found.first);
  }
}

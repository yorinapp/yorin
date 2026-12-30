/// Writes a Stremio meta into the media tables, the same way the episode update service would, and saves Stremio
/// titles as anime (ports of `StremioEntryStore` in `StremioDetail.swift` and `StremioAnimeLibrary` in
/// `StremioAnime.swift`).
library;

import '../../../data/db/media_records.dart';
import '../../../data/db/records.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../domain/media/anime_detect.dart';
import '../../media_show/media_target.dart';
import '../core/stremio_anime_kind.dart';
import '../core/stremio_library.dart';
import '../core/stremio_models.dart';

class StremioStoreResult {
  const StremioStoreResult(this.media, this.added);
  final MediaRecord media;
  final int added;
}

abstract final class StremioEntryStore {
  /// What the show page opens for a catalog item.
  static MediaTarget targetOf(StremioMetaPreview item) => MediaTarget(
    sourceId: StremioLibrary.sourceId,
    url: StremioLibrary.entryUrl(item.type, item.id),
    title: item.name,
    coverUrl: item.poster,
    kind: item.type == 'movie' ? MediaKind.movie : MediaKind.tv,
  );

  /// Stores [meta] (and its episodes) for the entry at [url]; an anime ([StremioAnimeKind], with the types of the
  /// CloudStream extension it came from) saves as anime.
  static StremioStoreResult store(
    MediaRepository repo,
    StremioMeta meta, {
    required String url,
    String? coverUrl,
    Millis? now,
    List<String>? extensionTypes,
  }) {
    final isAnime = StremioAnimeKind.isAnime(id: meta.id, genres: meta.genres, extensionTypes: extensionTypes);
    final kind = isAnime ? MediaKind.anime : (meta.isMovie ? MediaKind.movie : MediaKind.tv);
    var saved = repo.networkToLocal(
      MediaRecord(kind: kind, sourceId: StremioLibrary.sourceId, url: url, title: meta.name, thumbnailUrl: meta.poster ?? coverUrl),
    );
    // A title moved to Anime (`docs/stremio-anime-detect.md`) stays anime.
    saved = repo.save(
      saved.copyWith(
        kind: saved.kind == MediaKind.anime ? MediaKind.anime : kind,
        title: meta.name.isEmpty ? saved.title : meta.name,
        description: meta.description ?? saved.description,
        genre: meta.genres.isEmpty ? saved.genre : meta.genres.join(', '),
        thumbnailUrl: meta.poster ?? saved.thumbnailUrl,
        backgroundUrl: meta.background ?? saved.backgroundUrl,
        year: meta.year ?? saved.year,
        initialized: true,
      ),
    );
    final id = saved.id;
    if (id == null) return StremioStoreResult(saved, 0);
    repo.setExternalIds(id, {for (final e in StremioLibrary.externalIds(meta)) e.key: e.value});
    final records = episodeRecords(meta, id);
    final added = repo.syncEpisodes(records, id, now: now);
    return StremioStoreResult(saved, added);
  }

  /// [meta]'s episodes as stored rows of the entry [mediaId] (iOS `StremioEntryStore.episodeRecords`).
  static List<MediaEpisodeRecord> episodeRecords(StremioMeta meta, int mediaId) => [
    for (final (index, episode) in StremioLibrary.episodes(meta).indexed)
      MediaEpisodeRecord(
        mediaId: mediaId,
        url: episode.url,
        name: episode.title ?? (meta.isMovie ? meta.name : 'Episode ${_number(episode.number)}'),
        episodeNumber: episode.number,
        seasonNumber: episode.season?.toDouble() ?? -1,
        sourceOrder: index,
        dateUpload: episode.releasedMs ?? 0,
        summary: episode.overview,
        previewUrl: episode.thumbnail,
      ),
  ];

  static String _number(double value) => value == value.roundToDouble() ? '${value.toInt()}' : '$value';

  /// A bare Stremio item (no meta yet), like the tracker import's: its page fills the episodes later.
  static MediaRecord storeBare(
    MediaRepository repo, {
    required MediaKind kind,
    required String url,
    required String title,
    String? poster,
    String? background,
    String? description,
    int? year,
  }) {
    final record = repo.networkToLocal(
      MediaRecord(
        kind: kind,
        sourceId: StremioLibrary.sourceId,
        url: url,
        title: title,
        thumbnailUrl: poster,
        backgroundUrl: background,
        description: description,
        year: year,
      ),
    );
    return record;
  }
}

/// Saving a Stremio title as anime, from its page or from a catalog card.
abstract final class StremioAnimeLibrary {
  /// The stored title as anime, with its AniList, MAL, Kitsu and IMDb ids.
  static MediaRecord markAnime(MediaRepository repo, AnimeIds found, MediaRecord record, {String? imdbId}) {
    final id = record.id;
    if (id == null) return record;
    final saved = repo.save(record.copyWith(kind: MediaKind.anime));
    repo.setExternalIds(id, {
      'anilist': '${found.anilistId}',
      'mal': ?found.malId?.toString(),
      'kitsu': ?found.kitsuId?.toString(),
      'imdb': ?imdbId,
    });
    return saved;
  }
}

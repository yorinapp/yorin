/// Fetching a title from a source and storing it (port of `MediaUpdateStore`).
library;

import '../../../data/db/media_records.dart';
import '../../../data/db/records.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../sources/media/media_models.dart';
import '../../../sources/media/media_source_host.dart';
import '../../../domain/media/episode_season_inference.dart';
import '../media_target.dart';

/// External id providers, as the `media_external_id` table keeps them.
abstract final class MediaExternalProvider {
  static const mal = 'mal';
  static const anilist = 'anilist';
  static const tmdb = 'tmdb';
  static const imdb = 'imdb';
}

class StoreResult {
  const StoreResult(this.media, this.added);
  final MediaRecord media;
  final int added;
}

abstract final class MediaStore {
  /// `getDetail`, then `getEpisodes` when the detail carries none.
  static Future<(MediaDetail, List<MediaEpisode>)> fetch(MediaSourceHost host, String url) async {
    final fresh = await host.getDetail(url);
    final list = fresh.episodes.isEmpty ? await host.getEpisodes(url) : fresh.episodes;
    return (fresh, list);
  }

  static StoreResult store(
    MediaRepository repository,
    MediaDetail fresh,
    List<MediaEpisode> list,
    MediaTarget target, {
    Millis? now,
  }) {
    var saved = repository.networkToLocal(MediaRecord(
      kind: target.kind,
      sourceId: target.sourceId,
      url: target.url,
      title: fresh.title.isEmpty ? target.title : fresh.title,
      thumbnailUrl: fresh.item.cover ?? target.coverUrl,
    ));
    final year = int.tryParse((fresh.item.year ?? '').length >= 4 ? fresh.item.year!.substring(0, 4) : '');
    saved = repository.save(saved.copyWith(
      title: fresh.title.isEmpty ? saved.title : fresh.title,
      description: fresh.description ?? saved.description,
      genre: fresh.item.genres.isEmpty ? saved.genre : fresh.item.genres.join(', '),
      thumbnailUrl: fresh.item.cover ?? saved.thumbnailUrl,
      year: year ?? saved.year,
      initialized: true,
    ));
    final id = saved.id;
    if (id == null) return StoreResult(saved, 0);
    final ids = <String, String>{
      if (fresh.malId != null) MediaExternalProvider.mal: '${fresh.malId}',
      if (fresh.anilistId != null) MediaExternalProvider.anilist: '${fresh.anilistId}',
      if (fresh.tmdbId != null) MediaExternalProvider.tmdb: '${fresh.tmdbId}',
    };
    if (ids.isNotEmpty) repository.setExternalIds(id, ids);
    final added = repository.syncEpisodes(records(list, id, kind: target.kind), id, now: now);
    return StoreResult(saved, added);
  }

  /// A source's episodes as rows, in its order. Anime lists that are several seasons get season numbers (the
  /// source's, the names', a restart in the numbers), so the page shows the seasons picker as a Movies & TV show does;
  /// a single season stays unnumbered (iOS `MediaUpdateStore.records`).
  static List<MediaEpisodeRecord> records(List<MediaEpisode> list, int mediaId, {MediaKind kind = MediaKind.anime}) {
    final seasons = kind == MediaKind.anime
        ? EpisodeSeasonInference.seasons([
            for (final e in list)
              SeasonEntry(
                title: e.title,
                number: e.number,
                season: _asDouble(e.extra['season'] ?? e.extra['seasonNumber']),
              ),
          ])
        : const <double>[];
    return [
      for (var i = 0; i < list.length; i++)
        MediaEpisodeRecord(
          mediaId: mediaId,
          url: list[i].url,
          name: list[i].title ?? 'Episode ${MediaTimeText.number(list[i].number)}',
          episodeNumber: list[i].number,
          seasonNumber: i < seasons.length ? seasons[i] : -1,
          sourceOrder: i,
          filler: list[i].filler,
          previewUrl: list[i].thumbnail,
        ),
    ];
  }

  static double? _asDouble(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
}

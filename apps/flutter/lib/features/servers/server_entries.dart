/// Writes a server title or a shared-folder file into the media tables, the way their show page stores it (ports of
/// `JellyfinEntryStore` and `ShareEntryStore`).
library;

import '../../data/db/media_records.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../l10n/l10n.dart';
import 'jellyfin_models.dart';
import 'share_models.dart';

/// A title on a server or share: what a poster or a file row opens.
class ServerTitle {
  const ServerTitle({required this.sourceId, required this.url, required this.title, this.coverUrl, required this.kind});

  final int sourceId;

  /// Jellyfin: the item id. Share: the file's path.
  final String url;
  final String title;
  final String? coverUrl;
  final MediaKind kind;
}

class StoredEntry {
  const StoredEntry({required this.media, required this.added});
  final MediaRecord media;
  final int added;
}

abstract final class JellyfinEntryStore {
  static StoredEntry store(
    MediaRepository repo, {
    required JellyfinDetails details,
    required List<JellyfinEpisode> episodes,
    required ServerTitle target,
    int? now,
  }) {
    final kind = details.kind == JellyfinKind.movie ? MediaKind.movie : MediaKind.tv;
    var saved = repo.networkToLocal(MediaRecord(
      kind: kind,
      sourceId: target.sourceId,
      url: target.url,
      title: details.title,
      thumbnailUrl: details.posterUrl ?? target.coverUrl,
    ));
    saved = saved.copyWith(
      kind: kind,
      title: details.title,
      description: details.description ?? saved.description,
      genre: details.genres.isEmpty ? saved.genre : details.genres.join(', '),
      thumbnailUrl: details.posterUrl ?? saved.thumbnailUrl,
      backgroundUrl: details.backdropUrl ?? saved.backgroundUrl,
      year: details.year ?? saved.year,
      initialized: true,
    );
    saved = repo.save(saved);
    final id = saved.id;
    if (id == null) return StoredEntry(media: saved, added: 0);
    repo.setExternalIds(id, details.externalIds);
    final rows = [
      for (final (index, episode) in episodes.indexed)
        MediaEpisodeRecord(
          mediaId: id,
          url: episode.url,
          name: episode.title.isEmpty ? currentL10n().serversEpisodeNumber(_number(episode.number)) : episode.title,
          episodeNumber: episode.number,
          sourceOrder: index,
          seasonNumber: episode.season?.toDouble() ?? -1,
          previewUrl: episode.stillUrl,
          summary: episode.summary,
          dateUpload: episode.airDateMs ?? 0,
        ),
    ];
    final added = repo.syncEpisodes(rows, id, now: now);
    // The server keeps the watch state: merge it in (seen is never undone here).
    final stored = repo.episodesOf(id);
    for (final episode in episodes) {
      final local = stored.where((e) => e.url == episode.url).firstOrNull;
      final rowId = local?.id;
      if (local == null || rowId == null) continue;
      final merged = JellyfinMapping.mergeWatchState(
        localSeen: local.seen,
        localPositionMs: local.positionMs,
        played: episode.played,
        serverPositionMs: episode.positionMs,
      );
      if (merged.seen != local.seen || merged.positionMs != local.positionMs) {
        repo.setWatchState(rowId, seen: merged.seen, positionMs: merged.positionMs, durationMs: episode.durationMs);
      }
    }
    return StoredEntry(media: saved, added: added);
  }

  /// "1", "12", "1.5".
  static String _number(double n) => n == n.truncateToDouble() ? '${n.toInt()}' : '$n';
}

abstract final class ShareEntryStore {
  /// A share file as a movie-like title with one episode, the file itself.
  static StoredEntry store(
    MediaRepository repo, {
    required String shareName,
    required ShareKind shareKind,
    required ServerTitle target,
    int? now,
  }) {
    final name = ShareListing.lastSegment(target.url);
    final title = target.title.isEmpty ? ShareListing.fileTitle(name) : target.title;
    var saved = repo.networkToLocal(MediaRecord(
      kind: MediaKind.movie,
      sourceId: target.sourceId,
      url: target.url,
      title: title,
    ));
    saved = saved.copyWith(
      kind: MediaKind.movie,
      description: saved.description ?? '$shareName · ${shareKind.title}\n${target.url}',
      initialized: true,
    );
    saved = repo.save(saved);
    final id = saved.id;
    if (id == null) return StoredEntry(media: saved, added: 0);
    final added = repo.syncEpisodes(
      [MediaEpisodeRecord(mediaId: id, url: target.url, name: name, episodeNumber: 1, sourceOrder: 0)],
      id,
      now: now,
    );
    return StoredEntry(media: saved, added: added);
  }
}

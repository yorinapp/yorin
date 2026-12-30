/// The merge of several devices' media snapshots (iOS `MangaData/Sync/MediaSyncMerge.swift`), with the manga merge's
/// rules: per field the latest change wins, ties break the same way everywhere, so the result does not depend on the
/// order the snapshots come in and merging a result again changes nothing. No Flutter imports.
library;

import '../manga/sync_merge.dart';
import '../sync_support.dart';
import 'media_sync_model.dart';

class MediaSyncMergeResult {
  const MediaSyncMergeResult(this.snapshot, this.categoryAliases);

  final MediaSyncSnapshot snapshot;

  /// Media categories made separately on two devices under the same name are one category.
  final Map<String, String> categoryAliases;
}

abstract final class MediaSyncMerge {
  static MediaSyncMergeResult merge(List<MediaSyncSnapshot> snapshots) {
    final (categories, aliases) = SyncMerge.mergeCategories([for (final s in snapshots) ...s.categories]);
    final media = <MediaSyncKey, MediaSyncEntry>{};
    for (final entry in [for (final s in snapshots) ...s.media]) {
      final existing = media[entry.key];
      media[entry.key] = existing == null ? _normalized(entry) : _merge(existing, entry);
    }
    final merged = [
      for (final entry in media.values)
        entry.copy()
          ..categories = entry.categories.withValue(
            {for (final id in entry.categories.value) aliases[id] ?? id}.toList()..sort(),
          ),
    ]..sort((a, b) => a.key.compareTo(b.key));
    return MediaSyncMergeResult(MediaSyncSnapshot(categories: categories, media: merged), aliases);
  }

  static MediaSyncEntry _merge(MediaSyncEntry lhs, MediaSyncEntry rhs) {
    // Details from whichever side last changed its library state (the larger title on a tie).
    final rhsDetails =
        rhs.library.at > lhs.library.at || (rhs.library.at == lhs.library.at && rhs.title.compareTo(lhs.title) > 0);
    final result = (rhsDetails ? rhs : lhs).copy();
    final other = rhsDetails ? lhs : rhs;
    // Union of the external ids; the ones the winning side has are kept.
    result.externalIds = {...other.externalIds, ...result.externalIds};
    result
      ..library = lhs.library.merged(rhs.library)
      ..episodeFlags = lhs.episodeFlags.merged(rhs.episodeFlags)
      ..viewerFlags = lhs.viewerFlags.merged(rhs.viewerFlags)
      ..categories = lhs.categories.merged(rhs.categories)
      ..tracks = mergeTracks([...lhs.tracks, ...rhs.tracks])
      ..episodes = mergeEpisodes([...lhs.episodes, ...rhs.episodes]);
    return result;
  }

  static MediaSyncEntry _normalized(MediaSyncEntry entry) => entry.copy()
    ..tracks = mergeTracks(entry.tracks)
    ..episodes = mergeEpisodes(entry.episodes);

  /// Per tracker, link / status / score / progress / dates / removal merge separately. Used by the novels merge too.
  static List<MediaSyncTrack> mergeTracks(List<MediaSyncTrack> all) {
    final byTracker = <int, MediaSyncTrack>{};
    for (final track in all) {
      final existing = byTracker[track.trackerId];
      byTracker[track.trackerId] = existing == null
          ? track
          : MediaSyncTrack(
              trackerId: track.trackerId,
              link: existing.link.merged(track.link),
              status: existing.status.merged(track.status),
              score: existing.score.merged(track.score),
              progress: existing.progress.merged(track.progress),
              dates: existing.dates.merged(track.dates),
              deleted: existing.deleted.merged(track.deleted),
            );
    }
    return byTracker.values.toList()..sort((a, b) => a.trackerId.compareTo(b.trackerId));
  }

  static List<MediaSyncEpisode> mergeEpisodes(List<MediaSyncEpisode> all) {
    final byUrl = <String, MediaSyncEpisode>{};
    for (final episode in all) {
      final existing = byUrl[episode.url];
      if (existing == null) {
        byUrl[episode.url] = episode.clone();
        continue;
      }
      existing.info ??= episode.info;
      existing.seen = existing.seen.merged(episode.seen);
      existing.bookmark = existing.bookmark.merged(episode.bookmark);
      final position = existing.position.merged(episode.position);
      existing.positionDevice = mergedPositionDevice(
        existing.position,
        existing.positionDevice,
        episode.position,
        episode.positionDevice,
        position,
      );
      existing.position = position;
      existing.durationMs = maxMillis(existing.durationMs, episode.durationMs);
      existing.lastSeen = maxMillis(existing.lastSeen, episode.lastSeen);
      // Watch time per device only grows; the largest is the best estimate without counting the same watching twice.
      existing.watchMs = maxMillis(existing.watchMs, episode.watchMs);
      existing.historyCleared = maxMillis(existing.historyCleared, episode.historyCleared);
    }
    return byUrl.values.toList()..sort((a, b) => a.url.compareTo(b.url));
  }
}

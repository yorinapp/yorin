/// The merge of several devices' manga snapshots (iOS `MangaData/Sync/SyncMerge.swift`): per field the latest change
/// wins, ties break the same way everywhere, so the result does not depend on the order and merging it again changes
/// nothing. No Flutter imports.
library;

import 'sync_model.dart';

class SyncMergeResult {
  const SyncMergeResult(this.snapshot, this.categoryAliases);

  final SyncSnapshot snapshot;

  /// Categories made separately on two devices under the same name are one: each maps to the smallest id.
  final Map<String, String> categoryAliases;
}

abstract final class SyncMerge {
  static SyncMergeResult merge(List<SyncSnapshot> snapshots) {
    final (categories, aliases) = mergeCategories([for (final s in snapshots) ...s.categories]);
    final manga = <SyncMangaKey, SyncManga>{};
    for (final entry in [for (final s in snapshots) ...s.manga]) {
      final existing = manga[entry.key];
      manga[entry.key] = existing == null ? _normalized(entry) : _mergeManga(existing, entry);
    }
    final merged = [
      for (final entry in manga.values)
        entry.copy()
          ..categories = entry.categories.withValue(
            {for (final id in entry.categories.value) aliases[id] ?? id}.toList()..sort(),
          ),
    ]..sort((a, b) => a.key.compareTo(b.key));
    return SyncMergeResult(SyncSnapshot(categories: categories, manga: merged), aliases);
  }

  static (List<SyncCategory>, Map<String, String>) mergeCategories(List<SyncCategory> all) {
    final byId = <String, SyncCategory>{};
    for (final category in all) {
      final existing = byId[category.id];
      byId[category.id] = existing == null
          ? category
          : SyncCategory(
              id: category.id,
              name: existing.name.merged(category.name),
              order: existing.order.merged(category.order),
              flags: existing.flags.merged(category.flags),
              sort: existing.sort.merged(category.sort),
              deleted: existing.deleted.merged(category.deleted),
            );
    }
    final aliases = <String, String>{};
    final groups = <String, List<SyncCategory>>{};
    for (final c in byId.values.where((c) => !c.deleted.value)) {
      groups.putIfAbsent(c.name.value.trim().toLowerCase(), () => []).add(c);
    }
    for (final group in groups.values.where((g) => g.length > 1)) {
      final ids = [for (final c in group) c.id]..sort();
      for (final id in ids.skip(1)) {
        aliases[id] = ids.first;
        byId.remove(id);
      }
    }
    return ([...byId.values]..sort((a, b) => a.id.compareTo(b.id)), aliases);
  }

  static SyncManga _mergeManga(SyncManga lhs, SyncManga rhs) {
    // Details for showing a manga not yet here: from whichever side last changed its library state.
    final takeRight =
        rhs.library.at > lhs.library.at || (rhs.library.at == lhs.library.at && rhs.title.compareTo(lhs.title) > 0);
    final result = (takeRight ? rhs : lhs).copy()
      ..library = lhs.library.merged(rhs.library)
      ..viewerFlags = lhs.viewerFlags.merged(rhs.viewerFlags)
      ..chapterFlags = lhs.chapterFlags.merged(rhs.chapterFlags)
      ..excludedScanlators = lhs.excludedScanlators.merged(rhs.excludedScanlators)
      ..categories = lhs.categories.merged(rhs.categories)
      ..customInfo = lhs.customInfo.merged(rhs.customInfo)
      ..tracks = mergeTracks([...lhs.tracks, ...rhs.tracks])
      ..chapters = mergeChapters([...lhs.chapters, ...rhs.chapters]);
    return result;
  }

  /// A single snapshot's entry in the same shape a merge produces (sorted, deduplicated).
  static SyncManga _normalized(SyncManga entry) => entry.copy()
    ..tracks = mergeTracks(entry.tracks)
    ..chapters = mergeChapters(entry.chapters);

  static List<SyncTrack> mergeTracks(List<SyncTrack> all) {
    final bySync = <int, SyncTrack>{};
    for (final track in all) {
      final existing = bySync[track.syncId];
      bySync[track.syncId] = existing == null
          ? track
          : SyncTrack(
              syncId: track.syncId,
              link: existing.link.merged(track.link),
              status: existing.status.merged(track.status),
              score: existing.score.merged(track.score),
              progress: existing.progress.merged(track.progress),
              deleted: existing.deleted.merged(track.deleted),
            );
    }
    return bySync.values.toList()..sort((a, b) => a.syncId.compareTo(b.syncId));
  }

  static List<SyncChapter> mergeChapters(List<SyncChapter> all) {
    final byUrl = <String, SyncChapter>{};
    for (final chapter in all) {
      final existing = byUrl[chapter.url];
      if (existing == null) {
        byUrl[chapter.url] = chapter.clone();
        continue;
      }
      existing.info ??= chapter.info?.clone();
      // The latest fetch any device recorded as an update; one that has the chapter as "came with the manga"
      // publishes none, so it never hides another's real one.
      final fetched = [existing.info?.dateFetch, chapter.info?.dateFetch].nonNulls.fold<int?>(
        null,
        (a, b) => a == null || b > a ? b : a,
      );
      existing.info?.dateFetch = fetched;
      existing.read = existing.read.merged(chapter.read);
      existing.bookmark = existing.bookmark.merged(chapter.bookmark);
      final lastPage = existing.lastPageRead.merged(chapter.lastPageRead);
      existing.lastPageDevice = _positionDevice(existing, chapter, lastPage);
      existing.lastPageRead = lastPage;
      existing.lastRead = existing.lastRead > chapter.lastRead ? existing.lastRead : chapter.lastRead;
      // Total time read per device only grows; the largest is the best estimate without counting twice.
      existing.timeRead = existing.timeRead > chapter.timeRead ? existing.timeRead : chapter.timeRead;
      existing.historyCleared = existing.historyCleared > chapter.historyCleared
          ? existing.historyCleared
          : chapter.historyCleared;
    }
    return byUrl.values.toList()..sort((a, b) => a.url.compareTo(b.url));
  }

  /// The device behind the merged reading position: the one whose position won. On a tie a known device beats an
  /// unknown one and the smaller id breaks a clash.
  static SyncPositionDevice? _positionDevice(SyncChapter lhs, SyncChapter rhs, Stamped<int> merged) {
    final left = lhs.lastPageRead;
    final right = rhs.lastPageRead;
    if (left.at != right.at) return left.at > right.at ? lhs.lastPageDevice : rhs.lastPageDevice;
    if (left.value != right.value) return merged.value == left.value ? lhs.lastPageDevice : rhs.lastPageDevice;
    final a = lhs.lastPageDevice;
    final b = rhs.lastPageDevice;
    if (a != null && b != null) return a.id.compareTo(b.id) <= 0 ? a : b;
    return a ?? b;
  }
}

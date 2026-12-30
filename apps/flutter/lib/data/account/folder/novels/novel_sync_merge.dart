/// The merge of several devices' novel snapshots (iOS `MangaData/Sync/NovelSyncMerge.swift`), with the media merge's
/// rules: per field the latest change wins (ties broken the same way everywhere). The locator is last-writer-wins with
/// its device. No Flutter imports.
library;

import '../manga/sync_merge.dart';
import '../media/media_sync_merge.dart';
import '../sync_support.dart';
import 'novel_sync_model.dart';

class NovelSyncMergeResult {
  const NovelSyncMergeResult(this.snapshot, this.categoryAliases);

  final NovelSyncSnapshot snapshot;

  /// Novel categories made separately on two devices under the same name are one category.
  final Map<String, String> categoryAliases;
}

abstract final class NovelSyncMerge {
  static NovelSyncMergeResult merge(List<NovelSyncSnapshot> snapshots) {
    final (categories, aliases) = SyncMerge.mergeCategories([for (final s in snapshots) ...s.categories]);
    final novels = <NovelSyncKey, NovelSyncEntry>{};
    for (final entry in [for (final s in snapshots) ...s.novels]) {
      final existing = novels[entry.key];
      novels[entry.key] = existing == null ? _normalized(entry) : _merge(existing, entry);
    }
    final merged = [
      for (final entry in novels.values)
        entry.copy()
          ..categories = entry.categories.withValue(
            {for (final id in entry.categories.value) aliases[id] ?? id}.toList()..sort(),
          ),
    ]..sort((a, b) => a.key.compareTo(b.key));
    return NovelSyncMergeResult(NovelSyncSnapshot(categories: categories, novels: merged), aliases);
  }

  static NovelSyncEntry _merge(NovelSyncEntry lhs, NovelSyncEntry rhs) {
    // Details from whichever side last changed its library state (the larger title on a tie).
    final rhsDetails =
        rhs.library.at > lhs.library.at || (rhs.library.at == lhs.library.at && rhs.title.compareTo(lhs.title) > 0);
    final result = (rhsDetails ? rhs : lhs).copy();
    final other = rhsDetails ? lhs : rhs;
    result
      ..externalIds = {...other.externalIds, ...result.externalIds}
      ..author = result.author ?? other.author
      ..thumbnailUrl = result.thumbnailUrl ?? other.thumbnailUrl
      ..library = lhs.library.merged(rhs.library)
      ..chapterFlags = lhs.chapterFlags.merged(rhs.chapterFlags)
      ..viewerFlags = lhs.viewerFlags.merged(rhs.viewerFlags)
      ..categories = lhs.categories.merged(rhs.categories)
      ..tracks = MediaSyncMerge.mergeTracks([...lhs.tracks, ...rhs.tracks])
      ..chapters = mergeChapters([...lhs.chapters, ...rhs.chapters]);
    return result;
  }

  static NovelSyncEntry _normalized(NovelSyncEntry entry) => entry.copy()
    ..tracks = MediaSyncMerge.mergeTracks(entry.tracks)
    ..chapters = mergeChapters(entry.chapters);

  static List<NovelSyncChapter> mergeChapters(List<NovelSyncChapter> all) {
    final byUrl = <String, NovelSyncChapter>{};
    for (final chapter in all) {
      final existing = byUrl[chapter.url];
      if (existing == null) {
        byUrl[chapter.url] = chapter.clone();
        continue;
      }
      existing.info ??= chapter.info;
      existing.read = existing.read.merged(chapter.read);
      existing.bookmark = existing.bookmark.merged(chapter.bookmark);
      final locator = existing.locator.merged(chapter.locator);
      existing.locatorDevice = mergedPositionDevice(
        existing.locator,
        existing.locatorDevice,
        chapter.locator,
        chapter.locatorDevice,
        locator,
      );
      existing.locator = locator;
      existing.lastRead = maxMillis(existing.lastRead, chapter.lastRead);
      existing.readMs = maxMillis(existing.readMs, chapter.readMs);
      existing.historyCleared = maxMillis(existing.historyCleared, chapter.historyCleared);
    }
    return byUrl.values.toList()..sort((a, b) => a.url.compareTo(b.url));
  }
}

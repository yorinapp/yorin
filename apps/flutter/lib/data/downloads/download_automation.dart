/// The automatic parts of downloading (ports of `AutoDownloads.swift`, `DownloadCleanup.swift` and
/// `QueueDownloads.swift`): download ahead while reading, "delete after reading", downloading new chapters after a
/// library update, "delete N days after reading", and downloading ahead for the Up next queue. The reader, the
/// library updater and the app's start call these (wiring in the report).
library;

import 'dart:async';

import '../db/records.dart';
import '../db/repositories/category_repository.dart';
import '../db/repositories/chapter_repository.dart';
import '../db/repositories/history_repository.dart';
import '../db/repositories/manga_repository.dart';
import '../db/scanlator_filter.dart';
import 'chapter_download_logic.dart';
import 'chapter_download_manager.dart';
import 'download_network.dart';
import 'download_settings.dart';

/// A series in the Up next queue: its source and URL.
class SeriesKey {
  const SeriesKey({required this.source, required this.url});
  final int source;
  final String url;
}

class DownloadAutomation {
  DownloadAutomation({
    required this.manager,
    required this.mangas,
    required this.chapters,
    required this.history,
    required this.categories,
    required this.settings,
    required this.network,
    required this.sourceName,
    this.upNext,
    DateTime Function()? now,
    this.onCleanupRan,
  }) : now = now ?? DateTime.now;

  final ChapterDownloadManager manager;
  final MangaRepository mangas;
  final ChapterRepository chapters;
  final HistoryRepository history;
  final CategoryRepository categories;
  final DownloadSettings Function() settings;
  final DownloadNetwork network;

  /// The name a source's downloads folder has (the details page's source name).
  final String Function(int sourceId) sourceName;

  /// The Up next queue's series, when the queue exists.
  final Future<List<SeriesKey>> Function()? upNext;
  final DateTime Function() now;

  /// Saves the time of a cleanup run (the setting `download_cleanup_last_run`).
  final void Function(double secondsSinceEpoch)? onCleanupRan;

  int? _lastAheadChapter;
  var _queueRunning = false;
  DateTime? _lastQueueRun;
  static const _minimumQueueGap = Duration(seconds: 60);

  // MARK: Download ahead

  /// The reader's hook, called for every page shown; acts once per chapter.
  Future<void> pageShown({
    required ChapterRecord chapter,
    required MangaRecord? manga,
    required List<ChapterRecord> Function() chaptersOldestFirst,
  }) async {
    final id = chapter.id;
    if (id == null || id == _lastAheadChapter) return;
    _lastAheadChapter = id;
    await chapterOpened(chapter, manga: manga, chaptersOldestFirst: chaptersOldestFirst());
  }

  /// [chapter] just became the one being read. Library manga only.
  Future<void> chapterOpened(ChapterRecord chapter, {required MangaRecord? manga, required List<ChapterRecord> chaptersOldestFirst}) async {
    final options = settings();
    if (manga == null || !manga.favorite || options.downloadAhead <= 0) return;
    if (!await network.allowsAutomatic(onlyOnWifi: options.downloadAheadOnlyOnWifi)) return;
    final name = sourceName(manga.source);
    final known = <int>{};
    for (final c in chaptersOldestFirst) {
      if (c.id != null && await manager.isDownloaded(c, manga, name)) known.add(c.id!);
    }
    final picked = DownloadAheadLogic.selection(
      current: chapter,
      chaptersOldestFirst: chaptersOldestFirst,
      count: options.downloadAhead,
      isDownloaded: (c) => known.contains(c.id) || manager.snapshot.itemFor(c.id ?? -1) != null,
    );
    if (picked.isNotEmpty) manager.enqueue(picked, manga, name);
  }

  // MARK: Delete after reading

  /// The reader moved on from [finished]: deletes the chapter [slots] behind it (setting "Delete after reading").
  Future<void> chapterFinished(
    ChapterRecord finished, {
    required MangaRecord manga,
    required List<ChapterRecord> chaptersOldestFirst,
  }) async {
    final options = settings();
    final target = DeleteAfterReadLogic.target(
      finished: finished,
      chaptersOldestFirst: chaptersOldestFirst,
      slots: options.removeAfterReadSlots,
      keepBookmarked: options.cleanupKeepsBookmarked,
    );
    if (target == null) return;
    final keep = DeleteAfterReadLogic.deletable([target], excludedCategory: _inExcludedCategory(manga));
    if (keep.isEmpty) return;
    await manager.delete(keep, manga, sourceName(manga.source));
  }

  /// Android "Excluded categories": whether [manga] is in a category whose read chapters stay.
  bool _inExcludedCategory(MangaRecord manga) {
    final excluded = settings().removeExcludeCategoryNames;
    if (excluded.isEmpty || manga.id == null) return false;
    final ids = categories.categoryIdsOf(manga.id!);
    final names = ids.isEmpty ? const <String>[] : [for (final c in categories.all()) if (ids.contains(c.id)) c.name];
    return DeleteAfterReadLogic.inExcludedCategory(excluded, names);
  }

  /// "Remove after marking as read": chapters marked read by hand (the details page, a swipe).
  Future<void> markedRead(List<ChapterRecord> marked, {required MangaRecord manga}) async {
    final options = settings();
    if (!options.removeAfterMarkedAsRead) return;
    final deletable = DeleteAfterReadLogic.deletable([
      for (final c in marked)
        if (!(options.cleanupKeepsBookmarked && c.bookmark)) c,
    ], excludedCategory: _inExcludedCategory(manga));
    if (deletable.isNotEmpty) await manager.delete(deletable, manga, sourceName(manga.source));
  }

  // MARK: New chapters

  /// A library update found [added] chapters of [manga]: downloads them when the setting and the manga's categories
  /// allow. Returns how many were queued. [allowed] is false when this run is not downloading (the Wi-Fi check, see
  /// [newChaptersAllowed]).
  Future<int> downloadNewChapters(MangaRecord manga, List<ChapterRecord> added, {required bool allowed}) async {
    if (!allowed || added.isEmpty) return 0;
    final options = settings();
    final ok = AutoDownloadNew.shouldDownload(
      favorite: manga.favorite,
      categories: manga.id == null ? const [] : categories.categoryIdsOf(manga.id!),
      included: options.newChapterCategories,
      excluded: options.newChapterExcluded,
    );
    if (!ok) return 0;
    var visible = ScanlatorFilter.visibleFor(added, manga);
    if (options.newChaptersUnreadOnly && manga.id != null) {
      // Native `FilterChaptersForDownload`: a chapter whose number is already read (a copy from another scanlator)
      // is skipped.
      final read = {
        for (final c in chapters.chaptersOf(manga.id!))
          if (c.read && c.isRecognizedNumber) c.chapterNumber,
      };
      visible = [
        for (final c in visible)
          if (!read.contains(c.chapterNumber)) c,
      ];
    }
    manager.enqueue(visible, manga, sourceName(manga.source));
    return visible.length;
  }

  /// Decided once per library update: "Download new chapters" is on and the network allows it.
  Future<bool> newChaptersAllowed() async {
    final options = settings();
    return options.downloadNewChapters && await network.allowsAutomatic(onlyOnWifi: options.newChaptersOnlyOnWifi);
  }

  // MARK: Cleanup

  /// "Delete downloaded chapters N days after reading": at most every few hours, when the app opens.
  Future<int> cleanupIfDue(List<DownloadedChapterRef> downloaded, {required double lastRunSeconds}) async {
    final options = settings();
    final days = options.deleteAfterDays;
    if (days <= 0 || !DownloadCleanupLogic.due(lastRunSeconds, now())) return 0;
    onCleanupRan?.call(now().millisecondsSinceEpoch / 1000);
    final read = history.lastReadTimes([
      for (final d in downloaded)
        if (d.chapter.id != null) d.chapter.id!,
    ]);
    final expired = DownloadCleanupLogic.expired(
      [
        for (final d in downloaded)
          if (d.chapter.id != null)
            CleanupCandidate(chapterId: d.chapter.id!, read: d.chapter.read, bookmarked: d.chapter.bookmark, lastRead: read[d.chapter.id]),
      ],
      days: days,
      keepBookmarked: options.cleanupKeepsBookmarked,
      now: now().millisecondsSinceEpoch,
    );
    var deleted = 0;
    final byManga = <int, List<DownloadedChapterRef>>{};
    for (final d in downloaded.where((d) => expired.contains(d.chapter.id))) {
      byManga.putIfAbsent(d.manga.id ?? -1, () => []).add(d);
    }
    for (final group in byManga.values) {
      await manager.delete([for (final d in group) d.chapter], group.first.manga, group.first.sourceName);
      deleted += group.length;
    }
    return deleted;
  }

  // MARK: Up next queue

  /// Downloads the next unread chapters of each queued series. Returns the chapter ids it queued. [charging] is
  /// asked from [network]; [force] skips the gap between foreground runs.
  Future<List<int>> runQueueDownloads({bool force = false}) async {
    final options = settings();
    final series = upNext;
    if (series == null || _queueRunning) return const [];
    if (!QueueDownloadLogic.allowed(
      enabled: options.queueEnabled,
      onlyWhileCharging: options.queueOnlyWhileCharging,
      charging: await network.isCharging(),
    )) {
      return const [];
    }
    final last = _lastQueueRun;
    if (!force && last != null && now().difference(last) < _minimumQueueGap) return const [];
    final queue = await series();
    if (queue.isEmpty || !await network.allowsAutomatic(onlyOnWifi: options.queueOnlyOnWifi)) return const [];
    _queueRunning = true;
    _lastQueueRun = now();
    try {
      final queued = <int>[];
      for (final key in queue) {
        queued.addAll(await _downloadAhead(key, options.queueCount));
      }
      return queued;
    } finally {
      _queueRunning = false;
    }
  }

  Future<List<int>> _downloadAhead(SeriesKey key, int count) async {
    final manga = mangas.byUrl(key.url, key.source);
    final mangaId = manga?.id;
    if (manga == null || mangaId == null) return const [];
    final visible = ScanlatorFilter.visibleFor(chapters.chaptersOf(mangaId), manga);
    final name = sourceName(manga.source);
    final known = <int>{};
    for (final c in visible) {
      if (c.id != null && await manager.isDownloaded(c, manga, name)) known.add(c.id!);
    }
    final picked = QueueDownloadLogic.selection(
      visible,
      count: count,
      isDownloaded: (c) => known.contains(c.id) || manager.snapshot.itemFor(c.id ?? -1) != null,
    );
    if (picked.isEmpty) return const [];
    manager.enqueue(picked, manga, name);
    return [
      for (final c in picked)
        if (c.id != null) c.id!,
    ];
  }
}

/// A downloaded chapter with its manga and the source name its folder is under, for [DownloadAutomation.cleanupIfDue].
class DownloadedChapterRef {
  const DownloadedChapterRef({required this.chapter, required this.manga, required this.sourceName});
  final ChapterRecord chapter;
  final MangaRecord manga;
  final String sourceName;
}

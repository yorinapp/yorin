/// The [DownloadsGateway] the Details page and Reader use, over the chapter download manager.
library;

import 'dart:async';
import 'dart:io';

import '../../domain/manga.dart';
import '../../features/details/details_hooks.dart';
import '../db/records.dart';
import '../db/repositories/chapter_repository.dart';
import '../db/repositories/manga_repository.dart';
import 'chapter_download_manager.dart';

/// Offline pages of a chapter, for the Reader: it opens these instead of asking the source when they exist.
abstract interface class LocalChapterPages {
  /// The chapter's pages as `file:` pages, or null when it is not downloaded.
  Future<List<ReaderPage>?> localPages(ChapterRecord chapter, MangaRecord manga);

  /// Whether the chapter is on disk.
  Future<bool> isDownloaded(ChapterRecord chapter, MangaRecord manga);
}

class ChapterDownloadsGateway implements DownloadsGateway, LocalChapterPages {
  ChapterDownloadsGateway({
    required this.manager,
    required this.mangas,
    required this.chapters,
    required this.sourceName,
    required this.cacheDirectory,
  });

  final ChapterDownloadManager manager;
  final MangaRepository mangas;
  final ChapterRepository chapters;

  /// The name a source's downloads folder has (the same one the details page passes to [enqueue]).
  final String Function(int sourceId) sourceName;

  /// Where a `.cbz` chapter is unpacked to be read.
  final Future<Directory> Function() cacheDirectory;

  @override
  bool get available => true;

  @override
  Stream<Map<int, ChapterDownloadStatus>> watch(int mangaId) {
    late StreamController<Map<int, ChapterDownloadStatus>> controller;
    StreamSubscription<ChapterDownloadSnapshot>? managerSubscription;
    StreamSubscription<List<ChapterRecord>>? chaptersSubscription;
    var list = chapters.chaptersOf(mangaId);

    Map<int, ChapterDownloadStatus> statuses() {
      final snapshot = manager.snapshot;
      final result = <int, ChapterDownloadStatus>{};
      for (final chapter in list) {
        final id = chapter.id;
        if (id == null) continue;
        final item = snapshot.itemFor(id);
        if (item != null) {
          result[id] = switch (item.phase) {
            ChapterDownloadPhase.queued || ChapterDownloadPhase.paused => const ChapterDownloadStatus(DownloadState.queued),
            ChapterDownloadPhase.downloading => ChapterDownloadStatus(DownloadState.downloading, progress: item.progress),
            ChapterDownloadPhase.failed => const ChapterDownloadStatus(DownloadState.failed),
          };
        } else if (snapshot.downloaded.contains(id)) {
          result[id] = const ChapterDownloadStatus(DownloadState.downloaded);
        }
      }
      return result;
    }

    Future<void> rescan() async {
      final manga = mangas.byId(mangaId);
      if (manga == null) return;
      await manager.scan(list, manga, sourceName(manga.source));
      if (!controller.isClosed) controller.add(statuses());
    }

    controller = StreamController<Map<int, ChapterDownloadStatus>>(
      onListen: () {
        managerSubscription = manager.changes.listen((_) {
          if (!controller.isClosed) controller.add(statuses());
        });
        chaptersSubscription = chapters.watchChaptersOf(mangaId).listen((updated) {
          list = updated;
          unawaited(rescan());
        });
        unawaited(rescan());
      },
      onCancel: () async {
        await managerSubscription?.cancel();
        await chaptersSubscription?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) =>
      manager.enqueue(chapters, manga, sourceName);

  @override
  void delete(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) {
    for (final chapter in chapters) {
      final id = chapter.id;
      if (id != null && manager.snapshot.itemFor(id) != null) manager.cancel(id);
    }
    unawaited(manager.delete(chapters, manga, sourceName));
  }

  @override
  void cancel(ChapterRecord chapter) {
    final id = chapter.id;
    if (id != null) manager.cancel(id);
  }

  @override
  Future<int?> downloadedPageCount(ChapterRecord chapter, MangaRecord manga) =>
      manager.folderPageCount(chapter, manga, sourceName(manga.source));

  @override
  Future<List<ReaderPage>?> localPages(ChapterRecord chapter, MangaRecord manga) async =>
      manager.localPages(chapter, manga, sourceName(manga.source), cacheDirectory: await cacheDirectory());

  @override
  Future<bool> isDownloaded(ChapterRecord chapter, MangaRecord manga) => manager.isDownloaded(chapter, manga, sourceName(manga.source));
}

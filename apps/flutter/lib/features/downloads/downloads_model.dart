/// What the download manager shows: the downloaded manga on disk, matched to the library (port of `DownloadsModel`).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../data/downloads/chapter_download_logic.dart';
import '../../data/downloads/download_providers.dart';
import '../../data/downloads/download_settings.dart';
import '../../data/downloads/downloaded_library.dart';
import '../../data/settings/settings_providers.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';

enum DownloadsSort {
  size,
  byTitle,
  chapters;

  /// The label shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        size => l10n.downloadsSortSize,
        byTitle => l10n.downloadsSortByTitle,
        chapters => l10n.downloadsSortChapters,
      };

  static DownloadsSort parse(String raw) => values.firstWhere((s) => s.name == raw, orElse: () => size);
}

final downloadsSortProvider = NotifierProvider<DownloadsSortNotifier, DownloadsSort>(DownloadsSortNotifier.new);

class DownloadsSortNotifier extends Notifier<DownloadsSort> {
  @override
  DownloadsSort build() {
    final store = ref.watch(settingsStoreProvider).value;
    return store == null ? DownloadsSort.size : DownloadsSort.parse(store.get(DownloadKeys.downloadsSort));
  }

  Future<void> set(DownloadsSort sort) async {
    state = sort;
    await ref.read(settingsStoreProvider).value?.set(DownloadKeys.downloadsSort, sort.name);
  }
}

List<DownloadedManga> sortedDownloads(List<DownloadedManga> items, DownloadsSort sort) {
  final list = [...items];
  switch (sort) {
    case DownloadsSort.size:
      list.sort((a, b) => b.size.compareTo(a.size));
    case DownloadsSort.byTitle:
      list.sort((a, b) => naturalCompare(a.title, b.title));
    case DownloadsSort.chapters:
      list.sort((a, b) => b.chapters.length.compareTo(a.chapters.length));
  }
  return list;
}

int totalSize(List<DownloadedManga> items) => items.fold(0, (sum, i) => sum + i.size);
int totalChapters(List<DownloadedManga> items) => items.fold(0, (sum, i) => sum + i.chapters.length);

/// Everything on disk, matched to the database. Read again when a download finishes, is deleted, or on refresh.
final downloadedLibraryProvider = FutureProvider.autoDispose<List<DownloadedManga>>((ref) async {
  // A finished download or a deletion changes the set of downloaded ids.
  ref.watch(chapterDownloadQueueProvider.select((s) => s.value?.downloaded.length));
  ref.watch(chapterDownloadQueueProvider.select((s) => s.value?.queue.length));
  // The folders are matched by source name, and a source that has not loaded yet has none: the index is read again
  // once the sources are there (Android 0.23.3: the downloads index waits for sources).
  ref.watch(sourcesProvider.select((s) => s.length));
  final root = await ref.watch(downloadsRootProvider.future);
  final folders = await DownloadedLibrary.scan(root);
  final mangas = ref.read(mangaRepositoryProvider);
  final history = ref.read(historyRepositoryProvider);
  // Library manga first, then recently read and queued ones: downloads can come from anywhere, and the library's copy
  // wins over same-named manga.
  final seen = <int>{};
  final candidates = <MangaCandidate>[];
  final queued = ref.read(chapterDownloadManagerProvider).snapshot.queue.map((i) => i.manga);
  for (final manga in [for (final l in mangas.library()) l.manga, for (final h in history.recentHistory(limit: 500)) h.manga, ...queued]) {
    final id = manga.id;
    if (id == null || !seen.add(id)) continue;
    candidates.add((manga: manga, sourceName: downloadSourceName(ref, manga.source)));
  }
  final first = DownloadedLibrary.match(folders, candidates: candidates, chapters: const {});
  final chapterRepo = ref.read(chapterRepositoryProvider);
  final records = {
    for (final m in first)
      if (m.manga?.id != null) m.manga!.id!: chapterRepo.chaptersOf(m.manga!.id!),
  };
  return DownloadedLibrary.match(folders, candidates: candidates, chapters: records);
});

/// The deletions of the download manager screens.
class DownloadsActions {
  DownloadsActions(this.ref);
  final Ref ref;

  /// Deletes a manga's whole download folder.
  Future<void> deleteManga(DownloadedManga item) async {
    final dir = Directory(item.path);
    if (await dir.exists()) await dir.delete(recursive: true);
    _forget(item.chapters);
    ref.invalidate(downloadedLibraryProvider);
  }

  /// Deletes some chapters; the manga folder goes too once it is empty.
  Future<void> deleteChapters(List<DownloadedChapter> chapters, DownloadedManga item) async {
    for (final chapter in chapters) {
      final path = chapter.path;
      if (chapter.isArchive) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } else {
        final dir = Directory(path);
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    }
    _forget(chapters);
    final remaining = item.chapters.where((c) => !chapters.any((d) => d.id == c.id)).length;
    if (remaining == 0) {
      final dir = Directory(item.path);
      if (await dir.exists()) await dir.delete(recursive: true);
    }
    ref.invalidate(downloadedLibraryProvider);
  }

  /// Tells the download manager, so chapter lists and library badges update.
  void _forget(List<DownloadedChapter> chapters) => ref.read(chapterDownloadManagerProvider).forget([
    for (final c in chapters)
      if (c.record?.id != null) c.record!.id!,
  ]);

  /// Opens the series page's route data for a manga.
  static ({int sourceId, MangaRecord manga})? series(DownloadedManga item) {
    final manga = item.manga;
    return manga == null ? null : (sourceId: manga.source, manga: manga);
  }
}

final downloadsActionsProvider = Provider<DownloadsActions>(DownloadsActions.new);

/// The cover headers of a source.
Map<String, String> coverHeaders(WidgetRef ref, int sourceId) => ref.read(sourceByIdProvider(sourceId))?.headers ?? const {};

String chapterCountText(int count, {L10n? l10n}) => (l10n ?? currentL10n()).downloadsChapterCount(count);

String summaryText(List<DownloadedManga> items, {L10n? l10n}) {
  final s = l10n ?? currentL10n();
  return s.downloadsSummary(chapterCountText(totalChapters(items), l10n: s), items.length);
}

String sizeText(int bytes) => formattedSize(bytes);

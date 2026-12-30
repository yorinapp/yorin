/// The title page's data and actions (iOS `NovelDetailModel`): the novel with its chapters, categories, tracks and
/// annotations as one live snapshot of the database, and the transient state around it (refreshing, a failure,
/// downloads, what a book's contents look like).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../domain/novels/novel_contents.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/novel_page_state.dart';
import '../../../domain/novels/pdf_reading.dart';
import '../../../domain/novels/epub.dart' show EpubTocEntry;
import '../browse/novel_hub.dart';
import '../novel_hooks.dart';
import 'novel_downloads.dart';
import 'novel_refresher.dart';

/// Everything the database says about one novel.
class NovelSnapshot {
  const NovelSnapshot({
    required this.novel,
    required this.chapters,
    required this.categories,
    required this.categoryIds,
    required this.tracks,
    required this.bookmarkNotes,
    required this.highlights,
  });

  final NovelRecord novel;
  final List<NovelChapterRecord> chapters;
  final List<NovelCategoryRecord> categories;
  final Set<int> categoryIds;
  final List<NovelTrackRecord> tracks;

  /// Bookmarks with a place in a chapter (annotations); chapters bookmarked as a whole are in [chapters].
  final int bookmarkNotes;
  final int highlights;

  int get bookmarkCount => bookmarkNotes + chapters.where((c) => c.bookmark).length;

  DateTime? get lastReadDate {
    final latest = chapters.fold<int>(0, (a, c) => c.lastRead > a ? c.lastRead : a);
    return latest > 0 ? DateTime.fromMillisecondsSinceEpoch(latest) : null;
  }

  bool get finished => chapters.isNotEmpty && chapters.every((c) => c.read);
}

const _snapshotTables = {
  'novel', 'novel_chapter', 'novel_categories', 'novel_category', 'novel_track', 'novel_annotation', 'novel_history',
};

final novelSnapshotProvider = StreamProvider.autoDispose.family<NovelSnapshot?, int>((ref, novelId) {
  final db = ref.watch(databaseProvider);
  final repository = ref.watch(novelRepositoryProvider);
  return db.watch(_snapshotTables, () {
    final novel = repository.byId(novelId);
    if (novel == null) return null;
    var bookmarks = 0;
    var highlights = 0;
    db.read((raw) {
      for (final r in raw.select('SELECT kind, COUNT(*) AS c FROM novel_annotation WHERE novel_id = ? GROUP BY kind', [novelId])) {
        final count = (r['c']! as num).toInt();
        if ((r['kind'] as num?)?.toInt() == 1) {
          highlights += count;
        } else {
          bookmarks += count;
        }
      }
    });
    return NovelSnapshot(
      novel: novel,
      chapters: repository.chaptersOf(novelId),
      categories: repository.categories(),
      categoryIds: repository.categoryIdsOf(novelId).toSet(),
      tracks: repository.tracksOf(novelId),
      bookmarkNotes: bookmarks,
      highlights: highlights,
    );
  });
});

/// What the page offers (`NovelPageState`): decided by the entry's file and chapters, never by its kind tag or its
/// source.
NovelPageState novelPageStateOf(
  NovelRecord novel,
  List<NovelChapterRecord> chapters, {
  required NovelPlatform platform,
  required bool bookFiles,
  required bool fileMissing,
}) =>
    NovelPageState.of(NovelPageInput(
      url: NovelPageState.entryUrl(url: novel.url, filePath: novel.filePath, fileSha256: novel.fileSha256),
      fileFormat: platform.fileFormat(novel, firstChapterUrl: chapters.firstOrNull?.url),
      hasBookFiles: bookFiles,
      chapterCount: chapters.length,
      fileMissing: fileMissing,
    ));

/// The transient state of the page.
class NovelPageData {
  const NovelPageData({
    this.loading = true,
    this.refreshing = false,
    this.failure,
    this.downloading = const {},
    this.actionError,
    this.actionCheck,
    this.offersBookFiles = false,
    this.fileMissing = false,
    this.bookTree = const [],
    this.outline = const [],
    this.pdfSavedPage,
  });

  final bool loading;
  final bool refreshing;
  final NovelLoadFailure? failure;
  final Set<int> downloading;

  /// A failed download, and the browser check behind it (for "Pass the check").
  final String? actionError;
  final Uri? actionCheck;

  /// The plugin has `getBookFiles` ("Download book" is offered).
  final bool offersBookFiles;
  final bool fileMissing;

  /// An EPUB's table of contents as a tree over the spine chapters, with read states and word counts.
  final List<NovelContentsNode> bookTree;

  /// A PDF's outline, and the page it was saved at (null before the first read).
  final List<PdfOutlineEntry> outline;
  final int? pdfSavedPage;

  /// Words per chapter id, from the book's tree.
  Map<int, int> get words {
    final out = <int, int>{};
    void walk(List<NovelContentsNode> nodes) {
      for (final n in nodes) {
        if (n.chapterId != null) out[n.chapterId!] = n.words;
        walk(n.children);
      }
    }

    walk(bookTree);
    return out;
  }

  NovelPageData copyWith({
    bool? loading,
    bool? refreshing,
    NovelLoadFailure? failure,
    bool clearFailure = false,
    Set<int>? downloading,
    String? actionError,
    Uri? actionCheck,
    bool clearAction = false,
    bool? offersBookFiles,
    bool? fileMissing,
    List<NovelContentsNode>? bookTree,
    List<PdfOutlineEntry>? outline,
    int? pdfSavedPage,
  }) =>
      NovelPageData(
        loading: loading ?? this.loading,
        refreshing: refreshing ?? this.refreshing,
        failure: clearFailure ? null : (failure ?? this.failure),
        downloading: downloading ?? this.downloading,
        actionError: clearAction ? null : (actionError ?? this.actionError),
        actionCheck: clearAction ? null : (actionCheck ?? this.actionCheck),
        offersBookFiles: offersBookFiles ?? this.offersBookFiles,
        fileMissing: fileMissing ?? this.fileMissing,
        bookTree: bookTree ?? this.bookTree,
        outline: outline ?? this.outline,
        pdfSavedPage: pdfSavedPage ?? this.pdfSavedPage,
      );
}

class NovelPageNotifier extends Notifier<NovelPageData> {
  NovelPageNotifier(this.novelId);
  final int novelId;

  NovelSnapshot? get _snap => ref.read(novelSnapshotProvider(novelId)).value;
  bool get _alive => ref.mounted;

  @override
  NovelPageData build() => const NovelPageData();

  bool isLocal(NovelSnapshot snap) => ref.read(novelHubProvider).isFileBook(snap.novel, firstChapterUrl: snap.chapters.firstOrNull?.url);

  /// Reads the database; a plugin novel that was never fetched is fetched now.
  Future<void> load() async {
    final snap = await ref.read(novelSnapshotProvider(novelId).future);
    if (!_alive) return;
    if (snap == null) {
      state = state.copyWith(loading: false);
      return;
    }
    await loadBook(snap);
    if (!_alive) return;
    state = state.copyWith(loading: false);
    final fresh = _snap ?? snap;
    if (!isLocal(fresh) && (!fresh.novel.initialized || fresh.chapters.isEmpty)) await refresh();
    await _checkBookFiles();
  }

  Future<void> _checkBookFiles() async {
    final snap = _snap;
    if (snap == null || isLocal(snap) || snap.novel.sourceId == NovelIds.trackerSourceId) return;
    final offers = await ref.read(novelHubProvider).offersBookFiles(snap.novel.sourceId);
    if (_alive) state = state.copyWith(offersBookFiles: offers);
  }

  /// A book: whether its file is there, the EPUB's contents (words counted by the Books part) or the PDF's outline.
  Future<void> loadBook(NovelSnapshot snap) async {
    final platform = ref.read(novelPlatformProvider);
    final novel = snap.novel;
    if (!isLocal(snap)) return;
    final missing = await platform.fileMissing(novel);
    final pageState = novelPageStateOf(novel, snap.chapters, platform: platform, bookFiles: false, fileMissing: missing);
    if (!_alive) return;
    state = state.copyWith(fileMissing: missing);
    if (pageState.contents == NovelContentsKind.outline) {
      final outline = await platform.pdfOutline(novel);
      if (!_alive) return;
      final first = snap.chapters.firstOrNull;
      final saved = first == null || first.read || first.locator == null ? null : PdfReading.pageFromLocator(first.locator, total: 1 << 30);
      state = state.copyWith(outline: outline, pdfSavedPage: saved);
    } else if (pageState.contents == NovelContentsKind.toc) {
      final tree = await platform.bookContents(novel, snap.chapters) ?? _spineTree(snap.chapters);
      if (_alive) state = state.copyWith(bookTree: tree);
    }
  }

  List<NovelContentsNode> _spineTree(List<NovelChapterRecord> chapters) => NovelContents.build(const <EpubTocEntry>[], [
        for (final (i, c) in chapters.indexed)
          if (c.id != null)
            NovelChapterRef(id: c.id!, url: c.url, read: c.read, progress: c.progress, number: i + 1, words: 0),
      ]);

  /// parseNovel (and parsePage for paged plugins), merged into the stored novel and its chapters.
  Future<void> refresh() async {
    final snap = _snap;
    if (snap == null || isLocal(snap) || state.refreshing) return;
    state = state.copyWith(refreshing: true, clearFailure: true);
    final site = ref.read(novelHubProvider).effectiveSite(snap.novel.sourceId, known: [snap.novel.url]);
    try {
      await refreshNovel(ref, snap.novel);
      if (_alive) state = state.copyWith(refreshing: false);
    } catch (error) {
      if (_alive) state = state.copyWith(refreshing: false, failure: NovelLoadFailure.from(error, site: site));
    }
  }

  // Library and categories

  void setFavorite(bool favorite) => ref.read(novelRepositoryProvider).setFavorite(novelId, favorite);

  void toggleCategory(NovelCategoryRecord category) {
    final snap = _snap;
    final id = category.id;
    if (snap == null || id == null) return;
    final ids = {...snap.categoryIds};
    ids.contains(id) ? ids.remove(id) : ids.add(id);
    final repository = ref.read(novelRepositoryProvider);
    repository.setCategories(novelId, ids.toList());
    if (!snap.novel.favorite) repository.setFavorite(novelId, true, categories: ids.toList());
  }

  void createCategory(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final category = ref.read(novelRepositoryProvider).createCategory(trimmed);
    toggleCategory(category);
  }

  void setKind(NovelKind kind) {
    final snap = _snap;
    if (snap == null) return;
    ref.read(novelRepositoryProvider).save(snap.novel.copyWith(kind: kind));
  }

  // Chapters

  Future<void> setRead(List<int> ids, bool read) async {
    final snap = _snap;
    ref.read(novelRepositoryProvider).setRead(ids, read);
    if (read && snap != null) {
      final numbers = [for (final c in snap.chapters) if (ids.contains(c.id)) c.number];
      await ref.read(novelPlatformProvider).chaptersRead(novelId, numbers);
    }
  }

  void setBookmark(List<int> ids, bool bookmark) => ref.read(novelRepositoryProvider).setBookmark(ids, bookmark);

  Future<void> download(List<NovelChapterRecord> targets) async {
    final snap = _snap;
    if (snap == null || isLocal(snap)) return;
    final downloads = await ref.read(novelDownloadsProvider.future);
    for (final chapter in targets) {
      final id = chapter.id;
      if (id == null || chapter.downloaded || state.downloading.contains(id)) continue;
      state = state.copyWith(downloading: {...state.downloading, id});
      try {
        await downloads.download(snap.novel, chapter);
      } catch (error) {
        if (!_alive) return;
        final check = NovelLoadFailure.from(error, site: ref.read(novelHubProvider).effectiveSite(snap.novel.sourceId, known: [snap.novel.url])).challenge;
        state = state.copyWith(
          actionError: '${chapter.name}: $error',
          actionCheck: check,
          downloading: {...state.downloading}..remove(id),
        );
        return;
      }
      if (!_alive) return;
      state = state.copyWith(downloading: {...state.downloading}..remove(id));
    }
  }

  Future<void> removeDownloads(List<NovelChapterRecord> targets) async {
    final downloads = await ref.read(novelDownloadsProvider.future);
    for (final chapter in targets) {
      final id = chapter.id;
      if (id == null || !chapter.downloaded) continue;
      await downloads.remove(novelId, id);
    }
  }

  void dismissAction() => state = state.copyWith(clearAction: true);
}

final novelPageProvider = NotifierProvider.autoDispose.family<NovelPageNotifier, NovelPageData, int>(NovelPageNotifier.new);

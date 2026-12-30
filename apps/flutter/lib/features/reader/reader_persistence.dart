/// What the reader writes to the database (iOS `ReaderModel.saveProgress`, `writeProgress`, `finishReading`): the
/// page reached per chapter, "read" at the last page, the history row with the time spent, and the series' own
/// reader flags. Synchronous over the repositories; the notifier decides when to call.
library;

import '../../data/db/records.dart';
import '../../data/db/repositories/chapter_repository.dart';
import '../../data/db/repositories/history_repository.dart';
import '../../data/db/repositories/manga_repository.dart';
import '../../data/db/yorin_database.dart';
import '../../domain/manga.dart';

/// Where a chapter resumes.
class ResumePoint {
  const ResumePoint({this.page = 0, this.read = false, this.chapterId});
  final int page;
  final bool read;
  final int? chapterId;
}

class ReaderPersistence {
  ReaderPersistence({required this.db, required this.manga, required this.incognito})
      : _chapters = ChapterRepository(db),
        _history = HistoryRepository(db),
        _mangas = MangaRepository(db);

  final YorinDatabase db;
  MangaRecord manga;

  /// Incognito reading saves progress but leaves no history row and no finish log (iOS `finishedAt: nil`).
  final bool incognito;

  final ChapterRepository _chapters;
  final HistoryRepository _history;
  final MangaRepository _mangas;
  Map<String, ChapterRecord> _byUrl = {};

  int get mangaId => manga.id!;

  /// The stored chapters of the manga, by chapter URL.
  Map<String, ChapterRecord> refresh() => _byUrl = {for (final c in _chapters.chaptersOf(mangaId)) c.url: c};

  ChapterRecord? chapterFor(SourceChapter chapter) => (_byUrl[chapter.url] ?? refresh()[chapter.url]);

  /// A read chapter opens on its first page; an unfinished one on the page it stopped at.
  ResumePoint resumeFor(SourceChapter chapter) {
    final stored = chapterFor(chapter);
    if (stored == null) return const ResumePoint();
    return ResumePoint(page: stored.read ? 0 : stored.lastPageRead, read: stored.read, chapterId: stored.id);
  }

  /// Saves the page reached; the last page marks the chapter read. Returns whether it was newly finished.
  bool writeProgress(SourceChapter chapter, {required int page, required int pageCount}) {
    final stored = chapterFor(chapter);
    final id = stored?.id;
    if (id == null || pageCount <= 0) return false;
    final last = pageCount - 1;
    final finished = _chapters.setProgress(
      id,
      lastPageRead: page,
      pagesLeft: (last - page).clamp(0, pageCount),
      read: page >= last,
      finishedAt: incognito ? null : nowMillis(),
    );
    if (page >= last) _byUrl[chapter.url] = _chapters.byId(id) ?? stored!;
    return finished;
  }

  /// The history row for a chapter just left, with the time spent on it. Not in incognito.
  void recordRead(SourceChapter chapter, {required Duration spent}) {
    if (incognito) return;
    final id = chapterFor(chapter)?.id;
    if (id == null) return;
    _history.recordRead(id, timeRead: spent.inMilliseconds);
  }

  bool isBookmarked(SourceChapter chapter) => chapterFor(chapter)?.bookmark ?? false;

  /// Bookmarks or un-bookmarks the chapter (iOS `setBookmark`); false when it is not stored.
  bool setBookmarked(SourceChapter chapter, bool bookmark) {
    final id = chapterFor(chapter)?.id;
    if (id == null) return false;
    _chapters.setBookmark([id], bookmark);
    refresh();
    return true;
  }

  /// Stores the series' own reader flags (`viewer`), keeping every other column.
  void setViewerFlags(int flags) {
    final stored = _mangas.byId(mangaId);
    if (stored == null) return;
    manga = _mangas.save(stored.copyWith(viewerFlags: flags));
  }
}

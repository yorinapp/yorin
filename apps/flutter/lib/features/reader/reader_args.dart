import '../../domain/manga.dart';

/// What the reader opens: a title's chapters in the source's order (newest first, as sources list them) and the
/// one to start with. The next chapter to read is the one before it in [chapters].
///
/// [chapters] holds the chapters the series shows: the ones of scanlators the reader hid are left out by the
/// caller, so next and previous skip them (iOS `ScanlatorFilter.visible(keeping:)`).
class ReaderArgs {
  const ReaderArgs({
    required this.sourceId,
    required this.manga,
    required this.chapters,
    required this.chapterIndex,
    this.mangaId,
    this.startPage,
  }) : assert(chapterIndex >= 0 && chapterIndex < chapters.length);

  final int sourceId;
  final SourceManga manga;
  final List<SourceChapter> chapters;
  final int chapterIndex;

  /// The manga's row id when the caller has it; otherwise the reader looks the manga up by source and URL.
  final int? mangaId;

  /// A page to open on instead of where the chapter was left (a page bookmark, another device's hand-off).
  final int? startPage;
}

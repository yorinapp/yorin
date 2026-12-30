/// The chapter list rules of iOS `ChapterList`: the chapters the list shows, the chapter "Start reading" opens and
/// the row title. The flag bits and the scanlator filter are the data layer's `ChapterFlags` and `ScanlatorFilter`.
library;

import '../../data/db/records.dart';
import '../../l10n/l10n.dart';

abstract final class ChapterList {
  /// The chapters to show, filtered by unread and bookmarked and sorted by [flags]. Each key sorts newest first when
  /// descending. As iOS `ChapterList.displayed`, a downloaded filter (restored from an Android backup) is ignored:
  /// nothing on this page sets or clears it.
  static List<ChapterRecord> displayed(List<ChapterRecord> chapters, ChapterFlags flags) {
    final filtered = chapters.where((chapter) {
      switch (flags.unreadFilter) {
        case TriFilter.only when chapter.read:
        case TriFilter.exclude when !chapter.read:
          return false;
        default:
      }
      switch (flags.bookmarkedFilter) {
        case TriFilter.only when !chapter.bookmark:
        case TriFilter.exclude when chapter.bookmark:
          return false;
        default:
      }
      return true;
    }).toList();
    final int Function(ChapterRecord, ChapterRecord) newestFirst = switch (flags.sorting) {
      ChapterSorting.source => (a, b) => a.sourceOrder.compareTo(b.sourceOrder),
      ChapterSorting.number => (a, b) => b.chapterNumber.compareTo(a.chapterNumber),
      ChapterSorting.uploadDate => (a, b) => b.dateUpload.compareTo(a.dateUpload),
    };
    // A stable sort, so chapters equal on the key keep source order.
    filtered.sort(newestFirst);
    return flags.sortDescending ? filtered : filtered.reversed.toList();
  }

  /// The chapter "Start reading" / "Continue reading" opens: the oldest unread chapter in source order, or null when
  /// everything is read.
  static ChapterRecord? nextToRead(List<ChapterRecord> chapters) {
    final sorted = [...chapters]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
    for (final chapter in sorted) {
      if (!chapter.read) return chapter;
    }
    return null;
  }

  /// Whether the button says "Continue" (something was read or started) rather than "Start".
  static bool hasStarted(List<ChapterRecord> chapters) => chapters.any((c) => c.read || c.lastPageRead > 0);

  /// The title a row shows: the name, or "Chapter N" when the manga displays numbers.
  static String title(ChapterRecord chapter, ChapterFlags flags, {L10n? l10n}) {
    if (!flags.displayNumber || !chapter.isRecognizedNumber) return chapter.name;
    final n = chapter.chapterNumber;
    return (l10n ?? currentL10n()).detailsChapterNumber(n == n.roundToDouble() ? n.toInt().toString() : n.toString());
  }

  /// "3 pages left" or "Page 4" on an unfinished, started chapter (iOS `ChapterRow.progress`).
  static String? progress(ChapterRecord chapter, {L10n? l10n}) {
    if (chapter.read || chapter.lastPageRead <= 0) return null;
    final s = l10n ?? currentL10n();
    final left = chapter.pagesLeft;
    if (left > 0) return s.detailsPagesLeft(left);
    return s.detailsChapterPage(chapter.lastPageRead + 1);
  }
}

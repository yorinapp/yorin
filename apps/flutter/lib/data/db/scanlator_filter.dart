/// Scanlators hidden per series, ported from iOS `ScanlatorFilter.swift` (J2K's `filtered_scanlators`, Mihon's
/// `excluded_scanlators`): their chapters leave the chapter list, the start/continue button, the reader's next and
/// previous chapter and the library's unread counts. Chapters without a scanlator are never hidden. No Flutter imports.
library;

import 'records.dart';

abstract final class ScanlatorFilter {
  /// The stored form, `[a][b]` as in J2K, sorted so equal sets store equally; null when empty.
  static String? encode(Iterable<String> scanlators) {
    final names = scanlators.where((s) => s.isNotEmpty).toSet().toList()..sort();
    if (names.isEmpty) return null;
    return names.map((n) => '[$n]').join();
  }

  /// The set a stored value holds. A value without brackets is one scanlator.
  static Set<String> decode(String? stored) {
    if (stored == null || stored.isEmpty) return {};
    if (!stored.startsWith('[') || !stored.endsWith(']') || stored.length < 2) return {stored};
    final inner = stored.substring(1, stored.length - 1);
    return inner.split('][').where((s) => s.isNotEmpty).toSet();
  }

  /// The scanlator a chapter is filtered by, or null when it names none.
  static String? scanlatorOf(ChapterRecord chapter) {
    final name = chapter.scanlator;
    if (name == null || name.trim().isEmpty) return null;
    return name;
  }

  static bool isExcluded(ChapterRecord chapter, Set<String> excluded) {
    if (excluded.isEmpty) return false;
    final name = scanlatorOf(chapter);
    return name != null && excluded.contains(name);
  }

  /// The chapters left once the excluded scanlators' are taken out.
  static List<ChapterRecord> visible(List<ChapterRecord> chapters, Set<String> excluded) =>
      excluded.isEmpty ? chapters : chapters.where((c) => !isExcluded(c, excluded)).toList();

  /// The chapters a manga shows, its excluded scanlators taken out. [keeping] stays even when excluded: the chapter
  /// being read or just finished, which next and previous count from.
  static List<ChapterRecord> visibleFor(List<ChapterRecord> chapters, MangaRecord? manga, {int? keeping}) {
    final excluded = manga?.excludedScanlators ?? const <String>{};
    if (excluded.isEmpty) return chapters;
    return chapters.where((c) => c.id == keeping || !isExcluded(c, excluded)).toList();
  }

  /// Every scanlator in the chapters, alphabetically (case-insensitive), for the filter's checkboxes.
  static List<String> scanlatorsIn(List<ChapterRecord> chapters) {
    final names = {for (final c in chapters) ?scanlatorOf(c)}.toList();
    names.sort((a, b) {
      final c = a.toLowerCase().compareTo(b.toLowerCase());
      return c != 0 ? c : a.compareTo(b);
    });
    return names;
  }

  /// An SQL condition true when chapter alias [chapter] is not hidden by manga alias [manga].
  static String visibleSql(String chapter, String manga) =>
      "COALESCE(instr($manga.filtered_scanlators, '[' || $chapter.scanlator || ']'), 0) = 0";
}

extension MangaExcludedScanlators on MangaRecord {
  /// The scanlators hidden from this manga's chapters.
  Set<String> get excludedScanlators => ScanlatorFilter.decode(filteredScanlators);
}

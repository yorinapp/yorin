/// The rows of a title page's Contents (iOS `NovelContentsRows`) and the pure rules the page runs on (iOS
/// `NovelContinue`, `NovelDetailModel` maths): which chapter Continue opens, progress and time left. No Flutter
/// imports except the row widget at the end.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../data/db/novel_records.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/novel_contents.dart';
import '../../../domain/novels/novel_reading.dart';
import '../../../domain/novels/pdf_reading.dart';
import '../library/novel_components.dart';
import '../../../l10n/l10n.dart';

/// The chapter "Continue" opens: the one in progress, else the next after the last read, else the first unread.
abstract final class NovelContinue {
  static NovelChapterRecord? chapter(List<NovelChapterRecord> chapters) {
    int? lastReadIndex;
    for (final (index, chapter) in chapters.indexed) {
      if (chapter.lastRead > 0 && (lastReadIndex == null || chapters[lastReadIndex].lastRead < chapter.lastRead)) {
        lastReadIndex = index;
      }
    }
    if (lastReadIndex != null) {
      final lastRead = chapters[lastReadIndex];
      if (!lastRead.read) return lastRead;
      return lastReadIndex + 1 < chapters.length ? chapters[lastReadIndex + 1] : lastRead;
    }
    return chapters.where((c) => !c.read).firstOrNull ?? chapters.firstOrNull;
  }

  static bool hasStarted(List<NovelChapterRecord> chapters) => chapters.any((c) => c.read || c.progress > 0);

  static Map<int, NovelChapterRecord> byId(List<NovelChapterRecord> chapters) => {
        for (final c in chapters)
          if (c.id != null) c.id!: c,
      };
}

/// Progress and time left over a chapter list; [words] is the counted words per chapter id (a book) or empty.
abstract final class NovelPageMath {
  /// Words known for every chapter: the total, else null.
  static int? totalWords(List<NovelChapterRecord> chapters, Map<int, int> words, {required bool isBook}) {
    if (!isBook || chapters.isEmpty || words.length < chapters.length) return null;
    return words.values.fold<int>(0, (a, b) => a + b);
  }

  /// 0..1 over the chapter list: read chapters plus the in-progress ones, weighted by words when they are known.
  static double progress(List<NovelChapterRecord> chapters, {int? totalWords, Map<int, int> words = const {}}) {
    if (chapters.isEmpty) return 0;
    if (totalWords != null && totalWords > 0) {
      var done = 0.0;
      for (final c in chapters) {
        done += (words[c.id] ?? 0) * (c.read ? 1.0 : c.progress);
      }
      return (done / totalWords).clamp(0.0, 1.0);
    }
    final value = chapters.fold<double>(0, (sum, c) => sum + (c.read ? 1.0 : c.progress));
    return (value / chapters.length).clamp(0.0, 1.0);
  }

  /// Estimated minutes of the whole book or of what is left in it, when the words are known.
  static double? minutes(List<NovelChapterRecord> chapters, Map<int, int> words, {required bool total, required bool isBook, required double wordsPerMinute}) {
    if (totalWords(chapters, words, isBook: isBook) == null) return null;
    var left = 0.0;
    for (final c in chapters) {
      final count = (words[c.id] ?? 0).toDouble();
      left += total ? count : count * (c.read ? 0 : 1 - c.progress);
    }
    return NovelReadingMath.minutes(left, wordsPerMinute: wordsPerMinute);
  }

  /// The date of a plugin's `releaseTime` (ISO 8601, date only or with time) in milliseconds, 0 when unknown.
  static int milliseconds(String? text) {
    if (text == null || text.isEmpty) return 0;
    final parsed = DateTime.tryParse(text) ?? (text.length >= 10 ? DateTime.tryParse(text.substring(0, 10)) : null);
    return parsed?.millisecondsSinceEpoch ?? 0;
  }
}

/// One line of a Contents list: a chapter or a heading (a volume, or a book's part), at a depth.
class NovelContentsRow {
  const NovelContentsRow({
    required this.id,
    required this.title,
    this.depth = 0,
    this.chapterId,
    this.number,
    this.trailing,
    this.readState = NovelReadState.unread,
    this.progress = 0,
    this.foldable = false,
    this.folded = false,
    this.summary,
    this.downloaded = false,
    this.bookmark = false,
    this.page,
  });

  final String id;
  final String title;
  final int depth;
  final int? chapterId;

  /// A web novel's chapter number, shown in front of the title.
  final String? number;

  /// Estimated minutes for a book's entry; the upload date for a web novel's.
  final String? trailing;
  final NovelReadState readState;
  final double progress;

  /// A heading that can be folded.
  final bool foldable;
  final bool folded;
  final String? summary;
  final bool downloaded;
  final bool bookmark;

  /// A PDF outline entry's 0-based page.
  final int? page;
}

enum NovelChapterFilter { all, unread, downloaded }

abstract final class NovelContentsRows {
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String dateText(int millis) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${_months[d.month - 1]} ${d.day}, ${d.year}';
  }

  /// A PDF's outline as rows: the title, the page on the right, the entry holding the saved page marked.
  static List<NovelContentsRow> outline(List<PdfOutlineEntry> entries, {required String query, int? currentPage}) {
    final current = currentPage == null ? null : PdfReading.currentEntry(entries, page: currentPage)?.id;
    return [
      for (final entry in PdfReading.filter(entries, query))
        NovelContentsRow(
          id: entry.id,
          title: entry.title,
          depth: entry.depth,
          trailing: 'p. ${entry.page + 1}',
          readState: entry.id == current ? NovelReadState.current : NovelReadState.unread,
          page: entry.page,
        ),
    ];
  }

  /// A book's rows: the table of contents flattened, headings folded away when in [folded], entries that match
  /// [query] (and the headings above them) only.
  static List<NovelContentsRow> book(
    List<NovelContentsNode> tree, {
    required Set<String> folded,
    required String query,
    required double wordsPerMinute,
  }) {
    final searching = query.trim().isNotEmpty;
    final nodes = NovelContents.filter(tree, query);
    final rows = <NovelContentsRow>[];
    void walk(List<NovelContentsNode> list, int depth) {
      for (final node in list) {
        final minutes = NovelContents.minutes(node.words, wordsPerMinute);
        final isFolded = !searching && folded.contains(node.id);
        rows.add(NovelContentsRow(
          id: node.id,
          title: node.title,
          depth: depth,
          chapterId: node.chapterId,
          trailing: minutes == null ? null : NovelContents.minutesLabel(minutes),
          readState: node.readState,
          progress: node.progress,
          foldable: node.children.isNotEmpty,
          folded: isFolded,
        ));
        if (!isFolded) walk(node.children, depth + 1);
      }
    }

    walk(nodes, 0);
    return rows;
  }

  static String numberText(double number) => number == number.roundToDouble() ? '${number.toInt()}' : '$number';

  /// A web novel's rows: volumes as headings (when any chapter has one) over their chapters.
  static List<NovelContentsRow> web(
    List<NovelChapterRecord> chapters, {
    required Set<double> folded,
    required String query,
    required bool newestFirst,
    required NovelChapterFilter filter,
  }) {
    var list = chapters;
    final text = query.trim();
    if (text.isNotEmpty) list = [for (final c in list) if (c.name.toLowerCase().contains(text.toLowerCase())) c];
    list = switch (filter) {
      NovelChapterFilter.all => list,
      NovelChapterFilter.unread => [for (final c in list) if (!c.read) c],
      NovelChapterFilter.downloaded => [for (final c in list) if (c.downloaded) c],
    };
    NovelContentsRow chapterRow(NovelChapterRecord c, int depth) => NovelContentsRow(
          id: 'c${c.id ?? -1}',
          title: c.name,
          depth: depth,
          chapterId: c.id,
          number: c.number >= 0 ? numberText(c.number) : null,
          trailing: c.dateUpload > 0 ? dateText(c.dateUpload) : null,
          readState: c.read ? NovelReadState.read : (c.progress > 0 ? NovelReadState.current : NovelReadState.unread),
          progress: c.progress,
          downloaded: c.downloaded,
          bookmark: c.bookmark,
        );
    final groups = NovelChapterGrouping.groups<NovelChapterRecord>(list, (c) => c.volume);
    final showHeaders = groups.length > 1 || (groups.isNotEmpty && groups.first.volume != null);
    final rows = <NovelContentsRow>[];
    for (final group in newestFirst ? groups.reversed.toList() : groups) {
      final key = group.volume ?? -1;
      final items = newestFirst ? group.items.reversed.toList() : group.items;
      final isFolded = showHeaders && folded.contains(key) && text.isEmpty;
      if (showHeaders) {
        final allRead = items.every((c) => c.read);
        rows.add(NovelContentsRow(
          id: 'v${_keyText(key)}',
          title: group.title,
          readState: allRead ? NovelReadState.read : (items.any((c) => c.progress > 0 || c.read) ? NovelReadState.current : NovelReadState.unread),
          foldable: true,
          folded: isFolded,
          summary: '${items.length} ${items.length == 1 ? 'chapter' : 'chapters'}${allRead ? ' · read' : ''}',
        ));
      }
      if (!isFolded) rows.addAll([for (final c in items) chapterRow(c, showHeaders ? 1 : 0)]);
    }
    return rows;
  }

  static String _keyText(double key) => key == key.roundToDouble() ? '${key.toInt()}' : '$key';

  /// The volume a heading row stands for, null for any other row.
  static double? volumeKey(NovelContentsRow row) => row.id.startsWith('v') ? double.tryParse(row.id.substring(1)) : null;
}

/// A row of Contents on the title page and in the reader's sheet: read state, title, minutes or date, the current
/// chapter marked with an accent bar. A heading folds and unfolds.
class NovelContentsRowView extends StatelessWidget {
  const NovelContentsRowView({super.key, required this.row, this.isCurrent = false, this.onFold});
  final NovelContentsRow row;
  final bool isCurrent;
  final VoidCallback? onFold;

  String _semantics(L10n l10n) {
    final parts = [row.number == null ? row.title : '${row.number}, ${row.title}'];
    switch (row.readState) {
      case NovelReadState.read:
        parts.add(l10n.novelsRowRead);
      case NovelReadState.current:
        final percent = NovelReadingMath.percentLabel(row.progress);
        parts.add(percent == null ? l10n.novelsRowInProgress : l10n.novelsRowPercent(percent.substring(0, percent.length - 1)));
      case NovelReadState.unread:
        break;
    }
    if (isCurrent) parts.add(l10n.novelsRowCurrent);
    if (row.trailing != null) parts.add(row.trailing!);
    if (row.summary != null) parts.add(row.summary!);
    if (row.bookmark) parts.add(l10n.novelsRowBookmarked);
    if (row.downloaded) parts.add(l10n.novelsRowDownloaded);
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final heading = row.chapterId == null && row.page == null;
    final percent = row.readState == NovelReadState.current ? NovelReadingMath.percentLabel(row.progress) : null;
    return Semantics(
      label: _semantics(context.l10n),
      selected: isCurrent,
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.only(left: row.depth * 16.0, right: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              const SizedBox(width: 16),
              Container(width: 3, height: 26, decoration: BoxDecoration(color: isCurrent ? context.novelsAccent : null, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 10),
              if (row.foldable)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onFold,
                  child: SizedBox(
                    width: 28,
                    height: 44,
                    child: Icon(row.folded ? CupertinoIcons.chevron_right : CupertinoIcons.chevron_down, size: 12, color: palette.onSurface),
                  ),
                )
              else
                SizedBox(
                  width: 28,
                  child: switch (row.readState) {
                    NovelReadState.read => Icon(CupertinoIcons.checkmark, size: 12, color: context.novelsMuted),
                    NovelReadState.current => Center(child: Container(width: 9, height: 9, decoration: BoxDecoration(color: context.novelsAccent, shape: BoxShape.circle))),
                    NovelReadState.unread => null,
                  },
                ),
              const SizedBox(width: 10),
              if (row.number != null) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 26),
                  child: Text(row.number!, textAlign: TextAlign.end, style: IosType.footnote.tabular.copyWith(color: context.novelsMuted)),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: (heading ? IosType.subheadline.bold : IosType.body)
                          .copyWith(color: row.readState == NovelReadState.read && !heading ? palette.secondaryText : palette.onSurface),
                    ),
                    if (row.summary != null) Text(row.summary!, style: IosType.caption.copyWith(color: context.novelsMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (row.bookmark) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(CupertinoIcons.bookmark_fill, size: 12, color: Color(0xFFFF9500))),
              if (row.downloaded) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(CupertinoIcons.arrow_down_circle_fill, size: 12, color: context.novelsMuted)),
              if (percent != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(percent, style: IosType.footnote.semibold.tabular.copyWith(color: context.novelsAccentText)),
                ),
              if (row.trailing != null) Text(row.trailing!, style: IosType.footnote.tabular.copyWith(color: context.novelsMuted)),
            ],
          ),
        ),
      ),
    );
  }
}

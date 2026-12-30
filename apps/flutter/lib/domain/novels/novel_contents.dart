/// A book's contents for the title page and the reader's contents sheet: the EPUB's own table of contents mapped to
/// the spine chapter rows, with a read state and a word count per entry. Port of
/// `crates/yorin-novel/src/contents.rs` (desktop reference); the rules are the same on every platform.
library;

import 'epub.dart';
import 'text_fold.dart';
import '../../l10n/l10n.dart';

enum NovelReadState { read, current, unread }

/// What the tree needs from a spine chapter row.
class NovelChapterRef {
  const NovelChapterRef({
    required this.id,
    required this.url,
    required this.read,
    required this.progress,
    required this.number,
    required this.words,
  });

  final int id;

  /// The EPUB zip path of the spine item (the row's url).
  final String url;
  final bool read;
  final double progress;

  /// 1-based place in the spine, for the "Section n" fallback.
  final int number;

  /// Words in the item (0 when unknown).
  final int words;
}

class NovelContentsNode {
  const NovelContentsNode({
    required this.id,
    required this.title,
    required this.chapterId,
    required this.href,
    required this.level,
    required this.words,
    required this.readState,
    required this.progress,
    required this.children,
  });

  /// Stable within one tree (`0`, `0.1`, ...).
  final String id;
  final String title;

  /// The spine chapter the entry opens; null for a heading without a page or a page outside the spine.
  final int? chapterId;
  final String href;
  final int level;
  final int words;
  final NovelReadState readState;

  /// 0..1 inside the chapter.
  final double progress;
  final List<NovelContentsNode> children;

  NovelContentsNode withChildren(List<NovelContentsNode> kids) => NovelContentsNode(
        id: id,
        title: title,
        chapterId: chapterId,
        href: href,
        level: level,
        words: words,
        readState: readState,
        progress: progress,
        children: kids,
      );
}

abstract final class NovelContents {
  /// Levels deeper than this fold into their parent.
  static const maxLevel = 3;

  static NovelReadState _state(NovelChapterRef c) =>
      c.read ? NovelReadState.read : (c.progress > 0 ? NovelReadState.current : NovelReadState.unread);

  static double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  /// The tree for a TOC. A file that several entries point at counts its words once (the first entry).
  static List<NovelContentsNode> fromToc(List<EpubTocEntry> toc, List<NovelChapterRef> chapters) {
    final counted = <String>{};
    return [for (var i = 0; i < toc.length; i++) _node(toc[i], chapters, counted, 1, '$i')];
  }

  static NovelContentsNode _node(
    EpubTocEntry entry,
    List<NovelChapterRef> chapters,
    Set<String> counted,
    int level,
    String id,
  ) {
    final file = EpubBook.fileOnly(entry.href);
    NovelChapterRef? chapter;
    if (file.isNotEmpty) {
      for (final c in chapters) {
        if (c.url == file) {
          chapter = c;
          break;
        }
      }
    }
    final first = chapter != null && !counted.contains(file);
    if (first) counted.add(file);
    final children = <NovelContentsNode>[];
    if (level < maxLevel) {
      for (var i = 0; i < entry.children.length; i++) {
        children.add(_node(entry.children[i], chapters, counted, level + 1, '$id.$i'));
      }
    }
    var readState = NovelReadState.unread;
    var progress = 0.0;
    var words = 0;
    if (chapter != null) {
      readState = _state(chapter);
      progress = _clamp01(chapter.progress);
      words = first ? chapter.words : 0;
    } else {
      if (children.isNotEmpty && children.every((c) => c.readState == NovelReadState.read)) {
        readState = NovelReadState.read;
      } else if (children.any((c) => c.readState == NovelReadState.current)) {
        readState = NovelReadState.current;
      }
      // A heading with no page of its own is as long as what it holds.
      words = children.fold(0, (a, c) => a + c.words);
    }
    return NovelContentsNode(
      id: id,
      title: entry.title,
      chapterId: chapter?.id,
      href: entry.href,
      level: level,
      words: words,
      readState: readState,
      progress: progress,
      children: children,
    );
  }

  /// A book without a TOC: the spine, "Section n".
  static List<NovelContentsNode> fromSpine(List<NovelChapterRef> chapters) => [
        for (var i = 0; i < chapters.length; i++)
          NovelContentsNode(
            id: '$i',
            title: currentL10n().coreSection('${chapters[i].number}'),
            chapterId: chapters[i].id,
            href: chapters[i].url,
            level: 1,
            words: chapters[i].words,
            readState: _state(chapters[i]),
            progress: _clamp01(chapters[i].progress),
            children: const [],
          ),
      ];

  /// The TOC when it has entries, else the spine.
  static List<NovelContentsNode> build(List<EpubTocEntry> toc, List<NovelChapterRef> chapters) =>
      toc.isEmpty ? fromSpine(chapters) : fromToc(toc, chapters);

  /// Every node that opens a chapter (once per chapter), in reading order.
  static List<NovelContentsNode> openable(List<NovelContentsNode> nodes) {
    final seen = <int>{};
    final out = <NovelContentsNode>[];
    void walk(List<NovelContentsNode> list) {
      for (final node in list) {
        final id = node.chapterId;
        if (id != null && seen.add(id)) out.add(node);
        walk(node.children);
      }
    }

    walk(nodes);
    return out;
  }

  /// Keeps the entries whose title matches [query] (case and diacritics ignored), and the headings above them.
  static List<NovelContentsNode> filter(List<NovelContentsNode> nodes, String query) {
    final text = query.trim();
    if (text.isEmpty) return nodes;
    final needle = foldText(text);
    bool matches(String title) => foldText(title).contains(needle);
    List<NovelContentsNode> walk(List<NovelContentsNode> list) {
      final out = <NovelContentsNode>[];
      for (final node in list) {
        final kids = walk(node.children);
        if (matches(node.title)) {
          out.add(node.withChildren(node.children.isEmpty ? kids : node.children));
        } else if (kids.isNotEmpty) {
          out.add(node.withChildren(kids));
        }
      }
      return out;
    }

    return walk(nodes);
  }

  /// The node (a chapter row) the reader is in: the first node that opens [chapterId], for "current".
  static NovelContentsNode? nodeFor(int chapterId, List<NovelContentsNode> nodes) {
    for (final n in openable(nodes)) {
      if (n.chapterId == chapterId) return n;
    }
    return null;
  }

  /// Words of everything in the tree: each entry's own words (headings hold the sum of their children, so they are
  /// not counted twice).
  static int totalWords(List<NovelContentsNode> nodes) {
    var sum = 0;
    void walk(List<NovelContentsNode> list) {
      for (final node in list) {
        if (node.chapterId != null || node.children.isEmpty) sum += node.words;
        walk(node.children);
      }
    }

    walk(nodes);
    return sum;
  }

  /// Estimated minutes of [words] (at least 1); null when the length is unknown.
  static int? minutes(int words, double wordsPerMinute) {
    if (words <= 0) return null;
    final m = (words / (wordsPerMinute < 50 ? 50 : wordsPerMinute)).round();
    return m < 1 ? 1 : m;
  }

  /// "5 min", "1 h 5 min": the row's reading time.
  static String minutesLabel(int minutes) {
    final value = minutes < 1 ? 1 : minutes;
    if (value < 60) return '$value min';
    final rest = value % 60;
    return rest > 0 ? '${value ~/ 60} h $rest min' : '${value ~/ 60} h';
  }

  static bool _isWordRune(int r) {
    if (r >= 0x30 && r <= 0x39) return true;
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) return true;
    if (r < 0x80) return false;
    // Letters and digits outside ASCII: everything but punctuation, symbols and white space blocks.
    if (r == 0xD7 || r == 0xF7) return false;
    if (r >= 0xA0 && r <= 0xBF) return r == 0xAA || r == 0xB5 || r == 0xBA || (r >= 0xB2 && r <= 0xB3) || r == 0xB9 || (r >= 0xBC && r <= 0xBE);
    if (r >= 0x2000 && r <= 0x2BFF) return false; // punctuation, symbols, arrows, shapes
    if (r >= 0x3000 && r <= 0x303F) return r >= 0x3005 && r <= 0x3007 || r >= 0x3021 && r <= 0x3029;
    if (r >= 0xFE00 && r <= 0xFE0F) return false;
    if (r >= 0xFF00 && r <= 0xFF0F) return false;
    if (r >= 0xFF1A && r <= 0xFF20) return false;
    if (r >= 0x1F000 && r <= 0x1FAFF) return false; // emoji
    return true;
  }

  /// Words in an XHTML document: tags (and `script`/`style` bodies) dropped, runs of letters and digits counted (an
  /// apostrophe keeps a word whole).
  static int countWords(String html) {
    var words = 0;
    var inWord = false;
    var inTag = false;
    final chars = html.runes.toList();
    var index = 0;
    bool hasPrefix(String text, int start) {
      final needle = text.runes.toList();
      if (start + needle.length > chars.length) return false;
      for (var o = 0; o < needle.length; o++) {
        var c = chars[start + o];
        if (c >= 65 && c <= 90) c += 32;
        if (c != needle[o]) return false;
      }
      return true;
    }

    String? skipUntil;
    while (index < chars.length) {
      if (skipUntil != null) {
        var found = false;
        while (index < chars.length) {
          if (hasPrefix(skipUntil, index)) {
            index += skipUntil.length;
            found = true;
            break;
          }
          index++;
        }
        if (!found) break;
        skipUntil = null;
        inTag = false;
        continue;
      }
      final r = chars[index];
      if (inTag) {
        if (r == 0x3E) inTag = false;
      } else if (r == 0x3C) {
        inTag = true;
        inWord = false;
        if (hasPrefix('<script', index)) {
          skipUntil = '</script>';
        } else if (hasPrefix('<style', index)) {
          skipUntil = '</style>';
        }
      } else if (_isWordRune(r)) {
        if (!inWord) {
          words++;
          inWord = true;
        }
      } else if (r != 0x27 && r != 0x2019) {
        inWord = false;
      }
      index++;
    }
    return words;
  }
}

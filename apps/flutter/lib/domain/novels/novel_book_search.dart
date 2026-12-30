/// Search across a book's chapters, natively: a chapter's HTML is cut into text blocks (a paragraph, a heading, a
/// list item), and a query is matched inside each block, case- and accent-insensitive, never across two blocks, as the
/// shared reader's `search.ts` does. A hit carries its ordinal in the chapter: the reader marks the same matches in
/// the same order, so a result opens at its place by sending `search` and stepping `ordinal` times.
library;

import 'markup.dart';
import 'text_fold.dart';

class NovelSearchHit {
  const NovelSearchHit({required this.ordinal, required this.before, required this.hit, required this.after});

  /// 0-based place among the chapter's matches.
  final int ordinal;
  final String before;
  final String hit;
  final String after;
}

class NovelChapterHits {
  const NovelChapterHits({required this.chapterId, required this.name, required this.hits});
  final int chapterId;
  final String name;
  final List<NovelSearchHit> hits;
}

abstract final class NovelBookSearch {
  static const minQuery = 2;

  /// Most hits listed per chapter (the page still marks them all).
  static const maxHitsPerChapter = 60;

  /// Whether a query is long enough to search.
  static bool isValid(String query) => query.trim().runes.length >= minQuery;

  static const _blockTags = {
    'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote', 'pre', 'div', 'section', 'article', 'aside', //
    'figure', 'figcaption', 'table', 'thead', 'tbody', 'tr', 'td', 'th', 'ul', 'ol', 'dl', 'dt', 'dd', 'header',
    'footer', 'nav', 'main', 'body', 'hr',
  };
  static const _skipTags = {'script', 'style', 'head', 'title', 'svg', 'math'};

  /// The chapter's text blocks, in reading order.
  static List<String> blocks(String html) {
    final doc = parseMarkup(html, html: true);
    final body = doc.descendantsNamed('body').firstOrNull ?? doc;
    final out = <String>[];
    _collect(body, out);
    return out;
  }

  static void _collect(MarkupElement element, List<String> out) {
    final pending = StringBuffer();
    void flush() {
      final text = collapseSpace(pending.toString());
      if (text.isNotEmpty) out.add(text);
      pending.clear();
    }

    for (final node in element.children) {
      if (node is MarkupText) {
        pending.write(node.text);
      } else if (node is MarkupElement) {
        final tag = node.name.toLowerCase();
        if (_skipTags.contains(tag)) continue;
        if (tag == 'br') {
          pending.write(' ');
        } else if (_blockTags.contains(tag)) {
          flush();
          _collect(node, out);
        } else {
          // Inline: its text joins the block it sits in.
          pending.write(node.rawText);
        }
      }
    }
    flush();
  }

  static String _straight(String text) =>
      text.replaceAll('’', "'").replaceAll('‘', "'").replaceAll('“', '"').replaceAll('”', '"');

  /// Every match of [query] in a chapter's HTML, in reading order, with a line of context; `total` is the chapter's
  /// full count, the list is cut at [maxHitsPerChapter].
  static ({List<NovelSearchHit> hits, int total}) hitsIn(String html, String query) {
    final needle = foldText(_straight(query.trim()));
    if (needle.runes.length < minQuery) return (hits: const [], total: 0);
    final out = <NovelSearchHit>[];
    var ordinal = 0;
    for (final block in blocks(html)) {
      final text = foldText(_straight(block));
      var from = 0;
      while (from < text.length) {
        final at = text.indexOf(needle, from);
        if (at < 0) break;
        final end = at + needle.length;
        if (out.length < maxHitsPerChapter) out.add(_snippet(block, at, end, ordinal));
        ordinal++;
        from = end;
      }
    }
    return (hits: out, total: ordinal);
  }

  /// A line of context around a match: up to 48 characters each side, cut at word edges, with ellipses.
  static NovelSearchHit _snippet(String block, int start, int end, int ordinal) {
    var low = start - 48 < 0 ? 0 : start - 48;
    var high = end + 48 > block.length ? block.length : end + 48;
    if (low > 0) {
      final space = block.indexOf(' ', low);
      if (space >= 0 && space < start) low = space + 1;
    }
    if (high < block.length) {
      final space = block.lastIndexOf(' ', high - 1);
      if (space > end) high = space;
    }
    final s = start < block.length ? start : block.length;
    final e = end < block.length ? end : block.length;
    return NovelSearchHit(
      ordinal: ordinal,
      before: (low > 0 ? '…' : '') + block.substring(low, s),
      hit: block.substring(s, e),
      after: block.substring(e, high) + (high < block.length ? '…' : ''),
    );
  }
}

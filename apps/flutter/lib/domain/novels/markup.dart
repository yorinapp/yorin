/// A small, forgiving XML/HTML tree for the novel core (EPUB packages, NCX, nav documents, Atom feeds, catalog
/// pages). Pure Dart so the domain layer needs no parser package. It never throws on messy markup: unclosed tags are
/// closed at the end, stray end tags are ignored. Names and attribute keys keep their prefix; use [localName] and
/// [attrLocal] to ignore it.
library;

/// A child of an element: [MarkupText] or [MarkupElement].
sealed class MarkupNode {
  MarkupElement? parent;
}

class MarkupText extends MarkupNode {
  MarkupText(this.text);
  final String text;
}

class MarkupElement extends MarkupNode {
  MarkupElement(this.name, [List<MapEntry<String, String>>? attributes]) : attributes = attributes ?? [];

  /// The tag as written (`dc:title`); lower-cased in HTML mode.
  final String name;
  final List<MapEntry<String, String>> attributes;
  final List<MarkupNode> children = [];

  String get localName => _local(name);

  /// An attribute by its exact key, or '' when missing.
  String attr(String key) {
    for (final a in attributes) {
      if (a.key == key) return a.value;
    }
    return '';
  }

  bool hasAttr(String key) => attributes.any((a) => a.key == key);

  /// An attribute by local name (`opf:role` matches `role`), or ''.
  String attrLocal(String key) {
    for (final a in attributes) {
      if (_local(a.key) == key) return a.value;
    }
    return '';
  }

  Iterable<MarkupElement> get elements => children.whereType<MarkupElement>();

  /// Child elements whose local name is [local].
  List<MarkupElement> childrenNamed(String local) => elements.where((e) => e.localName == local).toList();

  MarkupElement? firstChild(String local) {
    for (final e in elements) {
      if (e.localName == local) return e;
    }
    return null;
  }

  /// All descendants (not this element), depth first in document order.
  Iterable<MarkupElement> get descendants sync* {
    for (final e in elements) {
      yield e;
      yield* e.descendants;
    }
  }

  /// Descendants whose local name is [local].
  List<MarkupElement> descendantsNamed(String local) => descendants.where((e) => e.localName == local).toList();

  /// Plain text: tags dropped, block boundaries become a space, runs of white space one space, trimmed.
  String get text {
    final out = StringBuffer();
    _collect(out);
    return collapseSpace(out.toString());
  }

  /// The text exactly as it is inside, no trimming.
  String get rawText {
    final out = StringBuffer();
    void walk(MarkupElement e) {
      for (final c in e.children) {
        if (c is MarkupText) {
          out.write(c.text);
        } else if (c is MarkupElement) {
          walk(c);
        }
      }
    }

    walk(this);
    return out.toString();
  }

  void _collect(StringBuffer out) {
    for (final c in children) {
      if (c is MarkupText) {
        out.write(c.text);
      } else if (c is MarkupElement) {
        final lower = c.name.toLowerCase();
        final block = _blocks.contains(lower);
        if (block) out.write(' ');
        if (lower != 'script' && lower != 'style') c._collect(out);
        if (block) out.write(' ');
      }
    }
  }

  static const _blocks = {
    'p', 'div', 'br', 'li', 'ul', 'ol', 'blockquote', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'tr', 'td', 'th', 'table', //
    'section', 'article', 'dt', 'dd', 'dl', 'pre', 'hr',
  };
}

/// The parsed document: a synthetic root holding the top-level nodes.
class MarkupDocument extends MarkupElement {
  MarkupDocument() : super('#document');

  /// The first top-level element.
  MarkupElement? get root => elements.isEmpty ? null : elements.first;

  /// The text of `<title>` in the document, '' when none.
  String get title {
    for (final e in descendants) {
      if (e.localName == 'title') return e.text;
    }
    return '';
  }
}

String _local(String name) {
  final i = name.lastIndexOf(':');
  return i < 0 ? name : name.substring(i + 1);
}

/// Collapses runs of white space (Unicode white space included) to one space and trims.
String collapseSpace(String text) {
  final out = StringBuffer();
  var pendingSpace = false;
  for (final r in text.runes) {
    if (_isSpace(r)) {
      pendingSpace = out.isNotEmpty;
    } else {
      if (pendingSpace) out.write(' ');
      pendingSpace = false;
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

bool _isSpace(int r) =>
    r == 0x20 || (r >= 0x09 && r <= 0x0D) || r == 0xA0 || r == 0x85 || r == 0x1680 || (r >= 0x2000 && r <= 0x200A) ||
    r == 0x2028 || r == 0x2029 || r == 0x202F || r == 0x205F || r == 0x3000;

/// Whether a code point is white space as Swift's `CharacterSet.whitespacesAndNewlines` sees it.
bool isSpaceRune(int r) => _isSpace(r);

const _voidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr', //
};

/// Parses [source] as XML (`html: false`, names keep their case) or as HTML (`html: true`, names are lower-cased
/// and void elements and unclosed `p`/`li` are handled).
MarkupDocument parseMarkup(String source, {bool html = false}) {
  final doc = MarkupDocument();
  final stack = <MarkupElement>[doc];
  var i = 0;
  if (source.startsWith('﻿')) i = 1;
  final n = source.length;
  final text = StringBuffer();

  void flushText() {
    if (text.isEmpty) return;
    final node = MarkupText(decodeEntities(text.toString()))..parent = stack.last;
    stack.last.children.add(node);
    text.clear();
  }

  void addRawText(String s) {
    final node = MarkupText(s)..parent = stack.last;
    stack.last.children.add(node);
  }

  while (i < n) {
    final c = source[i];
    if (c != '<') {
      final next = source.indexOf('<', i);
      final end = next < 0 ? n : next;
      text.write(source.substring(i, end));
      i = end;
      continue;
    }
    if (source.startsWith('<!--', i)) {
      final end = source.indexOf('-->', i + 4);
      i = end < 0 ? n : end + 3;
      continue;
    }
    if (source.startsWith('<![CDATA[', i)) {
      flushText();
      final end = source.indexOf(']]>', i + 9);
      addRawText(source.substring(i + 9, end < 0 ? n : end));
      i = end < 0 ? n : end + 3;
      continue;
    }
    if (source.startsWith('<?', i)) {
      final end = source.indexOf('?>', i + 2);
      i = end < 0 ? n : end + 2;
      continue;
    }
    if (source.startsWith('<!', i)) {
      // DOCTYPE, possibly with an internal subset in brackets.
      var depth = 0;
      var j = i + 2;
      while (j < n) {
        final ch = source[j];
        if (ch == '[') {
          depth++;
        } else if (ch == ']') {
          depth--;
        } else if (ch == '>' && depth <= 0) {
          break;
        }
        j++;
      }
      i = j + 1;
      continue;
    }
    if (source.startsWith('</', i)) {
      final end = source.indexOf('>', i);
      final raw = source.substring(i + 2, end < 0 ? n : end).trim();
      i = end < 0 ? n : end + 1;
      flushText();
      final name = html ? raw.toLowerCase() : raw;
      final at = stack.lastIndexWhere((e) => e.name == name);
      if (at > 0) stack.removeRange(at, stack.length);
      continue;
    }
    // A start tag; "<" followed by a non-name character is text.
    if (i + 1 >= n || !_isNameStart(source.codeUnitAt(i + 1))) {
      text.write('<');
      i++;
      continue;
    }
    flushText();
    var j = i + 1;
    while (j < n && !_isTagEnd(source.codeUnitAt(j))) {
      j++;
    }
    final rawName = source.substring(i + 1, j);
    final name = html ? rawName.toLowerCase() : rawName;
    final attrs = <MapEntry<String, String>>[];
    var selfClose = false;
    // Attributes.
    while (j < n) {
      while (j < n && _isSpace(source.codeUnitAt(j))) {
        j++;
      }
      if (j >= n) break;
      final ch = source[j];
      if (ch == '>') {
        j++;
        break;
      }
      if (ch == '/') {
        selfClose = true;
        j++;
        continue;
      }
      final keyStart = j;
      while (j < n) {
        final cu = source.codeUnitAt(j);
        if (_isSpace(cu) || cu == 0x3D || cu == 0x3E || cu == 0x2F) break;
        j++;
      }
      if (j == keyStart) {
        j++;
        continue;
      }
      var key = source.substring(keyStart, j);
      if (html) key = key.toLowerCase();
      while (j < n && _isSpace(source.codeUnitAt(j))) {
        j++;
      }
      var value = '';
      if (j < n && source[j] == '=') {
        j++;
        while (j < n && _isSpace(source.codeUnitAt(j))) {
          j++;
        }
        if (j < n && (source[j] == '"' || source[j] == "'")) {
          final q = source[j];
          final close = source.indexOf(q, j + 1);
          value = source.substring(j + 1, close < 0 ? n : close);
          j = close < 0 ? n : close + 1;
        } else {
          final vs = j;
          while (j < n && !_isSpace(source.codeUnitAt(j)) && source[j] != '>') {
            j++;
          }
          value = source.substring(vs, j);
        }
      }
      if (!attrs.any((a) => a.key == key)) attrs.add(MapEntry(key, decodeEntities(value)));
    }
    i = j;

    if (html) {
      // An open <p> ends at a block start, an open <li> at the next <li>.
      if (name == 'li') {
        final open = stack.lastIndexWhere((e) => e.name == 'li' || e.name == 'ul' || e.name == 'ol');
        if (open > 0 && stack[open].name == 'li') stack.removeRange(open, stack.length);
      } else if (const {'p', 'div', 'ul', 'ol', 'table', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote'}.contains(name)) {
        if (stack.last.name == 'p') stack.removeLast();
      }
    }
    final element = MarkupElement(name, attrs)..parent = stack.last;
    stack.last.children.add(element);
    final isVoid = html && _voidTags.contains(name);
    if (selfClose || isVoid) continue;
    final lower = name.toLowerCase();
    if (lower == 'script' || lower == 'style') {
      // Raw text up to the matching end tag.
      final close = RegExp('</$lower\\s*>', caseSensitive: false).firstMatch(source.substring(i));
      final end = close == null ? n : i + close.start;
      final body = source.substring(i, end);
      if (body.isNotEmpty) {
        final node = MarkupText(body)..parent = element;
        element.children.add(node);
      }
      i = close == null ? n : i + close.end;
      continue;
    }
    stack.add(element);
  }
  flushText();
  return doc;
}

bool _isNameStart(int cu) => (cu >= 0x41 && cu <= 0x5A) || (cu >= 0x61 && cu <= 0x7A) || cu == 0x5F || cu == 0x3A;

bool _isTagEnd(int cu) => _isSpace(cu) || cu == 0x3E || cu == 0x2F;

const _named = <String, String>{
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'mdash': '—',
  'ndash': '–', 'hellip': '…', 'rsquo': '’', 'lsquo': '‘', 'rdquo': '”', 'ldquo': '“',
  'copy': '©', 'reg': '®', 'trade': '™', 'laquo': '«', 'raquo': '»', 'middot': '·',
  'bull': '•', 'deg': '°', 'times': '×', 'eacute': 'é', 'egrave': 'è', 'agrave': 'à',
  'aacute': 'á', 'uuml': 'ü', 'ouml': 'ö', 'auml': 'ä', 'szlig': 'ß', 'ccedil': 'ç',
  'ntilde': 'ñ', 'iacute': 'í', 'oacute': 'ó', 'uacute': 'ú', 'ecirc': 'ê',
  'shy': '­', 'ensp': ' ', 'emsp': ' ', 'thinsp': ' ', 'zwnj': '‌', 'zwj': '‍',
};

/// Decodes the `&name;`, `&#10;` and `&#x0A;` references of [text]; an unknown reference stays as written.
String decodeEntities(String text) {
  if (!text.contains('&')) return text;
  return text.replaceAllMapped(RegExp(r'&(#[xX][0-9a-fA-F]+|#[0-9]+|[A-Za-z][A-Za-z0-9]*);'), (m) {
    final body = m[1]!;
    if (body.startsWith('#')) {
      final code = body[1] == 'x' || body[1] == 'X' ? int.tryParse(body.substring(2), radix: 16) : int.tryParse(body.substring(1));
      if (code == null || code <= 0 || code > 0x10FFFF || (code >= 0xD800 && code < 0xE000)) return m[0]!;
      return String.fromCharCode(code);
    }
    return _named[body] ?? m[0]!;
  });
}

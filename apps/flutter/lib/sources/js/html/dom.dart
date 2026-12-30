/// A small HTML element tree with Jsoup's reading API (`text`, `ownText`, `wholeText`, `data`, `attr("abs:…")`, …),
/// what the JS sources' `HostElement` calls were written against upstream (Jsoup on Android, SwiftSoup on iOS).
/// No Flutter imports.
library;

sealed class HtmlNode {
  HtmlElement? parent;
}

/// Text of an ordinary element, entities already decoded.
final class HtmlText extends HtmlNode {
  HtmlText(this.text);
  String text;
}

/// The contents of `script` and `style` (Jsoup's `DataNode`): read by `data()`, left out of `text()`.
final class HtmlData extends HtmlNode {
  HtmlData(this.data);
  final String data;
}

final class HtmlComment extends HtmlNode {
  HtmlComment(this.data);
  final String data;
}

class HtmlElement extends HtmlNode {
  HtmlElement(this.tag, [Map<String, String>? attributes]) : attributes = attributes ?? {};

  /// Lower-case tag name.
  final String tag;

  /// Lower-case attribute names, in document order.
  final Map<String, String> attributes;
  final List<HtmlNode> nodes = [];

  void append(HtmlNode node) {
    node.parent = this;
    nodes.add(node);
  }

  Iterable<HtmlElement> get children => nodes.whereType<HtmlElement>();

  /// The document this element is in, or null for a detached element.
  HtmlDocument? get document {
    HtmlNode node = this;
    while (node.parent != null) {
      node = node.parent!;
    }
    return node is HtmlDocument ? node : null;
  }

  String get baseUri => document?.location ?? '';

  /// Every element below this one, depth first, not including this one.
  Iterable<HtmlElement> get descendants sync* {
    for (final child in children) {
      yield child;
      yield* child.descendants;
    }
  }

  int get siblingIndex => parent == null ? 0 : parent!.children.toList().indexOf(this);

  HtmlElement? get nextElementSibling => _sibling(1);
  HtmlElement? get previousElementSibling => _sibling(-1);

  HtmlElement? _sibling(int offset) {
    final siblings = parent?.children.toList();
    if (siblings == null) return null;
    final index = siblings.indexOf(this) + offset;
    return index >= 0 && index < siblings.length ? siblings[index] : null;
  }

  String get id => attributes['id'] ?? '';

  bool hasClass(String name) {
    final wanted = name.toLowerCase();
    return (attributes['class'] ?? '').split(_whitespace).any((c) => c.toLowerCase() == wanted);
  }

  bool hasAttr(String name) {
    final key = name.toLowerCase();
    if (key.startsWith('abs:')) return hasAttr(key.substring(4)) && absUrl(key.substring(4)).isNotEmpty;
    return attributes.containsKey(key);
  }

  /// The attribute's value, `""` when missing; `abs:name` resolves it against the document URL.
  String attr(String name) {
    final key = name.toLowerCase();
    if (key.startsWith('abs:')) return absUrl(key.substring(4));
    return attributes[key] ?? '';
  }

  /// The attribute as an absolute URL, `""` when missing or not resolvable.
  String absUrl(String name) {
    final value = attributes[name.toLowerCase()];
    if (value == null) return '';
    final trimmed = value.trim();
    try {
      final base = baseUri;
      final resolved = base.isEmpty ? Uri.parse(trimmed) : Uri.parse(base).resolve(trimmed);
      return resolved.hasScheme ? resolved.toString() : '';
    } on FormatException {
      return '';
    }
  }

  /// Normalised, trimmed text of this element and its descendants, as Jsoup's `Element.text()`.
  String text() {
    final out = _TextBuilder();
    _appendText(this, out);
    return out.toString().trim();
  }

  void _appendText(HtmlElement element, _TextBuilder out) {
    for (final node in element.nodes) {
      switch (node) {
        case HtmlText(:final text):
          out.appendNormalised(text);
        case HtmlElement():
          if (out.isNotEmpty && (node.isBlock || node.tag == 'br')) out.space();
          _appendText(node, out);
          if (node.isBlock && out.isNotEmpty) out.space();
        case HtmlData() || HtmlComment():
          break;
      }
    }
  }

  /// Text of this element's own text nodes only, as Jsoup's `ownText()`.
  String ownText() {
    final out = _TextBuilder();
    for (final node in nodes) {
      if (node is HtmlText) {
        out.appendNormalised(node.text);
      } else if (node is HtmlElement && node.tag == 'br') {
        out.space();
      }
    }
    return out.toString().trim();
  }

  /// The text as written, whitespace kept, `<br>` as a newline (Jsoup's `wholeText()`).
  String wholeText() {
    final out = StringBuffer();
    void walk(HtmlElement element) {
      for (final node in element.nodes) {
        switch (node) {
          case HtmlText(:final text):
            out.write(text);
          case HtmlElement():
            if (node.tag == 'br') out.write('\n');
            walk(node);
          case HtmlData() || HtmlComment():
            break;
        }
      }
    }

    walk(this);
    return out.toString();
  }

  /// Own text nodes as written (for `:containsWholeOwnText`).
  String wholeOwnText() => nodes.whereType<HtmlText>().map((t) => t.text).join();

  /// Script and style contents below this element (Jsoup's `data()`).
  String data() {
    final out = StringBuffer();
    void walk(HtmlElement element) {
      for (final node in element.nodes) {
        switch (node) {
          case HtmlData(:final data):
            out.write(data);
          case HtmlComment(:final data):
            out.write(data);
          case HtmlElement():
            walk(node);
          case HtmlText():
            break;
        }
      }
    }

    walk(this);
    return out.toString();
  }

  /// A form field's value: a textarea's text, otherwise the `value` attribute.
  String val() => tag == 'textarea' ? text() : attr('value');

  String html() {
    final out = StringBuffer();
    for (final node in nodes) {
      _serialize(node, out);
    }
    return out.toString().trim();
  }

  String outerHtml() {
    final out = StringBuffer();
    _serialize(this, out);
    return out.toString();
  }

  bool get isBlock => blockTags.contains(tag);

  static final _whitespace = RegExp(r'\s+');

  static const blockTags = {
    'address', 'article', 'aside', 'blockquote', 'body', 'center', 'dd', 'details', 'dir', 'div', 'dl', //
    'dt', 'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'head', 'header',
    'hgroup', 'hr', 'html', 'li', 'main', 'menu', 'nav', 'ol', 'p', 'pre', 'section', 'table', 'tbody',
    'td', 'tfoot', 'th', 'thead', 'tr', 'ul', 'title', 'caption', 'noscript', 'colgroup', 'listing', 'plaintext',
  };
}

/// The root of a parsed page. [location] is the URL it came from, used by `absUrl`.
final class HtmlDocument extends HtmlElement {
  HtmlDocument(this.location) : super('#root');
  final String location;
}

bool _isSpace(int c) => c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0c || c == 0x0d || c == 0xa0;

/// Builds normalised text: whitespace runs (including no-break spaces) become one space, as in Jsoup.
class _TextBuilder {
  final _out = StringBuffer();
  bool _lastWasSpace = true;

  bool get isNotEmpty => _out.isNotEmpty;

  void space() {
    if (_lastWasSpace) return;
    _out.write(' ');
    _lastWasSpace = true;
  }

  void appendNormalised(String text) {
    for (final rune in text.runes) {
      if (_isSpace(rune)) {
        space();
      } else {
        _out.writeCharCode(rune);
        _lastWasSpace = false;
      }
    }
  }

  @override
  String toString() => _out.toString();
}

/// Collapses whitespace and trims, as Jsoup's `StringUtil.normaliseWhitespace` + trim.
String normaliseWhitespace(String text) => (_TextBuilder()..appendNormalised(text)).toString().trim();

const voidTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr', //
};

void _serialize(HtmlNode node, StringBuffer out) {
  switch (node) {
    case HtmlText(:final text):
      out.write(text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll(' ', '&nbsp;'));
    case HtmlData(:final data):
      out.write(data);
    case HtmlComment(:final data):
      out.write('<!--$data-->');
    case HtmlDocument():
      for (final child in node.nodes) {
        _serialize(child, out);
      }
    case HtmlElement():
      out.write('<${node.tag}');
      node.attributes.forEach((name, value) {
        out.write(' $name="${value.replaceAll('&', '&amp;').replaceAll('"', '&quot;')}"');
      });
      out.write('>');
      if (voidTags.contains(node.tag)) return;
      for (final child in node.nodes) {
        _serialize(child, out);
      }
      out.write('</${node.tag}>');
  }
}

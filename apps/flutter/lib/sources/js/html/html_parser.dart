import 'dom.dart';
import 'entities.dart';

/// A forgiving HTML parser that builds the tree Jsoup would for the pages sources read: `html` > `head` + `body` are
/// always there, void and raw-text elements, implied end tags (`p`, `li`, `dt`/`dd`, `option`, table parts), stray end
/// tags ignored, unclosed tags closed at the end. It is not a full HTML5 tree builder (no foster parenting or adoption
/// agency), which scraping selectors do not depend on.
HtmlDocument parseHtml(String html, {String baseUri = ''}) => _TreeBuilder(baseUri).build(html);

const _rawText = {'script', 'style', 'xmp', 'iframe', 'noembed', 'noframes'};
const _escapableRawText = {'textarea', 'title'};
const _headTags = {'base', 'link', 'meta', 'title', 'style', 'script', 'noscript', 'template'};

/// Start tags that close an open `p` (HTML's "close a p element" list).
const _closesP = {
  'address', 'article', 'aside', 'blockquote', 'center', 'details', 'dialog', 'dir', 'div', 'dl', 'fieldset', //
  'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'hgroup', 'hr', 'main',
  'menu', 'nav', 'ol', 'p', 'pre', 'section', 'summary', 'table', 'ul', 'li', 'dd', 'dt', 'listing', 'plaintext',
};

/// Elements a search for an open element to close does not look past.
const _scopeBoundaries = {'html', 'table', 'td', 'th', 'caption', 'marquee', 'object', 'template', 'applet', 'button'};

/// For a start tag: the open elements it closes implicitly, and the elements that stop that search.
const _impliedEnds = <String, (Set<String>, Set<String>)>{
  'li': ({'li'}, {'ol', 'ul'}),
  'dt': ({'dt', 'dd'}, {'dl'}),
  'dd': ({'dt', 'dd'}, {'dl'}),
  'option': ({'option'}, {'select', 'datalist'}),
  'optgroup': ({'option', 'optgroup'}, {'select'}),
  'tr': ({'tr', 'td', 'th'}, {'table', 'tbody', 'thead', 'tfoot'}),
  'td': ({'td', 'th'}, {'tr', 'table'}),
  'th': ({'td', 'th'}, {'tr', 'table'}),
  'tbody': ({'tbody', 'thead', 'tfoot', 'tr', 'td', 'th'}, {'table'}),
  'thead': ({'tbody', 'thead', 'tfoot', 'tr', 'td', 'th'}, {'table'}),
  'tfoot': ({'tbody', 'thead', 'tfoot', 'tr', 'td', 'th'}, {'table'}),
  'a': ({'a'}, {}),
  'rt': ({'rt', 'rp'}, {'ruby'}),
  'rp': ({'rt', 'rp'}, {'ruby'}),
};

class _TreeBuilder {
  _TreeBuilder(String baseUri) : document = HtmlDocument(baseUri);

  final HtmlDocument document;
  late final HtmlElement _html = HtmlElement('html');
  late final HtmlElement _head = HtmlElement('head');
  late final HtmlElement _body = HtmlElement('body');
  final List<HtmlElement> _stack = [];
  bool _inBody = false;
  late String _input;

  /// [_input] lower-cased once, to find raw-text end tags; pages carry many scripts.
  late final String _lowerInput = _input.toLowerCase();
  int _pos = 0;

  HtmlDocument build(String html) {
    _input = html;
    document.append(_html);
    _html
      ..append(_head)
      ..append(_body);
    _stack.add(_head);
    while (_pos < _input.length) {
      final lt = _input.indexOf('<', _pos);
      if (lt < 0) {
        _text(_input.substring(_pos));
        break;
      }
      if (lt > _pos) _text(_input.substring(_pos, lt));
      _pos = lt;
      if (!_tag()) {
        _text('<');
        _pos = lt + 1;
      }
    }
    return document;
  }

  HtmlElement get _current => _stack.last;

  void _switchToBody() {
    if (_inBody) return;
    _inBody = true;
    _stack
      ..clear()
      ..add(_body);
  }

  void _text(String raw) {
    if (raw.isEmpty) return;
    if (!_inBody) {
      if (raw.trim().isEmpty) return;
      _switchToBody();
    }
    final text = decodeEntities(raw);
    final last = _current.nodes.isEmpty ? null : _current.nodes.last;
    if (last is HtmlText) {
      last.text += text;
    } else {
      _current.append(HtmlText(text));
    }
  }

  /// Reads markup at [_pos]; false when the `<` starts no markup.
  bool _tag() {
    if (_input.startsWith('<!--', _pos)) {
      final end = _input.indexOf('-->', _pos + 4);
      final data = _input.substring(_pos + 4, end < 0 ? _input.length : end);
      _pos = end < 0 ? _input.length : end + 3;
      _current.append(HtmlComment(data));
      return true;
    }
    if (_input.startsWith('<![CDATA[', _pos)) {
      final end = _input.indexOf(']]>', _pos);
      _text(_input.substring(_pos + 9, end < 0 ? _input.length : end).replaceAll('&', '&amp;'));
      _pos = end < 0 ? _input.length : end + 3;
      return true;
    }
    if (_input.startsWith('<!', _pos) || _input.startsWith('<?', _pos)) {
      final end = _input.indexOf('>', _pos);
      _pos = end < 0 ? _input.length : end + 1;
      return true;
    }
    final closing = _input.startsWith('</', _pos);
    final nameStart = _pos + (closing ? 2 : 1);
    if (nameStart >= _input.length || !_isLetter(_input.codeUnitAt(nameStart))) {
      if (closing && nameStart < _input.length) {
        // `</ …>` is a bogus comment.
        final end = _input.indexOf('>', _pos);
        _pos = end < 0 ? _input.length : end + 1;
        return true;
      }
      return false;
    }
    var i = nameStart;
    while (i < _input.length && !_isNameEnd(_input.codeUnitAt(i))) {
      i++;
    }
    final name = _input.substring(nameStart, i).toLowerCase();
    final (attributes, selfClosing, end) = _attributes(i);
    _pos = end;
    if (closing) {
      _endTag(name);
    } else {
      _startTag(name, attributes, selfClosing);
    }
    return true;
  }

  (Map<String, String>, bool, int) _attributes(int start) {
    final attributes = <String, String>{};
    var i = start;
    var selfClosing = false;
    while (i < _input.length) {
      final c = _input.codeUnitAt(i);
      if (c == 0x3e) return (attributes, selfClosing, i + 1); // >
      if (_isWhitespace(c)) {
        i++;
        continue;
      }
      if (c == 0x2f) {
        selfClosing = true;
        i++;
        continue;
      }
      selfClosing = false;
      final nameStart = i;
      while (i < _input.length) {
        final d = _input.codeUnitAt(i);
        if (_isWhitespace(d) || d == 0x3e || d == 0x3d || (d == 0x2f && i > nameStart)) break;
        i++;
      }
      final name = _input.substring(nameStart, i).toLowerCase();
      while (i < _input.length && _isWhitespace(_input.codeUnitAt(i))) {
        i++;
      }
      var value = '';
      if (i < _input.length && _input.codeUnitAt(i) == 0x3d) {
        i++;
        while (i < _input.length && _isWhitespace(_input.codeUnitAt(i))) {
          i++;
        }
        if (i < _input.length && (_input[i] == '"' || _input[i] == "'")) {
          final quote = _input[i];
          final close = _input.indexOf(quote, i + 1);
          value = _input.substring(i + 1, close < 0 ? _input.length : close);
          i = close < 0 ? _input.length : close + 1;
        } else {
          final valueStart = i;
          while (i < _input.length && !_isWhitespace(_input.codeUnitAt(i)) && _input.codeUnitAt(i) != 0x3e) {
            i++;
          }
          value = _input.substring(valueStart, i);
        }
      }
      if (name.isNotEmpty) attributes.putIfAbsent(name, () => decodeEntities(value, inAttribute: true));
    }
    return (attributes, selfClosing, _input.length);
  }

  void _startTag(String name, Map<String, String> attributes, bool selfClosing) {
    switch (name) {
      case 'html':
        _merge(_html, attributes);
        return;
      case 'head':
        _merge(_head, attributes);
        return;
      case 'body':
        _merge(_body, attributes);
        _switchToBody();
        return;
    }
    if (!_inBody && !_headTags.contains(name)) _switchToBody();
    if (_inBody) _closeImplied(name);
    final element = HtmlElement(name, attributes);
    _current.append(element);
    if (_rawText.contains(name) || _escapableRawText.contains(name)) {
      _rawContents(element);
      return;
    }
    // Jsoup closes any `<tag/>` at once, not only void elements.
    if (voidTags.contains(name) || selfClosing) return;
    _stack.add(element);
  }

  /// A repeated `<html>`, `<head>` or `<body>` only adds attributes the element lacks.
  static void _merge(HtmlElement element, Map<String, String> attributes) =>
      attributes.forEach((name, value) => element.attributes.putIfAbsent(name, () => value));

  void _rawContents(HtmlElement element) {
    final close = _lowerInput.indexOf('</${element.tag}', _pos);
    final end = close < 0 ? _input.length : close;
    final contents = _input.substring(_pos, end);
    if (contents.isNotEmpty) {
      element.append(
        _escapableRawText.contains(element.tag) ? HtmlText(decodeEntities(contents)) : HtmlData(contents),
      );
    }
    if (close < 0) {
      _pos = _input.length;
    } else {
      final gt = _input.indexOf('>', close);
      _pos = gt < 0 ? _input.length : gt + 1;
    }
  }

  void _closeImplied(String name) {
    if (_closesP.contains(name)) _closeInScope('p', const {});
    final rule = _impliedEnds[name];
    if (rule == null) return;
    final (closes, stops) = rule;
    for (var i = _stack.length - 1; i > 0; i--) {
      final tag = _stack[i].tag;
      if (closes.contains(tag)) {
        _stack.removeRange(i, _stack.length);
        return;
      }
      if (stops.contains(tag) || _scopeBoundaries.contains(tag)) return;
    }
  }

  /// Pops up to and including the open [tag] element, unless a scope boundary (or [stops]) comes first.
  bool _closeInScope(String tag, Set<String> stops) {
    for (var i = _stack.length - 1; i > 0; i--) {
      final open = _stack[i].tag;
      if (open == tag) {
        _stack.removeRange(i, _stack.length);
        return true;
      }
      if (_scopeBoundaries.contains(open) || stops.contains(open)) return false;
    }
    return false;
  }

  void _endTag(String name) {
    switch (name) {
      case 'html' || 'body' || 'head':
        return;
      case 'br':
        _startTag('br', {}, false);
        return;
    }
    // An end tag closes the nearest open element of that name; a stray one is ignored.
    for (var i = _stack.length - 1; i > 0; i--) {
      if (_stack[i].tag == name) {
        _stack.removeRange(i, _stack.length);
        return;
      }
    }
  }

  static bool _isLetter(int c) => (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a);
  static bool _isWhitespace(int c) => c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0c || c == 0x0d;
  static bool _isNameEnd(int c) => _isWhitespace(c) || c == 0x3e || c == 0x2f;
}

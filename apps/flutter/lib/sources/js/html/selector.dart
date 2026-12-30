import 'dom.dart';

/// Jsoup's CSS selector dialect, which the JS sources' selectors were written in: the CSS combinators and attribute
/// operators (with Jsoup's case-insensitive values and `[attr~=regex]`), `:has`, `:not`, `:is`, `:contains`,
/// `:containsOwn`, `:containsData`, `:containsWholeText`, `:matches`, `:matchesOwn`, `:lt`/`:gt`/`:eq`, the
/// structural pseudo-classes and `> child` / `:has(> child)` relative selectors.
///
/// As in Jsoup, [select] considers the context element itself and returns matches in document order.
List<HtmlElement> select(HtmlElement root, String css) {
  final selector = Selector.parse(css);
  return [
    if (selector.matches(root, root)) root,
    for (final element in root.descendants)
      if (selector.matches(root, element)) element,
  ];
}

HtmlElement? selectFirst(HtmlElement root, String css) {
  final selector = Selector.parse(css);
  if (selector.matches(root, root)) return root;
  for (final element in root.descendants) {
    if (selector.matches(root, element)) return element;
  }
  return null;
}

class SelectorException extends FormatException {
  const SelectorException(super.message, String super.source);
}

typedef _Test = bool Function(HtmlElement root, HtmlElement element);

/// A parsed selector group (`a, b`).
class Selector {
  Selector._(this._alternatives);

  final List<_Complex> _alternatives;

  static final _cache = <String, Selector>{};

  static Selector parse(String css) {
    final cached = _cache[css];
    if (cached != null) return cached;
    final selector = _Parser(css).group();
    if (_cache.length > 512) _cache.clear();
    return _cache[css] = selector;
  }

  /// Whether [element] matches, with [root] as the context element (`:scope`, the limit for ancestor searches).
  bool matches(HtmlElement root, HtmlElement element) => _alternatives.any((c) => c.matches(root, element));

  /// True for `+ a` / `~ a`, which can only match a sibling of the context element.
  bool get _pointsAtSiblings => _alternatives.any((c) => c.leading == _Combinator.adjacent || c.leading == _Combinator.sibling);
}

enum _Combinator { descendant, child, adjacent, sibling }

/// Compounds right to left, each with the combinator that joins it to the one on its left.
class _Complex {
  _Complex(this.compounds, this.combinators, this.leading);
  final List<_Test> compounds;
  final List<_Combinator> combinators;

  /// The combinator of a relative selector (`> a`), null otherwise.
  final _Combinator? leading;

  bool matches(HtmlElement root, HtmlElement element) => _match(root, element, compounds.length - 1);

  bool _match(HtmlElement root, HtmlElement element, int index) {
    if (!compounds[index](root, element)) return false;
    if (index == 0) return true;
    switch (combinators[index - 1]) {
      case _Combinator.child:
        final parent = element.parent;
        return parent != null && _match(root, parent, index - 1);
      case _Combinator.descendant:
        if (identical(element, root)) return false;
        for (var parent = element.parent; parent != null; parent = parent.parent) {
          if (_match(root, parent, index - 1)) return true;
          if (identical(parent, root)) break;
        }
        return false;
      case _Combinator.adjacent:
        final previous = element.previousElementSibling;
        return previous != null && _match(root, previous, index - 1);
      case _Combinator.sibling:
        for (var previous = element.previousElementSibling; previous != null;) {
          if (_match(root, previous, index - 1)) return true;
          previous = previous.previousElementSibling;
        }
        return false;
    }
  }
}

class _Parser {
  _Parser(this.css);
  final String css;
  int pos = 0;

  Never _fail(String message) => throw SelectorException('Could not parse query "$css": $message', css);

  Selector group() {
    final alternatives = <_Complex>[_complex()];
    _skipSpace();
    while (_peek(',')) {
      pos++;
      alternatives.add(_complex());
      _skipSpace();
    }
    if (pos < css.length) _fail('unexpected "${css[pos]}"');
    return Selector._(alternatives);
  }

  _Complex _complex() {
    _skipSpace();
    final compounds = <_Test>[];
    final combinators = <_Combinator>[];
    // A leading combinator is relative to the context element (`> a`, `:has(> a)`).
    final leading = _combinator();
    if (leading != null) {
      compounds.add((root, element) => identical(root, element));
      combinators.add(leading);
      _skipSpace();
    }
    compounds.add(_compound());
    while (true) {
      final hadSpace = _skipSpace();
      if (pos >= css.length || _peek(',') || _peek(')')) break;
      final combinator = _combinator() ?? (hadSpace ? _Combinator.descendant : _fail('expected a combinator'));
      _skipSpace();
      combinators.add(combinator);
      compounds.add(_compound());
    }
    return _Complex(compounds, combinators, leading);
  }

  _Combinator? _combinator() {
    if (pos >= css.length) return null;
    final c = css[pos];
    final combinator = switch (c) {
      '>' => _Combinator.child,
      '+' => _Combinator.adjacent,
      '~' => _Combinator.sibling,
      _ => null,
    };
    if (combinator != null) pos++;
    return combinator;
  }

  _Test _compound() {
    final tests = <_Test>[];
    var universal = false;
    if (css.startsWith('*|', pos)) {
      pos += 2; // any namespace: Jsoup matches the plain name
    }
    if (_peek('*')) {
      pos++;
      universal = true;
    } else if (pos < css.length && _isIdentStart(css.codeUnitAt(pos))) {
      var tag = _identifier().toLowerCase();
      if (_peek('|')) {
        // `ns|tag` is the element Jsoup names `ns:tag`.
        pos++;
        tag = '$tag:${_identifier().toLowerCase()}';
      }
      tests.add((_, e) => e.tag == tag);
    }
    while (pos < css.length) {
      final c = css[pos];
      if (c == '#') {
        pos++;
        final id = _identifier();
        tests.add((_, e) => e.id == id);
      } else if (c == '.') {
        pos++;
        final name = _identifier();
        tests.add((_, e) => e.hasClass(name));
      } else if (c == '[') {
        tests.add(_attribute());
      } else if (c == ':') {
        tests.add(_pseudo());
      } else {
        break;
      }
    }
    if (tests.isEmpty) {
      if (universal) return (_, _) => true;
      _fail(pos < css.length ? 'unexpected "${css[pos]}"' : 'missing selector');
    }
    if (tests.length == 1) return tests.single;
    return (root, e) => tests.every((t) => t(root, e));
  }

  _Test _attribute() {
    pos++; // [
    _skipSpace();
    final prefix = _peek('^');
    if (prefix) pos++;
    final name = _identifier().toLowerCase();
    _skipSpace();
    if (prefix) {
      _expect(']');
      return (_, e) => e.attributes.keys.any((k) => k.startsWith(name));
    }
    if (_peek(']')) {
      pos++;
      return (_, e) => e.hasAttr(name);
    }
    final operator = RegExp(r'[!^$*~|]?=').matchAsPrefix(css, pos)?.group(0) ?? _fail('bad attribute operator');
    pos += operator.length;
    _skipSpace();
    final raw = _attributeValue();
    _skipSpace();
    _expect(']');
    if (operator == '~=') {
      final pattern = _regex(raw);
      return (_, e) => e.hasAttr(name) && pattern.hasMatch(e.attr(name));
    }
    final value = raw.trim().toLowerCase();
    return switch (operator) {
      '=' => (_, e) => e.hasAttr(name) && e.attr(name).trim().toLowerCase() == value,
      '!=' => (_, e) => e.attr(name).toLowerCase() != value,
      '^=' => (_, e) => e.hasAttr(name) && e.attr(name).toLowerCase().startsWith(value),
      r'$=' => (_, e) => e.hasAttr(name) && e.attr(name).toLowerCase().endsWith(value),
      '*=' => (_, e) => e.hasAttr(name) && e.attr(name).toLowerCase().contains(value),
      '|=' => (_, e) {
          final actual = e.attr(name).toLowerCase();
          return e.hasAttr(name) && (actual == value || actual.startsWith('$value-'));
        },
      _ => _fail('bad attribute operator $operator'),
    };
  }

  String _attributeValue() {
    if (_peek('"') || _peek("'")) {
      final quote = css[pos];
      final close = css.indexOf(quote, pos + 1);
      if (close < 0) _fail('unclosed quote');
      final value = css.substring(pos + 1, close);
      pos = close + 1;
      return value;
    }
    // Unquoted: up to the closing bracket (Jsoup allows regex characters here).
    final start = pos;
    var depth = 0;
    while (pos < css.length) {
      final c = css[pos];
      if (c == '\\') {
        pos += 2;
        continue;
      }
      if (c == '[' || c == '(') depth++;
      if (c == ')') depth--;
      if (c == ']') {
        if (depth == 0) break;
        depth--;
      }
      pos++;
    }
    return css.substring(start, pos).trim();
  }

  _Test _pseudo() {
    pos++; // :
    final name = _identifier().toLowerCase();
    String? argument;
    if (_peek('(')) argument = _balanced();
    String arg() => argument ?? _fail(':$name needs an argument');
    String text() => _unquote(arg());
    int number() => int.tryParse(arg().trim()) ?? _fail(':$name needs a number');
    Selector inner() => _Parser(arg()).group();
    switch (name) {
      case 'has':
        final selector = inner();
        if (selector._pointsAtSiblings) return (_, e) => _hasSibling(selector, e);
        return (_, e) => e.descendants.any((d) => selector.matches(e, d));
      case 'not':
        final selector = inner();
        return (root, e) => !selector.matches(root, e);
      case 'is' || 'matches-any' || 'where':
        final selector = inner();
        return (root, e) => selector.matches(root, e);
      case 'contains':
        final wanted = normaliseWhitespace(text()).toLowerCase();
        return (_, e) => e.text().toLowerCase().contains(wanted);
      case 'containsown':
        final wanted = normaliseWhitespace(text()).toLowerCase();
        return (_, e) => e.ownText().toLowerCase().contains(wanted);
      case 'containsdata':
        final wanted = text().toLowerCase();
        return (_, e) => e.data().toLowerCase().contains(wanted);
      case 'containswholetext':
        final wanted = text();
        return (_, e) => e.wholeText().contains(wanted);
      case 'containswholeowntext':
        final wanted = text();
        return (_, e) => e.wholeOwnText().contains(wanted);
      case 'matches':
        final pattern = _regex(arg());
        return (_, e) => pattern.hasMatch(e.text());
      case 'matchesown':
        final pattern = _regex(arg());
        return (_, e) => pattern.hasMatch(e.ownText());
      case 'matcheswholetext':
        final pattern = _regex(arg());
        return (_, e) => pattern.hasMatch(e.wholeText());
      case 'matcheswholeowntext':
        final pattern = _regex(arg());
        return (_, e) => pattern.hasMatch(e.wholeOwnText());
      case 'lt':
        final n = number();
        return (root, e) => !identical(root, e) && e.siblingIndex < n;
      case 'gt':
        final n = number();
        return (root, e) => !identical(root, e) && e.siblingIndex > n;
      case 'eq':
        final n = number();
        return (_, e) => e.siblingIndex == n;
      case 'root':
        return (root, e) => identical(e, root is HtmlDocument ? root.children.firstOrNull : root);
      case 'scope':
        return (root, e) => identical(e, root);
      case 'empty':
        return (_, e) => e.nodes.every((n) => n is HtmlComment || (n is HtmlText && n.text.trim().isEmpty));
      case 'first-child':
        return (_, e) => _inElement(e) && identical(e.parent!.children.first, e);
      case 'last-child':
        return (_, e) => _inElement(e) && identical(e.parent!.children.last, e);
      case 'only-child':
        return (_, e) => _inElement(e) && e.parent!.children.length == 1;
      case 'first-of-type':
        return (_, e) => _inElement(e) && identical(_ofType(e).first, e);
      case 'last-of-type':
        return (_, e) => _inElement(e) && identical(_ofType(e).last, e);
      case 'only-of-type':
        return (_, e) => _inElement(e) && _ofType(e).length == 1;
      case 'nth-child' || 'nth-last-child' || 'nth-of-type' || 'nth-last-of-type':
        final (a, b) = _nth(arg());
        final last = name.contains('last');
        final ofType = name.endsWith('of-type');
        return (_, e) {
          if (!_inElement(e)) return false;
          final siblings = ofType ? _ofType(e) : e.parent!.children.toList();
          final index = last ? siblings.length - siblings.indexOf(e) : siblings.indexOf(e) + 1;
          if (a == 0) return index == b;
          return (index - b) * a >= 0 && (index - b) % a == 0;
        };
      default:
        _fail('unknown pseudo selector :$name');
    }
  }

  /// `:has(+ a)` / `:has(~ a)`: a relative selector that points at a following sibling.
  static bool _hasSibling(Selector selector, HtmlElement e) {
    for (var next = e.nextElementSibling; next != null; next = next.nextElementSibling) {
      if (selector.matches(e, next)) return true;
    }
    return false;
  }

  /// Jsoup: structural pseudo-classes need a parent that is an element, not the document.
  static bool _inElement(HtmlElement e) => e.parent != null && e.parent is! HtmlDocument;

  static List<HtmlElement> _ofType(HtmlElement e) => e.parent!.children.where((s) => s.tag == e.tag).toList();

  (int, int) _nth(String raw) {
    final text = raw.replaceAll(' ', '').toLowerCase();
    if (text == 'odd') return (2, 1);
    if (text == 'even') return (2, 0);
    final match = RegExp(r'^([+-]?\d*)n([+-]\d+)?$').firstMatch(text);
    if (match != null) {
      final a = switch (match.group(1)!) { '' || '+' => 1, '-' => -1, final v => int.parse(v) };
      return (a, int.parse(match.group(2) ?? '0'));
    }
    return (0, int.tryParse(text) ?? _fail('bad nth expression $raw'));
  }

  String _balanced() {
    pos++; // (
    final start = pos;
    var depth = 1;
    String? quote;
    while (pos < css.length) {
      final c = css[pos];
      if (c == '\\') {
        pos += 2;
        continue;
      }
      if (quote != null) {
        if (c == quote) quote = null;
      } else if (c == '"' || c == "'") {
        quote = c;
      } else if (c == '(') {
        depth++;
      } else if (c == ')') {
        depth--;
        if (depth == 0) {
          final inner = css.substring(start, pos);
          pos++;
          return inner;
        }
      }
      pos++;
    }
    _fail('unbalanced parentheses');
  }

  /// Text without surrounding quotes and, unless [keepEscapes] (regexes), without backslash escapes.
  static String _unquote(String text, {bool keepEscapes = false}) {
    final t = text.trim();
    if (t.length >= 2 && (t[0] == '"' || t[0] == "'") && t[t.length - 1] == t[0]) return t.substring(1, t.length - 1);
    return keepEscapes ? t : t.replaceAllMapped(RegExp(r'\\(.)'), (m) => m.group(1)!);
  }

  /// A Java regex as Jsoup takes it; leading inline flags such as `(?i)` become Dart options.
  RegExp _regex(String source) {
    var pattern = _unquote(source, keepEscapes: true);
    var caseSensitive = true;
    var multiLine = false;
    var dotAll = false;
    final flags = RegExp(r'^\(\?([imsux]+)\)').firstMatch(pattern);
    if (flags != null) {
      final set = flags.group(1)!;
      caseSensitive = !set.contains('i');
      multiLine = set.contains('m');
      dotAll = set.contains('s');
      pattern = pattern.substring(flags.end);
    }
    try {
      return RegExp(pattern, caseSensitive: caseSensitive, multiLine: multiLine, dotAll: dotAll);
    } on FormatException catch (e) {
      _fail('bad regex: ${e.message}');
    }
  }

  String _identifier() {
    final out = StringBuffer();
    while (pos < css.length) {
      final c = css.codeUnitAt(pos);
      if (c == 0x5c && pos + 1 < css.length) {
        out.write(css[pos + 1]);
        pos += 2;
      } else if (_isIdentChar(c)) {
        out.writeCharCode(c);
        pos++;
      } else {
        break;
      }
    }
    if (out.isEmpty) _fail('expected a name at ${pos < css.length ? '"${css[pos]}"' : 'end'}');
    return out.toString();
  }

  static bool _isIdentStart(int c) => _isIdentChar(c) || c == 0x5c;

  static bool _isIdentChar(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5a) ||
      (c >= 0x61 && c <= 0x7a) ||
      c == 0x2d ||
      c == 0x5f ||
      c >= 0x80;

  bool _peek(String c) => pos < css.length && css[pos] == c;

  void _expect(String c) {
    if (!_peek(c)) _fail('expected "$c"');
    pos++;
  }

  bool _skipSpace() {
    final start = pos;
    while (pos < css.length && ' \t\n\r\f'.contains(css[pos])) {
      pos++;
    }
    return pos > start;
  }
}

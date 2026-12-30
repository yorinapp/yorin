// Cue and block text to segments (tags as `⟦n⟧` placeholders) and back. Contract:
// contracts/fixtures/translation/README.md, "Common rules" and "Segments". Same functions as iOS TranslationCore,
// Android yorin.core.translation and desktop yorin-translate.

/// The contract's whitespace set (not Dart's `trim`).
bool isTranslationWs(int c) =>
    c == 0x09 ||
    c == 0x0A ||
    c == 0x0B ||
    c == 0x0C ||
    c == 0x0D ||
    c == 0x20 ||
    c == 0xA0 ||
    c == 0x3000 ||
    c == 0xFEFF;

/// Trims the contract's whitespace from both ends.
String translationTrim(String s) {
  final u = s.runes.toList();
  var a = 0;
  var b = u.length;
  while (a < b && isTranslationWs(u[a])) {
    a++;
  }
  while (b > a && isTranslationWs(u[b - 1])) {
    b--;
  }
  return String.fromCharCodes(u, a, b);
}

/// `\r\n` and lone `\r` become `\n`.
String normalizeNewlines(String s) => s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// Length in Unicode code points.
int codePointLength(String s) => s.runes.length;

/// What a raw text is: a subtitle cue (`srt`, `vtt`, `ass`), a novel block (`html`) or balloon text (`plain`).
enum TranslationFormat {
  srt,
  vtt,
  ass,
  html,
  plain;

  static TranslationFormat? of(String name) {
    if (name == 'ssa') return ass;
    for (final f in values) {
      if (f.name == name) return f;
    }
    return null;
  }

  /// How a `\n` of segment text is written back.
  String get lineBreak => switch (this) {
    ass => r'\N',
    html => '<br>',
    _ => '\n',
  };
}

/// The text a translator sees with what goes around it.
class TranslationSegment {
  const TranslationSegment({this.text = '', this.prefix = '', this.suffix = '', this.tags = const []});

  final String text;
  final String prefix;
  final String suffix;
  final List<String> tags;

  @override
  bool operator ==(Object other) =>
      other is TranslationSegment &&
      other.text == text &&
      other.prefix == prefix &&
      other.suffix == suffix &&
      _listEquals(other.tags, tags);

  @override
  int get hashCode => Object.hash(text, prefix, suffix, Object.hashAll(tags));

  @override
  String toString() => 'TranslationSegment(text: $text, prefix: $prefix, suffix: $suffix, tags: $tags)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

const placeholderOpen = 0x27E6;
const placeholderClose = 0x27E7;

enum _Kind { text, tag, lineBreak }

class _Unit {
  const _Unit(this.kind, this.raw, this.ch);
  final _Kind kind;
  final String raw;
  final int ch;
}

const _entities = <(String, int)>[
  ('&amp;', 0x26),
  ('&lt;', 0x3C),
  ('&gt;', 0x3E),
  ('&quot;', 0x22),
  ('&#39;', 0x27),
  ('&apos;', 0x27),
  ('&nbsp;', 0xA0),
];

int _lower(int c) => c >= 65 && c <= 90 ? c + 32 : c;
bool _asciiLetter(int c) => (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
bool _asciiDigit(int c) => c >= 48 && c <= 57;

bool _startsAt(List<int> s, int i, String pat, {bool ci = false}) {
  final p = pat.runes.toList();
  if (i + p.length > s.length) return false;
  for (var k = 0; k < p.length; k++) {
    final c = ci ? _lower(s[i + k]) : s[i + k];
    if (c != p[k]) return false;
  }
  return true;
}

bool _nameEnds(List<int> s, int k) =>
    k < s.length && (s[k] == 0x3E || s[k] == 0x20 || s[k] == 0x09 || s[k] == 0x0A || s[k] == 0x2F);

List<int> _removeElement(List<int> s, String name) {
  final open = '<$name';
  final close = '</$name>';
  final out = <int>[];
  var i = 0;
  while (i < s.length) {
    if (_startsAt(s, i, open, ci: true) && _nameEnds(s, i + open.length)) {
      var j = i + open.length;
      var end = -1;
      while (j < s.length) {
        if (_startsAt(s, j, close, ci: true)) {
          end = j + close.length;
          break;
        }
        j++;
      }
      if (end >= 0) {
        i = end;
        continue;
      }
      out.addAll(s.sublist(i));
      return out;
    }
    out.add(s[i]);
    i++;
  }
  return out;
}

List<int> _removeTag(List<int> s, String name) {
  final out = <int>[];
  var i = 0;
  outer:
  while (i < s.length) {
    if (s[i] == 0x3C) {
      for (final pre in ['<$name', '</$name']) {
        final k = i + pre.length;
        if (_startsAt(s, i, pre, ci: true) && _nameEnds(s, k)) {
          for (var e = k; e < s.length; e++) {
            if (s[e] == 0x3E) {
              i = e + 1;
              continue outer;
            }
          }
        }
      }
    }
    out.add(s[i]);
    i++;
  }
  return out;
}

int _indexOf(List<int> s, int c, int from) {
  for (var i = from; i < s.length; i++) {
    if (s[i] == c) return i;
  }
  return -1;
}

List<_Unit> _tokenize(String raw, TranslationFormat format) {
  var s = raw.runes.toList();
  if (format == TranslationFormat.html) {
    s = _removeElement(s, 'rt');
    s = _removeElement(s, 'rp');
    s = _removeTag(s, 'ruby');
  }
  final n = s.length;
  final units = <_Unit>[];
  String slice(int a, int b) => String.fromCharCodes(s, a, b);
  var i = 0;
  while (i < n) {
    final c = s[i];
    switch (format) {
      case TranslationFormat.srt || TranslationFormat.vtt:
        if (c == 0x0A) {
          units.add(const _Unit(_Kind.lineBreak, '\n', 0x0A));
          i++;
          continue;
        }
        if (c == 0x3C && i + 1 < n && (_asciiLetter(s[i + 1]) || s[i + 1] == 0x2F || _asciiDigit(s[i + 1]))) {
          var e = i + 1;
          while (e < n && s[e] != 0x3C && s[e] != 0x3E && s[e] != 0x0A) {
            e++;
          }
          if (e < n && s[e] == 0x3E) {
            units.add(_Unit(_Kind.tag, slice(i, e + 1), 0));
            i = e + 1;
            continue;
          }
        }
        if (c == 0x7B && i + 1 < n && s[i + 1] == 0x5C) {
          var e = i + 1;
          while (e < n && s[e] != 0x7B && s[e] != 0x7D && s[e] != 0x0A) {
            e++;
          }
          if (e < n && s[e] == 0x7D) {
            units.add(_Unit(_Kind.tag, slice(i, e + 1), 0));
            i = e + 1;
            continue;
          }
        }
      case TranslationFormat.ass:
        if (c == 0x7B) {
          var e = i + 1;
          while (e < n && s[e] != 0x7B && s[e] != 0x7D) {
            e++;
          }
          if (e < n && s[e] == 0x7D) {
            units.add(_Unit(_Kind.tag, slice(i, e + 1), 0));
            i = e + 1;
            continue;
          }
        }
        if (c == 0x5C && i + 1 < n) {
          final d = s[i + 1];
          if (d == 0x4E) {
            units.add(const _Unit(_Kind.lineBreak, r'\N', 0x0A));
            i += 2;
            continue;
          }
          if (d == 0x6E || d == 0x68) {
            units.add(_Unit(_Kind.tag, slice(i, i + 2), 0));
            i += 2;
            continue;
          }
        }
        if (c == 0x0A) {
          units.add(const _Unit(_Kind.lineBreak, '\n', 0x0A));
          i++;
          continue;
        }
      case TranslationFormat.html:
        if (c == 0x3C) {
          final e = _indexOf(s, 0x3E, i + 1);
          final lt = _indexOf(s, 0x3C, i + 1);
          if (e > i + 1 && (lt < 0 || lt > e)) {
            final tag = slice(i, e + 1);
            final inner = translationTrim(
              String.fromCharCodes(s.sublist(i + 1, e).where((x) => x != 0x20).map(_lower)),
            );
            units.add(inner == 'br' || inner == 'br/' ? _Unit(_Kind.lineBreak, tag, 0x0A) : _Unit(_Kind.tag, tag, 0));
            i = e + 1;
            continue;
          }
        }
        if (c == 0x26) {
          final hit = _entities.where((en) => _startsAt(s, i, en.$1)).firstOrNull;
          if (hit != null) {
            units.add(_Unit(_Kind.text, hit.$1, hit.$2));
            i += hit.$1.length;
            continue;
          }
        }
        if (c == 0x0A) {
          units.add(const _Unit(_Kind.text, '\n', 0x20));
          i++;
          continue;
        }
      case TranslationFormat.plain:
        if (c == 0x0A) {
          units.add(const _Unit(_Kind.lineBreak, '\n', 0x0A));
          i++;
          continue;
        }
    }
    units.add(_Unit(_Kind.text, String.fromCharCode(c), c));
    i++;
  }
  return units;
}

bool _isDrawing(List<_Unit> units) => units.any((u) {
  if (u.kind != _Kind.tag || !u.raw.startsWith('{')) return false;
  final c = u.raw.runes.toList();
  for (var k = 0; k + 2 < c.length; k++) {
    if (c[k] == 0x5C && c[k + 1] == 0x70 && c[k + 2] >= 0x31 && c[k + 2] <= 0x39) return true;
  }
  return false;
});

/// One cue or block to a segment.
TranslationSegment protectSegment(String raw, TranslationFormat format) {
  final units = _tokenize(raw, format);
  if (format == TranslationFormat.ass && _isDrawing(units)) return TranslationSegment(prefix: raw);
  bool edge(_Unit u) => u.kind != _Kind.text || isTranslationWs(u.ch);
  var a = 0;
  var b = units.length;
  while (a < b && edge(units[a])) {
    a++;
  }
  while (b > a && edge(units[b - 1])) {
    b--;
  }
  final prefix = units.sublist(0, a).map((u) => u.raw).join();
  final suffix = units.sublist(b).map((u) => u.raw).join();
  final text = StringBuffer();
  final tags = <String>[];
  var i = a;
  while (i < b) {
    if (units[i].kind == _Kind.tag) {
      final run = StringBuffer();
      while (i < b && units[i].kind == _Kind.tag) {
        run.write(units[i].raw);
        i++;
      }
      tags.add(run.toString());
      text
        ..writeCharCode(placeholderOpen)
        ..write(tags.length)
        ..writeCharCode(placeholderClose);
      continue;
    }
    text.writeCharCode(units[i].ch);
    i++;
  }
  if (text.isEmpty) return TranslationSegment(prefix: prefix + suffix);
  return TranslationSegment(text: text.toString(), prefix: prefix, suffix: suffix, tags: tags);
}

List<(int, int, int)> _placeholders(List<int> t) {
  final out = <(int, int, int)>[];
  var i = 0;
  while (true) {
    final j = _indexOf(t, placeholderOpen, i);
    if (j < 0) return out;
    var k = j + 1;
    while (k < t.length && isTranslationWs(t[k])) {
      k++;
    }
    final d = k;
    while (k < t.length && _asciiDigit(t[k])) {
      k++;
    }
    final digits = String.fromCharCodes(t, d, k);
    while (k < t.length && isTranslationWs(t[k])) {
      k++;
    }
    if (digits.isNotEmpty && k < t.length && t[k] == placeholderClose) {
      out.add((j, k + 1, int.tryParse(digits) ?? 1 << 53));
      i = k + 1;
    } else {
      i = j + 1;
    }
  }
}

String _htmlEscape(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('\u00A0', '&nbsp;');

/// A translation back into the cue or block's raw form.
String restoreSegment(TranslationSegment segment, String translated, TranslationFormat format) {
  if (segment.text.isEmpty) return segment.prefix + segment.suffix;
  var t = translationTrim(normalizeNewlines(translated))
      .split('\n')
      .where((l) => translationTrim(l).isNotEmpty)
      .join('\n');
  if (t.isEmpty) t = segment.text;
  final chars = t.runes.toList();
  final found = _placeholders(chars);
  final count = segment.tags.length;
  var complete = true;
  for (var id = 1; id <= count; id++) {
    if (!found.any((p) => p.$3 == id)) complete = false;
  }
  String emit(int a, int b) {
    var s = String.fromCharCodes(chars, a, b);
    if (format == TranslationFormat.html) s = _htmlEscape(s);
    return s.replaceAll('\n', format.lineBreak);
  }

  final out = StringBuffer();
  final used = <int>{};
  var pos = 0;
  for (final (s, e, id) in found) {
    out.write(emit(pos, s));
    if (complete && id >= 1 && id <= count && used.add(id)) out.write(segment.tags[id - 1]);
    pos = e;
  }
  out.write(emit(pos, chars.length));
  return '${segment.prefix}$out${segment.suffix}';
}

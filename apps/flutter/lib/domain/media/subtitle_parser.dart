/// SRT, WebVTT and ASS/SSA (basics) parsing (port of `MediaCore/SubtitleParser.swift`). Cues without text are
/// dropped.
library;

import 'media_text.dart';
import 'subtitle_encoding.dart';
import 'subtitle_files.dart';

enum SubtitleFormat { srt, vtt, ass }

/// One cue. `text` keeps only `<i>` and `<b>` markup, lines separated by `\n`. `top` is set by `{\an7-9}`, legacy
/// `{\a5-7}` or a WebVTT `line:` setting in the upper half.
class SubtitleCue {
  const SubtitleCue({required this.startMs, required this.endMs, required this.text, this.top = false});

  final int startMs;
  final int endMs;
  final String text;
  final bool top;

  @override
  bool operator ==(Object other) =>
      other is SubtitleCue && other.startMs == startMs && other.endMs == endMs && other.text == text && other.top == top;

  @override
  int get hashCode => Object.hash(startMs, endMs, text, top);

  @override
  String toString() => 'SubtitleCue($startMs–$endMs, ${top ? 'top, ' : ''}"$text")';
}

class SubtitleDocument {
  const SubtitleDocument({required this.format, required this.cues});

  final SubtitleFormat format;

  /// Sorted by start time; cues with equal starts keep file order.
  final List<SubtitleCue> cues;
}

abstract final class SubtitleParser {
  static SubtitleDocument parseBytes(List<int> data) => parse(SubtitleEncoding.decode(data));

  static SubtitleDocument parse(String raw) {
    final text = normalizeNewlines(raw);
    // MicroDVD `.sub` (frame based) is read as SRT cues.
    if (SubtitleFiles.isMicroDvd(text)) {
      return SubtitleDocument(format: SubtitleFormat.srt, cues: sortStable(SubtitleFiles.parseMicroDvd(text)));
    }
    final format = detectFormat(text);
    final cues = switch (format) {
      SubtitleFormat.ass => AssParser.parse(text),
      SubtitleFormat.srt || SubtitleFormat.vtt => _parseBlocks(text, isVtt: format == SubtitleFormat.vtt),
    };
    return SubtitleDocument(format: format, cues: sortStable(cues));
  }

  static SubtitleFormat detectFormat(String text) {
    var start = 0;
    while (start < text.length) {
      final c = text.codeUnitAt(start);
      if (c == 0xFEFF || _isWhitespaceUnit(c)) {
        start++;
      } else {
        break;
      }
    }
    if (text.startsWith('WEBVTT', start)) return SubtitleFormat.vtt;
    final lower = text.toLowerCase();
    if (lower.contains('[script info]') || lower.contains('[events]')) return SubtitleFormat.ass;
    return SubtitleFormat.srt;
  }

  static bool _isWhitespaceUnit(int c) =>
      c == 0x20 || (c >= 0x09 && c <= 0x0D) || c == 0x85 || c == 0xA0 || c == 0x1680 ||
      (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029 || c == 0x202F || c == 0x205F || c == 0x3000;

  static bool _isBlank(String line) {
    for (final c in line.codeUnits) {
      if (!_isWhitespaceUnit(c)) return false;
    }
    return true;
  }

  // MARK: SRT / WebVTT

  static List<SubtitleCue> _parseBlocks(String text, {required bool isVtt}) {
    final offset = isVtt ? timestampMapOffset(text) : 0;
    final cues = <SubtitleCue>[];
    final block = <String>[];
    void flush() {
      try {
        final timing = block.indexWhere((l) => l.contains('-->'));
        if (timing < 0) return;
        if (isVtt && block.isNotEmpty) {
          final first = block.first;
          if (first.startsWith('NOTE') || first.startsWith('STYLE') || first.startsWith('REGION')) return;
        }
        final parts = block[timing].split('-->');
        if (parts.length < 2) return;
        final start = parseTimestamp(trimSpaces(parts[0]));
        if (start == null) return;
        final right = parts[1].split(RegExp('[ \t]')).where((p) => p.isNotEmpty).toList();
        if (right.isEmpty) return;
        final end = parseTimestamp(right.first);
        if (end == null) return;
        final settings = right.sublist(1);
        final body = block.sublist(timing + 1).join('\n');
        final (cleaned, braceTop) = cleanMarkup(body);
        final top = isVtt ? (vttLineIsTop(settings) ?? braceTop) : braceTop;
        if (cleaned.isEmpty) return;
        cues.add(SubtitleCue(startMs: start + offset, endMs: end + offset, text: cleaned, top: top));
      } finally {
        block.clear();
      }
    }

    for (final line in text.split('\n')) {
      if (_isBlank(line)) {
        flush();
      } else {
        block.add(line);
      }
    }
    flush();
    return cues;
  }

  /// `X-TIMESTAMP-MAP=MPEGTS:<90 kHz ticks>,LOCAL:<timestamp>` (either order) shifts every cue by
  /// `MPEGTS / 90 - LOCAL` milliseconds.
  static int timestampMapOffset(String text) {
    const prefix = 'X-TIMESTAMP-MAP=';
    String? line;
    for (final l in text.split('\n')) {
      if (l.startsWith(prefix)) {
        line = l;
        break;
      }
    }
    if (line == null) return 0;
    var mpegts = 0;
    var local = 0;
    for (final pair in line.substring(prefix.length).split(',')) {
      if (pair.isEmpty) continue;
      final trimmed = trimSpaces(pair);
      if (trimmed.startsWith('MPEGTS:')) {
        mpegts = _swiftInt(trimmed.substring(7)) ?? 0;
      } else if (trimmed.startsWith('LOCAL:')) {
        local = parseTimestamp(trimmed.substring(6)) ?? 0;
      }
    }
    return mpegts ~/ 90 - local;
  }

  /// Swift's `Int(String)`: optional sign then ASCII digits only.
  static int? _swiftInt(String text) {
    var digits = text;
    var sign = 1;
    if (digits.startsWith('+') || digits.startsWith('-')) {
      sign = digits.startsWith('-') ? -1 : 1;
      digits = digits.substring(1);
    }
    if (!isAsciiDigits(digits)) return null;
    final value = int.tryParse(digits);
    return value == null ? null : sign * value;
  }

  /// `line:N` counts from the top when N ≥ 0; `line:P%` is top when P < 50.
  static bool? vttLineIsTop(List<String> settings) {
    String? setting;
    for (final s in settings) {
      if (s.startsWith('line:')) {
        setting = s;
        break;
      }
    }
    if (setting == null) return null;
    final value = setting.substring(5).split(',').firstWhere((p) => p.isNotEmpty, orElse: () => '');
    if (value.endsWith('%')) {
      final percent = _swiftDouble(value.substring(0, value.length - 1));
      return percent == null ? null : percent < 50;
    }
    final line = _swiftDouble(value);
    return line == null ? null : line >= 0;
  }

  static double? _swiftDouble(String text) {
    if (text.isEmpty || text.trim() != text) return null;
    return double.tryParse(text);
  }

  /// `[[h:]m:]s[.,]fff` → milliseconds. The fraction is read as a decimal (`.5` is 500 ms, `.05` is 50 ms).
  static int? parseTimestamp(String raw) {
    final parts = raw.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    final secondsPart = parts.last;
    final sep = secondsPart.indexOf(RegExp('[,.]'));
    final secText = sep < 0 ? secondsPart : secondsPart.substring(0, sep);
    if (!isAsciiDigits(secText)) return null;
    final seconds = int.parse(secText);
    var millis = 0;
    if (sep >= 0) {
      var frac = secondsPart.substring(sep + 1);
      if (frac.length > 3) frac = frac.substring(0, 3);
      frac = frac.padRight(3, '0');
      if (!isAsciiDigits(frac)) return null;
      millis = int.parse(frac);
    }
    final minText = parts[parts.length - 2];
    if (!isAsciiDigits(minText)) return null;
    final minutes = int.parse(minText);
    var hours = 0;
    if (parts.length == 3) {
      if (!isAsciiDigits(parts[0])) return null;
      hours = int.parse(parts[0]);
    }
    return ((hours * 60 + minutes) * 60 + seconds) * 1000 + millis;
  }

  /// Drops `{…}` override blocks (reading their alignment) and every HTML-ish tag except `<i>`/`<b>`, decodes the
  /// common entities, trims each line and drops empty ones.
  static (String, bool) cleanMarkup(String raw) {
    var top = false;
    final out = StringBuffer();
    var index = 0;
    while (index < raw.length) {
      final char = raw[index];
      if (char == '{') {
        final close = raw.indexOf('}', index);
        if (close >= 0) {
          final aligned = overrideAlignmentTop(raw.substring(index + 1, close));
          if (aligned != null) top = aligned;
          index = close + 1;
          continue;
        }
      } else if (char == '<') {
        final close = raw.indexOf('>', index);
        if (close >= 0) {
          out.write(_keptTag(raw.substring(index + 1, close)));
          index = close + 1;
          continue;
        }
      }
      out.write(char);
      index++;
    }
    return (tidyLines(_decodeEntities(out.toString())), top);
  }

  static String _keptTag(String body) {
    final closing = body.startsWith('/');
    final rest = closing ? body.substring(1) : body;
    final end = rest.indexOf(RegExp('[. \t]'));
    final name = (end < 0 ? rest : rest.substring(0, end)).toLowerCase();
    if (name != 'i' && name != 'b') return '';
    return closing ? '</$name>' : '<$name>';
  }

  static String _decodeEntities(String text) {
    if (!text.contains('&')) return text;
    return text
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lrm;', '')
        .replaceAll('&rlm;', '')
        .replaceAll('&amp;', '&');
  }

  /// Reads `\anN` (top for 7–9) and legacy SSA `\aN` (top for 5–7) inside one override block. The last one wins;
  /// null when the block sets no alignment.
  static bool? overrideAlignmentTop(String block) {
    bool? result;
    for (final (name, value) in overrideTags(block)) {
      if (name == 'an' && value != null) result = value >= 7 && value <= 9;
      if (name == 'a' && value != null) result = value >= 5 && value <= 7;
    }
    return result;
  }

  /// `\name<digits>` pairs in an override block (`\an8` → ("an", 8), `\pos(…)` → ("pos", null)).
  static List<(String, int?)> overrideTags(String block) {
    final tags = <(String, int?)>[];
    var index = 0;
    while (true) {
      final slash = block.indexOf('\\', index);
      if (slash < 0) break;
      var cursor = slash + 1;
      final nameStart = cursor;
      while (cursor < block.length && _isAsciiLetter(block.codeUnitAt(cursor))) {
        cursor++;
      }
      final name = block.substring(nameStart, cursor).toLowerCase();
      final digitStart = cursor;
      while (cursor < block.length && isAsciiDigit(block.codeUnitAt(cursor))) {
        cursor++;
      }
      final digits = block.substring(digitStart, cursor);
      tags.add((name, digits.isEmpty ? null : int.tryParse(digits)));
      index = cursor;
    }
    return tags;
  }

  static bool _isAsciiLetter(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  static String tidyLines(String text) =>
      text.split('\n').map(trimSpaces).where((l) => l.isNotEmpty).join('\n');

  static String normalizeNewlines(String text) {
    var result = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (result.startsWith('﻿')) result = result.substring(1);
    return result;
  }

  static List<SubtitleCue> sortStable(List<SubtitleCue> cues) =>
      stableSorted(cues, (a, b) => a.startMs.compareTo(b.startMs));
}

/// ASS/SSA `[Events]` reader: `Dialogue:` lines laid out by the section's `Format:` line.
abstract final class AssParser {
  static const _defaultFormat = [
    'layer', 'start', 'end', 'style', 'name', 'marginl', 'marginr', 'marginv', 'effect', 'text', //
  ];

  static List<SubtitleCue> parse(String text) {
    var inEvents = false;
    var format = _defaultFormat;
    final cues = <SubtitleCue>[];
    for (final rawLine in text.split('\n')) {
      if (rawLine.isEmpty) continue;
      final line = trimSpaces(rawLine);
      if (line.startsWith('[')) {
        inEvents = line.toLowerCase() == '[events]';
        continue;
      }
      final colon = line.indexOf(':');
      if (!inEvents || colon < 0) continue;
      final key = line.substring(0, colon).toLowerCase();
      var value = line.substring(colon + 1);
      var drop = 0;
      while (drop < value.length && value.codeUnitAt(drop) == 0x20) {
        drop++;
      }
      value = value.substring(drop);
      if (key == 'format') {
        format = value.split(',').where((f) => f.isNotEmpty).map((f) => trimSpaces(f).toLowerCase()).toList();
      } else if (key == 'dialogue') {
        final cue = _dialogue(value, format);
        if (cue != null) cues.add(cue);
      }
    }
    return cues;
  }

  static SubtitleCue? _dialogue(String value, List<String> format) {
    final startIndex = format.indexOf('start');
    final endIndex = format.indexOf('end');
    final textIndex = format.indexOf('text');
    if (startIndex < 0 || endIndex < 0 || textIndex < 0) return null;
    final fields = _splitMax(value, ',', format.length - 1);
    if (fields.length != format.length) return null;
    final start = SubtitleParser.parseTimestamp(trimSpaces(fields[startIndex]));
    final end = SubtitleParser.parseTimestamp(trimSpaces(fields[endIndex]));
    if (start == null || end == null) return null;
    final (text, top) = cleanText(fields[textIndex]);
    if (text.isEmpty) return null;
    return SubtitleCue(startMs: start, endMs: end, text: text, top: top);
  }

  /// Splits into at most `maxSplits + 1` pieces, keeping empty ones.
  static List<String> _splitMax(String text, String separator, int maxSplits) {
    final out = <String>[];
    var start = 0;
    while (out.length < maxSplits) {
      final i = text.indexOf(separator, start);
      if (i < 0) break;
      out.add(text.substring(start, i));
      start = i + separator.length;
    }
    out.add(text.substring(start));
    return out;
  }

  /// `\N` is a line break; `\n` and `\h` read as spaces. Override blocks are dropped after reading alignment and
  /// drawing mode (`\p1` … `\p0` text is vector drawing, not words).
  static (String, bool) cleanText(String raw) {
    final out = StringBuffer();
    var top = false;
    var drawing = false;
    var index = 0;
    while (index < raw.length) {
      final char = raw[index];
      final next = index + 1;
      if (char == '{') {
        final close = raw.indexOf('}', index);
        if (close >= 0) {
          final block = raw.substring(next, close);
          final aligned = SubtitleParser.overrideAlignmentTop(block);
          if (aligned != null) top = aligned;
          final modes = SubtitleParser.overrideTags(block).where((t) => t.$1 == 'p' && t.$2 != null);
          if (modes.isNotEmpty) drawing = (modes.last.$2 ?? 0) > 0;
          index = close + 1;
          continue;
        }
      } else if (char == '\\' && next < raw.length && 'Nnh'.contains(raw[next])) {
        if (!drawing) out.write(raw[next] == 'N' ? '\n' : ' ');
        index = next + 1;
        continue;
      }
      if (!drawing) out.write(char);
      index = next;
    }
    return (SubtitleParser.tidyLines(out.toString()), top);
  }
}

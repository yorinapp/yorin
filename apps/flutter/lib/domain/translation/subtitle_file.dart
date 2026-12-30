// A whole SRT, WebVTT or ASS/SSA file: raw cue texts out, translated ones back in, everything else (timings, styles,
// headers) verbatim. Contract: contracts/fixtures/translation/README.md, "Subtitle files".
import 'segments.dart';

sealed class _Block {
  const _Block();
}

class _Cue extends _Block {
  const _Cue(this.head, this.text);
  final List<String> head;
  final String text;
}

class _Other extends _Block {
  const _Other(this.lines);
  final List<String> lines;
}

class TranslationSubtitleFile {
  /// [format] is srt, vtt or ass; the others read as SRT. [text] is already decoded.
  factory TranslationSubtitleFile(String text, TranslationFormat format) {
    var t = text.startsWith('\uFEFF') ? text.substring(1) : text;
    t = normalizeNewlines(t);
    final ass = format == TranslationFormat.ass;
    return TranslationSubtitleFile._(ass, ass ? _parseAss(t) : _parseBlocks(t));
  }

  TranslationSubtitleFile._(this._ass, this._blocks);

  final bool _ass;
  final List<_Block> _blocks;

  /// The raw text of every cue, in file order.
  List<String> get cues => [
    for (final b in _blocks)
      if (b is _Cue) b.text,
  ];

  /// The timing line of every cue (SRT/VTT) or its `Dialogue:` head (ASS), in file order: what a caller reads the
  /// cue's start time from. Not part of the shared contract.
  List<String> get cueHeads => [
    for (final b in _blocks)
      if (b is _Cue) b.head.last,
  ];

  /// The file with each cue's text replaced by [texts] (one per cue; missing ones keep theirs).
  String write(List<String> texts) {
    var next = 0;
    final parts = _blocks.map((b) {
      switch (b) {
        case _Cue():
          final t = next < texts.length ? texts[next] : b.text;
          next++;
          if (_ass) return b.head[0] + t;
          return [...b.head, if (t.isNotEmpty) ...t.split('\n')].join('\n');
        case _Other():
          return b.lines.join('\n');
      }
    }).toList();
    return _ass ? parts.join('\n') : '${parts.join('\n\n')}\n';
  }

  static List<_Block> _parseBlocks(String t) {
    final groups = <List<String>>[];
    var cur = <String>[];
    for (final line in t.split('\n')) {
      if (translationTrim(line).isEmpty) {
        if (cur.isNotEmpty) {
          groups.add(cur);
          cur = [];
        }
      } else {
        cur.add(line);
      }
    }
    if (cur.isNotEmpty) groups.add(cur);
    return groups.map<_Block>((lines) {
      final i = lines.indexWhere((l) => l.contains('-->'));
      return i >= 0 ? _Cue(lines.sublist(0, i + 1), lines.sublist(i + 1).join('\n')) : _Other(lines);
    }).toList();
  }

  static List<_Block> _parseAss(String t) {
    var section = '';
    var fields = 10;
    final out = <_Block>[];
    for (final line in t.split('\n')) {
      final st = translationTrim(line);
      if (st.startsWith('[')) {
        section = st.toLowerCase();
        out.add(_Other([line]));
        continue;
      }
      if (section == '[events]' && st.toLowerCase().startsWith('format:')) {
        fields = ','.allMatches(st.substring(7)).length + 1;
        out.add(_Other([line]));
        continue;
      }
      if (section == '[events]' && line.startsWith('Dialogue:')) {
        var commas = 0;
        var cut = -1;
        for (var i = 0; i < line.length; i++) {
          if (line.codeUnitAt(i) == 0x2C) {
            commas++;
            if (commas == fields - 1) {
              cut = i + 1;
              break;
            }
          }
        }
        if (cut >= 0) {
          out.add(_Cue([line.substring(0, cut)], line.substring(cut)));
          continue;
        }
      }
      out.add(_Other([line]));
    }
    return out;
  }
}

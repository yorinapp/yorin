/// Subtitle files the viewer loads during playback, and the subtitle languages online results show (ports of
/// `MediaCore/SubtitleFiles.swift`).
library;

import 'media_language.dart';
import 'media_models.dart';
import 'media_text.dart';
import 'subtitle_parser.dart';

/// "Load subtitle file…" (like Stremio): which files are accepted, the track's label, the one file taken from a
/// zip, and MicroDVD `.sub` text turned into cues.
abstract final class SubtitleFiles {
  /// Extensions the picker accepts; `zip` must hold one of the others.
  static const extensions = ['srt', 'ass', 'ssa', 'vtt', 'sub', 'zip'];

  static bool isSupported(String fileName) => extensions.contains(fileExtension(fileName));

  /// `NSString.pathExtension`, lowercased: the part after the last "." of the last path component.
  static String fileExtension(String fileName) {
    final last = _lastComponent(fileName);
    final dot = last.lastIndexOf('.');
    if (dot <= 0 || dot == last.length - 1) return '';
    return last.substring(dot + 1).toLowerCase();
  }

  static String _lastComponent(String path) {
    var p = path;
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    final slash = p.lastIndexOf('/');
    return slash < 0 ? p : p.substring(slash + 1);
  }

  static String _deletingExtension(String fileName) {
    final last = _lastComponent(fileName);
    final dot = last.lastIndexOf('.');
    if (dot <= 0 || dot == last.length - 1) return last;
    return last.substring(0, dot);
  }

  /// "Custom · Movie.en.srt".
  static String label(String fileName) => 'Custom · $fileName';

  static bool isCustom(String label) => label.startsWith('Custom · ');

  /// The format a loaded file is shown as: `ass` for ASS/SSA, `vtt`, else `srt` (MicroDVD becomes SRT cues).
  static String format(String fileName) => switch (fileExtension(fileName)) {
    'ass' || 'ssa' => 'ass',
    'vtt' => 'vtt',
    _ => 'srt',
  };

  /// The subtitle inside a zip, from its entry paths: the first SRT, then ASS/SSA, VTT, SUB; folders and macOS
  /// resource forks skipped. Null when the zip has none.
  static String? entryInZip(List<String> paths) {
    final files = paths.where((p) => !p.endsWith('/') && !p.startsWith('__MACOSX/')).toList()..sort(naturalCompare);
    for (final ext in const ['srt', 'ass', 'ssa', 'vtt', 'sub']) {
      for (final path in files) {
        if (fileExtension(path) == ext) return path;
      }
    }
    return null;
  }

  /// The language a file name hints at (`Movie.en.srt`, `Show_S01E02_ger.ass`): a 2- or 3-letter part before the
  /// extension that is a known language code.
  static String? language(String fileName) {
    final base = _deletingExtension(fileName);
    final parts = base.split(RegExp('[._\\- ]')).where((p) => p.isNotEmpty).toList();
    if (parts.length <= 1) return null;
    final last = parts.last.toLowerCase();
    if (last.length < 2 || last.length > 3 || !codePoints(last).every(isLetterChar)) return null;
    final name = MediaLanguage.displayName(last);
    return name.toUpperCase() == last.toUpperCase() ? null : last;
  }

  // MARK: MicroDVD

  static final _microDvdHead = RegExp(r'^\{\d+\}\{\d*\}');
  static final _microDvdLine = RegExp(r'^\{(\d+)\}\{(\d*)\}(.*)$');
  static final _newlines = RegExp(r'\r\n|[\n\r  \u0085\u000B\u000C]');

  static List<String> _nonEmptyLines(String text) => text.split(_newlines).where((l) => l.isNotEmpty).toList();

  /// MicroDVD lines: `{start}{end}Text|Second line` in frames.
  static bool isMicroDvd(String text) {
    for (final line in _nonEmptyLines(text)) {
      final trimmed = trimSpaces(line);
      if (trimmed.isEmpty) continue;
      return _microDvdHead.hasMatch(trimmed);
    }
    return false;
  }

  /// Cues from MicroDVD text. A first line `{1}{1}23.976` gives the frame rate; otherwise `fps` (23.976).
  static List<SubtitleCue> parseMicroDvd(String text, {double fps = 23.976}) {
    var rate = fps;
    final cues = <SubtitleCue>[];
    final lines = _nonEmptyLines(text);
    for (var index = 0; index < lines.length; index++) {
      final line = trimSpaces(lines[index]);
      final match = _microDvdLine.firstMatch(line);
      if (match == null) continue;
      final start = double.tryParse(match.group(1)!);
      if (start == null) continue;
      final body = match.group(3)!;
      if (index == 0) {
        final r = double.tryParse(trimSpaces(body));
        if (r != null && r > 1 && r < 200) {
          rate = r;
          continue;
        }
      }
      final end = double.tryParse(match.group(2)!) ?? start + rate * 3;
      final cleaned = body
          .replaceAll(RegExp(r'\{[^}]*\}'), '')
          .split('|')
          // Swift's `split(separator:)` drops empty pieces ("a||b" is two lines, a lone "|" none).
          .where((p) => p.isNotEmpty)
          .map((p) => p.startsWith('/') ? p.substring(1) : p)
          .map(trimSpaces)
          .join('\n');
      if (cleaned.isEmpty) continue;
      cues.add(
        SubtitleCue(startMs: (start / rate * 1000).round(), endMs: (end / rate * 1000).round(), text: cleaned),
      );
    }
    return cues;
  }
}

/// What the player's subtitle panel lists (`docs/subtitle-languages.md`).
class ShownSubtitles {
  const ShownSubtitles({required this.known, required this.other, required this.hidden});

  final List<SubtitleRef> known;
  final List<SubtitleRef> other;
  final int hidden;

  List<SubtitleRef> get all => [...known, ...other];
}

/// The subtitle languages online results show (Settings › Watching › Subtitle languages), and their flags.
abstract final class SubtitleLanguages {
  /// The starting list: the device's languages (primary subtag) then English, without repeats.
  static List<String> defaults(List<String> preferred) {
    final result = <String>[];
    for (final code in [...preferred, 'en']) {
      final primary = code.toLowerCase().replaceAll('_', '-');
      final short = primary.startsWith('pt-br')
          ? 'pt-br'
          : primary.startsWith('es-419')
          ? 'es-419'
          : primary.split('-').firstWhere((p) => p.isNotEmpty, orElse: () => '');
      if (short.isEmpty || result.any((r) => MediaLanguage.matches(r, short))) continue;
      result.add(short);
    }
    return result;
  }

  /// The refs in a wanted language; all of them when `showAll` or nothing is wanted. Refs without a language stay.
  static List<SubtitleRef> filter(List<SubtitleRef> refs, {required List<String> languages, required bool showAll}) {
    if (showAll || languages.isEmpty) return refs;
    return refs.where((ref) {
      final lang = ref.lang;
      if (lang == null || lang.isEmpty) return true;
      return languages.any((l) => MediaLanguage.matches(l, lang));
    }).toList();
  }

  /// Tracks in a wanted language (all of them until the list is `chosen`, or with `showAll`), the selected one
  /// always, and tracks with no known language apart under Other. `hidden` counts the ones left out.
  static ShownSubtitles shown(
    List<SubtitleRef> refs, {
    required List<String> languages,
    required bool chosen,
    required bool showAll,
    SubtitleRef? selected,
  }) {
    final known = <SubtitleRef>[];
    final other = <SubtitleRef>[];
    var hidden = 0;
    final filters = chosen && !showAll && languages.isNotEmpty;
    for (final ref in refs) {
      // A track without a code may still be named after its language ("English").
      final lang = MediaLanguage.isKnown(ref.lang)
          ? ref.lang
          : MediaLanguage.isKnown(ref.label)
          ? ref.label
          : null;
      if (lang == null) {
        other.add(ref);
      } else if (!filters || ref == selected || languages.any((l) => MediaLanguage.matches(l, lang))) {
        known.add(ref);
      } else {
        hidden++;
      }
    }
    return ShownSubtitles(known: known, other: other, hidden: hidden);
  }

  /// A flag emoji for a language code (the country it is most spoken in), null when there's no sensible one.
  static String? flag(String? code) {
    if (code == null) return null;
    final normalized = code.toLowerCase().replaceAll('_', '-');
    String? region = _regions[normalized];
    if (region == null) {
      final primary = normalized.split('-').firstWhere((p) => p.isNotEmpty, orElse: () => '');
      if (primary.isNotEmpty) {
        region = _regions[primary];
        if (region == null) {
          final name = _englishName(primary);
          if (name != null) region = _regionsByName[name];
        }
      }
    }
    if (region == null || region.length != 2) return null;
    final buf = StringBuffer();
    for (final c in region.toUpperCase().codeUnits) {
      if (c < 0x41 || c > 0x5A) return null;
      buf.writeCharCode(0x1F1E6 + c - 65);
    }
    return buf.toString();
  }

  static String? _englishName(String code) {
    final name = MediaLanguage.displayName(code);
    return name.toUpperCase() == code.toUpperCase() ? null : name;
  }

  static const _regions = {
    'en': 'GB', 'es': 'ES', 'es-419': 'MX', 'es-mx': 'MX', 'pt': 'PT', 'pt-br': 'BR', 'pb': 'BR', 'pob': 'BR',
    'fr': 'FR', 'de': 'DE', 'it': 'IT', 'ru': 'RU', 'ar': 'SA', 'tr': 'TR', 'pl': 'PL', 'id': 'ID', 'vi': 'VN',
    'th': 'TH', 'ja': 'JP', 'ko': 'KR', 'zh': 'CN', 'zh-tw': 'TW', 'zh-hk': 'HK', 'nl': 'NL', 'sv': 'SE',
    'cs': 'CZ', 'hu': 'HU', 'ro': 'RO', 'el': 'GR', 'he': 'IL', 'hi': 'IN', 'uk': 'UA', 'et': 'EE', 'fi': 'FI',
    'da': 'DK', 'no': 'NO', 'nb': 'NO', 'bg': 'BG', 'hr': 'HR', 'sr': 'RS', 'sk': 'SK', 'sl': 'SI', 'lt': 'LT',
    'lv': 'LV', 'ms': 'MY', 'fa': 'IR', 'bn': 'BD', 'ta': 'IN', 'te': 'IN', 'ur': 'PK', 'ka': 'GE', 'is': 'IS',
    'sq': 'AL', 'mk': 'MK', 'bs': 'BA', 'hy': 'AM', 'az': 'AZ', 'kk': 'KZ', 'tl': 'PH', 'fil': 'PH', 'ca': 'ES',
    'eu': 'ES', 'gl': 'ES',
  };

  /// Three-letter codes resolve through the English name ("ger" → German → DE).
  static final Map<String, String> _regionsByName = () {
    final map = <String, String>{};
    for (final e in _regions.entries) {
      if (e.key.length != 2) continue;
      map.putIfAbsent(MediaLanguage.displayName(e.key), () => e.value);
    }
    return map;
  }();
}

/// What a stream's text says about it: the debrid service and whether the file is cached there, size, resolution,
/// HDR, codec, bit depth, audio formats and languages. Rules: `contracts/fixtures/stremio/README.md` ("Stream facts,
/// exactly"), fixture `stremio/stream-facts.json`; iOS `StreamFacts.swift`.
library;

import 'stremio_models.dart';

class StremioStreamFacts {
  const StremioStreamFacts({
    required this.debrid,
    required this.cached,
    required this.sizeBytes,
    required this.resolution,
    required this.hdr,
    required this.codec,
    required this.tenBit,
    required this.audio,
    required this.languages,
  });

  /// `rd`, `ad`, `pm`, `tb`, `dl`, `oc`, `ed`, `unknown` (debrid markers without a service) or `none`.
  final String debrid;

  /// null = unknown (always for `debrid == 'none'`).
  final bool? cached;
  final int? sizeBytes;
  final String? resolution;

  /// `none`, `hdr10`, `hdr10plus`, `dv`.
  final String hdr;

  /// `h264`, `h265`, `av1`, `other`.
  final String codec;
  final bool tenBit;

  /// In the order aac, ac3, eac3, dts, truehd, atmos.
  final List<String> audio;

  /// ISO 639-1 codes in the table's order, `mul` for multi / dual audio.
  final List<String> languages;

  bool get isDebrid => debrid != 'none';
  bool get isUncachedDebrid => isDebrid && cached == false;

  static const _shortCodes = {'rd', 'ad', 'pm', 'tb', 'dl', 'oc', 'ed'};
  static const _longNames = {
    'realdebrid': 'rd',
    'alldebrid': 'ad',
    'premiumize': 'pm',
    'torbox': 'tb',
    'debridlink': 'dl',
    'offcloud': 'oc',
    'easydebrid': 'ed',
  };
  static const _resolutions = {
    '4320p': '4320p',
    '2160p': '2160p',
    '4k': '2160p',
    'uhd': '2160p',
    '1440p': '1440p',
    '1080p': '1080p',
    '720p': '720p',
    '576p': '576p',
    '480p': '480p',
    '360p': '360p',
    '240p': '240p',
  };
  static const _units = {
    'kb': 1024.0,
    'kib': 1024.0,
    'mb': 1048576.0,
    'mib': 1048576.0,
    'gb': 1073741824.0,
    'gib': 1073741824.0,
    'tb': 1099511627776.0,
    'tib': 1099511627776.0,
  };
  static const _languages = <(String, Set<String>, List<String>)>[
    ('en', {'english', 'eng'}, ['🇬🇧', '🇺🇸']),
    ('ja', {'japanese', 'jpn', 'jap'}, ['🇯🇵']),
    ('fr', {'french', 'fre', 'fra', 'vff', 'vf'}, ['🇫🇷']),
    ('de', {'german', 'ger', 'deu'}, ['🇩🇪']),
    ('es', {'spanish', 'spa', 'esp', 'latino', 'castellano'}, ['🇪🇸', '🇲🇽']),
    ('it', {'italian', 'ita'}, ['🇮🇹']),
    ('pt', {'portuguese', 'por'}, ['🇵🇹', '🇧🇷']),
    ('ru', {'russian', 'rus'}, ['🇷🇺']),
    ('ko', {'korean', 'kor'}, ['🇰🇷']),
    ('zh', {'chinese', 'chs', 'cht', 'mandarin'}, ['🇨🇳', '🇹🇼']),
    ('hi', {'hindi', 'hin'}, ['🇮🇳']),
    ('ar', {'arabic', 'ara'}, ['🇸🇦']),
    ('mul', {'multi', 'dual'}, []),
  ];
  static const _marks = {'+', '⚡', '️'};
  static final _separators = RegExp(r'[ \t\n\r\[\](){}|/,:]');

  /// Maximal runs of ASCII letters and digits.
  static List<String> tokens(String text) => text.split(RegExp('[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();

  static StremioStreamFacts fromStream(StremioStream s) => parse(
    name: s.name,
    title: s.title,
    description: s.description,
    filename: s.filename,
    videoSize: s.videoSize,
  );

  static StremioStreamFacts parse({String? name, String? title, String? description, String? filename, int? videoSize}) {
    final text = [name, title, description, filename].whereType<String>().where((f) => f.isNotEmpty).join('\n');
    final lower = text.toLowerCase();
    final norm = lower.replaceAll('dd+', 'ddp').replaceAll('hdr10+', 'hdr10plus');
    final tokens = StremioStreamFacts.tokens(norm);
    final tokenSet = tokens.toSet();
    bool has(String t) => tokenSet.contains(t);
    bool pair(String a, String b) {
      for (var i = 0; i + 1 < tokens.length; i++) {
        if (tokens[i] == a && tokens[i + 1] == b) return true;
      }
      return false;
    }

    // Service tags in the name: "[RD+]", "TB⚡", "[RD download]".
    final nameLower = (name ?? '').toLowerCase();
    String? service;
    var cachedTag = false;
    var bareTag = false;
    for (final piece in nameLower.split(_separators).where((p) => p.isNotEmpty)) {
      var base = piece;
      var marked = false;
      while (base.isNotEmpty && _marks.contains(base[base.length - 1])) {
        marked = marked || base[base.length - 1] != '️';
        base = base.substring(0, base.length - 1);
      }
      while (base.isNotEmpty && _marks.contains(base[0])) {
        marked = marked || base[0] != '️';
        base = base.substring(1);
      }
      if (!_shortCodes.contains(base)) continue;
      service ??= base;
      if (marked) {
        cachedTag = true;
      } else {
        bareTag = true;
      }
    }
    if (service == null) {
      for (var i = 0; i < tokens.length; i++) {
        final code = _longNames[tokens[i]] ?? (i + 1 < tokens.length ? _longNames[tokens[i] + tokens[i + 1]] : null);
        if (code != null) {
          service = code;
          break;
        }
      }
    }
    final uncachedMark = text.contains('⏳') || text.contains('⬇') || has('uncached') || pair('not', 'cached');
    final cachedMark = text.contains('⚡') || cachedTag || has('cached') || has('instant');
    final debrid = service ?? (uncachedMark || cachedMark ? 'unknown' : 'none');
    final bool? cached;
    if (debrid == 'none') {
      cached = null;
    } else if (uncachedMark) {
      cached = false;
    } else if (cachedMark) {
      cached = true;
    } else if (StremioStreamFacts.tokens(nameLower).contains('download') || bareTag) {
      cached = false;
    } else {
      cached = null;
    }
    final size = videoSize != null && videoSize > 0 ? videoSize : StremioStreamFacts.size(lower);
    String? resolution;
    for (final t in tokens) {
      resolution = _resolutions[t];
      if (resolution != null) break;
    }
    final hdr = has('dv') || has('dovi') || has('dolbyvision') || pair('dolby', 'vision')
        ? 'dv'
        : has('hdr10plus')
        ? 'hdr10plus'
        : has('hdr') || has('hdr10')
        ? 'hdr10'
        : 'none';
    final codec = has('av1')
        ? 'av1'
        : has('x265') || has('h265') || has('hevc') || pair('h', '265')
        ? 'h265'
        : has('x264') || has('h264') || has('avc') || pair('h', '264')
        ? 'h264'
        : 'other';
    final tenBit =
        has('10bit') || has('10bits') || has('hi10p') || has('hi10') || pair('10', 'bit') || pair('10', 'bits');
    final digitsOnly = RegExp(r'^\d*$');
    final audio = [
      if (tokens.any((t) => t.startsWith('aac'))) 'aac',
      if (has('ac3') || tokens.any((t) => t.startsWith('dd') && digitsOnly.hasMatch(t.substring(2)))) 'ac3',
      if (has('eac3') || tokens.any((t) => t.startsWith('ddp'))) 'eac3',
      if (tokens.any((t) => t.startsWith('dts'))) 'dts',
      if (has('truehd') || pair('true', 'hd')) 'truehd',
      if (has('atmos')) 'atmos',
    ];
    final languages = [
      for (final (code, words, flags) in _languages)
        if (words.any(has) || flags.any(text.contains)) code,
    ];
    return StremioStreamFacts(
      debrid: debrid,
      cached: cached,
      sizeBytes: size,
      resolution: resolution,
      hdr: hdr,
      codec: codec,
      tenBit: tenBit,
      audio: audio,
      languages: languages,
    );
  }

  /// The first "1.2 GB" / "734,5 MiB" in the lowercased text, in bytes (powers of 1024).
  static int? size(String lower) {
    final chars = lower.runes.toList();
    bool digit(int i) => i < chars.length && chars[i] >= 0x30 && chars[i] <= 0x39;
    var i = 0;
    while (i < chars.length) {
      final prev = i > 0 ? chars[i - 1] : 0x20;
      if (!digit(i) || (prev >= 0x30 && prev <= 0x39) || prev == 0x2E || prev == 0x2C) {
        i++;
        continue;
      }
      var end = i;
      while (digit(end)) {
        end++;
      }
      var number = String.fromCharCodes(chars.sublist(i, end));
      if (end < chars.length && (chars[end] == 0x2E || chars[end] == 0x2C) && digit(end + 1)) {
        var frac = end + 1;
        while (digit(frac)) {
          frac++;
        }
        number += '.${String.fromCharCodes(chars.sublist(end + 1, frac))}';
        end = frac;
      }
      var unitStart = end;
      while (unitStart < chars.length && chars[unitStart] == 0x20) {
        unitStart++;
      }
      var unitEnd = unitStart;
      while (unitEnd < chars.length && chars[unitEnd] >= 0x61 && chars[unitEnd] <= 0x7A) {
        unitEnd++;
      }
      final multiplier = _units[String.fromCharCodes(chars.sublist(unitStart, unitEnd))];
      final value = double.tryParse(number);
      if (multiplier != null && value != null) return (value * multiplier).toInt();
      i = end;
    }
    return null;
  }
}

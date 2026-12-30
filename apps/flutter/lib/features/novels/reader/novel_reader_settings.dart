/// The novel reader's look (iOS `NovelReaderSettings`, `NovelReaderProfile`; shared reader `settings.ts`): the stored
/// keys with their defaults, ranges and steps, normalised the way the shared reader does, the theme colours with the
/// 4.5:1 contrast rule for custom colours, and the profiles. The stored value is the JSON object of the keys.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

/// A reader colour set as `#RRGGBB`.
class NovelReaderColours {
  const NovelReaderColours({required this.bg, required this.fg, required this.link});
  final String bg;
  final String fg;
  final String link;
}

/// `#RRGGBB` as a colour; anything else is black.
Color novelHexColor(String hex) {
  final value = hex.startsWith('#') ? int.tryParse(hex.substring(1), radix: 16) : null;
  return Color(0xFF000000 | (value ?? 0));
}

/// The colour as upper case `#RRGGBB`.
String novelColorHex(Color color) {
  int byte(double v) => (v.clamp(0.0, 1.0) * 255).round();
  String two(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#${two(byte(color.r))}${two(byte(color.g))}${two(byte(color.b))}';
}

class NovelReaderSettings {
  NovelReaderSettings([Map<String, Object>? values]) : _v = {...defaults, ...?values};

  final Map<String, Object> _v;

  static const defaults = <String, Object>{
    'font': 'newsreader',
    'customFontName': '',
    'fontSize': 18,
    'fontWeight': 400,
    'lineSpacing': 1.6,
    'paragraphSpacing': 1.0,
    'paragraphIndent': 0.0,
    'letterSpacing': 0.0,
    'wordSpacing': 0.0,
    'align': 'auto',
    'hyphenate': true,
    'marginH': 32,
    'marginV': 24,
    'maxWidth': 70,
    'columns': 'auto',
    'mode': 'paged',
    'pageTurn': 'slide',
    'pageTurnSpeed': 'normal',
    'showHeader': true,
    'showFooter': true,
    'theme': 'paper',
    'customBg': '#FBF8F1',
    'customFg': '#1E1F55',
    'customLink': '#1E1F55',
    'dim': 0,
    'followSystem': false,
    'dayTheme': 'paper',
    'nightTheme': 'night',
    'images': 'show',
    'publisherStyles': 'on',
    'chapterTitle': true,
    'dropCap': 'auto',
    'smartQuotes': 'auto',
    'status': 'percent',
    'clock': false,
    'battery': false,
    'header': true,
    'tapZones': 'edges',
    'tapGrid': 'prev,menu,next,prev,menu,next,prev,menu,next',
    'headerLeft': 'chapterTitle',
    'headerCentre': 'none',
    'headerRight': 'none',
    'footerLeft': 'pageChapter',
    'footerCentre': 'pageBook',
    'footerRight': 'timeLeftChapter',
    'invertTaps': false,
    'volumeKeys': false,
    'keepAwake': true,
    'autoScroll': 0,
    'autoPageSeconds': 30,
    'ttsRate': 1.0,
    'ttsVoice': '',
  };

  static const fonts = ['newsreader', 'atkinson', 'system-serif', 'system-sans', 'custom'];
  static const themes = ['paper', 'sepia', 'night', 'black', 'custom'];
  static const aligns = ['auto', 'start', 'justify'];
  static const autoChoices = ['auto', 'on', 'off'];
  static const modes = ['paged', 'scroll'];
  static const pageTurns = ['none', 'slide', 'cover', 'fade', 'curl', 'scroll'];
  static const pageTurnSpeeds = ['fast', 'normal', 'slow'];
  static const statusItems = [
    'none', 'chapterTitle', 'bookTitle', 'pageChapter', 'pageBook', 'percentBook', 'percentChapter', //
    'timeLeftChapter', 'timeLeftBook', 'clock', 'battery',
  ];
  static const tapActions = ['prev', 'next', 'menu', 'bookmark', 'none'];
  static const imageChoices = ['show', 'hide'];
  static const publisherChoices = ['on', 'off'];
  static const statusChoices = ['none', 'percent', 'page', 'timeLeft'];
  static const tapZoneChoices = ['edges', 'sides', 'bottom', 'grid', 'off'];
  static const margins = {'s': 16, 'm': 32, 'l': 56};
  static const presetMarginV = 24;
  static const minContrast = 4.5;

  static const baseColours = {
    'paper': NovelReaderColours(bg: '#FBF8F1', fg: '#1E1F55', link: '#1E1F55'),
    'sepia': NovelReaderColours(bg: '#F2E6CF', fg: '#3B2E1E', link: '#3B2E1E'),
    'night': NovelReaderColours(bg: '#17131F', fg: '#E9DFCB', link: '#E9DFCB'),
    'black': NovelReaderColours(bg: '#000000', fg: '#C9C6B4', link: '#C9C6B4'),
  };

  // Typed reads.
  String str(String key) => _v[key]! as String;
  bool flag(String key) => _v[key]! as bool;
  int whole(String key) => (_v[key]! as num).toInt();
  double number(String key) => (_v[key]! as num).toDouble();

  String get font => str('font');
  String get customFontName => str('customFontName');
  int get fontSize => whole('fontSize');
  double get lineSpacing => number('lineSpacing');
  String get mode => str('mode');
  String get theme => str('theme');
  String get customBg => str('customBg');
  String get customFg => str('customFg');
  String get customLink => str('customLink');
  int get dim => whole('dim');
  bool get followSystem => flag('followSystem');
  String get dayTheme => str('dayTheme');
  String get nightTheme => str('nightTheme');
  String get status => str('status');
  bool get clock => flag('clock');
  bool get battery => flag('battery');
  bool get header => flag('header');
  bool get showHeader => flag('showHeader');
  bool get showFooter => flag('showFooter');
  bool get keepAwake => flag('keepAwake');
  int get autoScroll => whole('autoScroll');
  int get autoPageSeconds => whole('autoPageSeconds');
  double get ttsRate => number('ttsRate');
  String get ttsVoice => str('ttsVoice');
  String get tapZones => str('tapZones');
  String get tapGrid => str('tapGrid');
  bool get invertTaps => flag('invertTaps');
  bool get volumeKeys => flag('volumeKeys');
  bool get paged => mode == 'paged';

  /// A copy with [changes] merged and normalised.
  NovelReaderSettings applying(Map<String, Object?> changes) {
    final copy = NovelReaderSettings(_v);
    copy.apply(changes);
    return copy;
  }

  NovelReaderSettings set(String key, Object value) => applying({key: value});

  /// Rounds half up (towards +infinity), as the shared reader does.
  static double jsRound(double value) => (value + 0.5).floorToDouble();

  static double step(double value, double step) => jsRound(jsRound(value / step) * step * 1000) / 1000;

  /// Merges a partial, untrusted object over `this`: every value is validated, clamped and snapped to its step; what is
  /// wrong keeps the current value. The old keys `justify` and `margin` are read first so new keys win.
  void apply(Map<String, Object?> input) {
    double? numberOf(String key, double low, double high) {
      final v = input[key];
      if (v is num && v.isFinite) return v.toDouble().clamp(low, high).toDouble();
      return null;
    }

    double? stepped(String key, double low, double high, double by) {
      final v = numberOf(key, low, high);
      return v == null ? null : step(v, by);
    }

    int? whole(String key, int low, int high) {
      final v = numberOf(key, low.toDouble(), high.toDouble());
      return v == null ? null : jsRound(v).toInt();
    }

    bool? flag(String key) {
      final v = input[key];
      return v is bool ? v : null;
    }

    String? choice(String key, List<String> allowed) {
      final v = input[key];
      return v is String && allowed.contains(v) ? v : null;
    }

    String? colour(String key) {
      final v = input[key];
      return v is String ? normalizeHex(v) : null;
    }

    var newMarginH = this.whole('marginH');
    var newMarginV = this.whole('marginV');
    final preset = input['margin'];
    if (preset is String && margins.containsKey(preset)) {
      newMarginH = margins[preset]!;
      newMarginV = presetMarginV;
    }
    var newAlign = str('align');
    final justify = flag('justify');
    if (justify != null) newAlign = justify ? 'justify' : 'start';
    newAlign = choice('align', aligns) ?? newAlign;
    final enteringJustify = newAlign == 'justify' && str('align') != 'justify';
    _v['hyphenate'] = flag('hyphenate') ?? (enteringJustify ? true : this.flag('hyphenate'));
    _v['align'] = newAlign;

    void put(String key, Object? value) {
      if (value != null) _v[key] = value;
    }

    put('font', choice('font', fonts));
    final customName = input['customFontName'];
    if (customName is String) _v['customFontName'] = plainText(customName, 100);
    put('fontSize', whole('fontSize', 12, 40));
    final weight = stepped('fontWeight', 300, 700, 100);
    put('fontWeight', weight?.toInt());
    put('lineSpacing', stepped('lineSpacing', 1, 2.5, 0.05));
    put('paragraphSpacing', stepped('paragraphSpacing', 0, 2, 0.1));
    put('paragraphIndent', stepped('paragraphIndent', 0, 3, 0.1));
    put('letterSpacing', stepped('letterSpacing', -0.05, 0.2, 0.01));
    put('wordSpacing', stepped('wordSpacing', 0, 0.5, 0.01));

    _v['marginH'] = whole('marginH', 0, 160) ?? newMarginH;
    _v['marginV'] = whole('marginV', 0, 120) ?? newMarginV;
    final width = input['maxWidth'];
    if (width is num && width.isFinite) {
      _v['maxWidth'] = width <= 0 ? 0 : jsRound(width.toDouble().clamp(40.0, 120.0).toDouble()).toInt();
    }
    final columns = input['columns'];
    if (columns == 1 || columns == '1') {
      _v['columns'] = '1';
    } else if (columns == 2 || columns == '2') {
      _v['columns'] = '2';
    } else if (columns == 'auto') {
      _v['columns'] = 'auto';
    }
    put('mode', choice('mode', modes));
    put('pageTurn', choice('pageTurn', pageTurns));
    put('pageTurnSpeed', choice('pageTurnSpeed', pageTurnSpeeds));
    put('showHeader', flag('showHeader'));
    put('showFooter', flag('showFooter'));

    put('theme', choice('theme', themes));
    put('customBg', colour('customBg'));
    put('customFg', colour('customFg'));
    put('customLink', colour('customLink'));
    put('dim', whole('dim', 0, 60));
    put('followSystem', flag('followSystem'));
    put('dayTheme', choice('dayTheme', themes));
    put('nightTheme', choice('nightTheme', themes));

    put('images', choice('images', imageChoices));
    put('publisherStyles', choice('publisherStyles', publisherChoices));
    put('chapterTitle', flag('chapterTitle'));
    put('dropCap', choice('dropCap', autoChoices));
    put('smartQuotes', choice('smartQuotes', autoChoices));

    put('status', choice('status', statusChoices));
    put('clock', flag('clock'));
    put('battery', flag('battery'));
    put('header', flag('header'));
    put('tapZones', choice('tapZones', tapZoneChoices));
    final grid = input['tapGrid'];
    if (grid is String) {
      final cells = [for (final c in grid.split(',')) c.trim()];
      if (cells.length == 9 && cells.every(tapActions.contains)) _v['tapGrid'] = cells.join(',');
    }
    for (final key in ['headerLeft', 'headerCentre', 'headerRight', 'footerLeft', 'footerCentre', 'footerRight']) {
      put(key, choice(key, statusItems));
    }
    put('invertTaps', flag('invertTaps'));
    put('volumeKeys', flag('volumeKeys'));
    put('keepAwake', flag('keepAwake'));
    put('autoScroll', whole('autoScroll', 0, 10));
    put('autoPageSeconds', whole('autoPageSeconds', 5, 120));
    put('ttsRate', stepped('ttsRate', 0.5, 2, 0.05));
    final voice = input['ttsVoice'];
    if (voice is String) {
      final kept = String.fromCharCodes(voice.runes.where((r) => r >= 32 && r != 127));
      _v['ttsVoice'] = kept.length > 200 ? kept.substring(0, 200) : kept;
    }
  }

  /// `#RGB` or `#RRGGBB` (any case) as upper case `#RRGGBB`, else null.
  static String? normalizeHex(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('#')) return null;
    final digits = trimmed.substring(1);
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(digits)) return null;
    if (digits.length == 3) return '#${digits.split('').map((c) => '$c$c').join().toUpperCase()}';
    if (digits.length == 6) return '#${digits.toUpperCase()}';
    return null;
  }

  /// A plain text value: control characters, quotes, backslashes and `; { } < >` dropped, trimmed, cut at [max].
  static String plainText(String text, int max) {
    const banned = '"\'\\;{}<>';
    final kept = String.fromCharCodes(text.runes.where((r) => r >= 32 && r != 127 && !banned.contains(String.fromCharCode(r))));
    final trimmed = kept.trim();
    return trimmed.runes.length > max ? String.fromCharCodes(trimmed.runes.take(max)) : trimmed;
  }

  /// The stored keys as JSON-ready values.
  Map<String, Object> toJson() => {
        for (final e in _v.entries) e.key: e.value is double && (e.value as double) == (e.value as double).roundToDouble() ? (e.value as double).toInt() : e.value,
      };

  String encode() => jsonEncode(toJson());

  static NovelReaderSettings? decode(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      final v = jsonDecode(json);
      if (v is Map<String, dynamic>) return NovelReaderSettings().applying(v);
    } catch (_) {}
    return null;
  }

  // MARK: Colours

  /// The theme in use: with `followSystem`, the day or night theme by the system appearance.
  String effectiveTheme({required bool systemDark}) => followSystem ? (systemDark ? nightTheme : dayTheme) : theme;

  /// Background, text and link colours of a theme; custom text and link are kept at 4.5:1.
  NovelReaderColours coloursOf(String theme) {
    if (theme == 'custom') {
      return NovelReaderColours(
        bg: customBg,
        fg: ensureContrast(customFg, customBg),
        link: ensureContrast(customLink, customBg),
      );
    }
    return baseColours[theme] ?? baseColours['paper']!;
  }

  NovelReaderColours colours({required bool systemDark}) => coloursOf(effectiveTheme(systemDark: systemDark));

  bool isDark({required bool systemDark}) => luminance(colours(systemDark: systemDark).bg) < 0.18;

  static List<double> rgb(String hex) {
    final n = int.tryParse(hex.substring(1), radix: 16) ?? 0;
    return [((n >> 16) & 255).toDouble(), ((n >> 8) & 255).toDouble(), (n & 255).toDouble()];
  }

  static double luminance(String hex) {
    double linear(double channel) {
      final v = channel / 255;
      return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    final c = rgb(hex);
    return 0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2]);
  }

  /// WCAG 2 contrast ratio, 1 to 21.
  static double contrastRatio(String first, String second) {
    final a = luminance(first);
    final b = luminance(second);
    return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
  }

  /// [foreground] as it is when it reaches 4.5:1 against [background], else mixed towards black or white in 5% steps.
  static String ensureContrast(String foreground, String background) {
    if (contrastRatio(foreground, background) >= minContrast) return foreground;
    final towards = contrastRatio('#000000', background) >= contrastRatio('#FFFFFF', background) ? 0.0 : 255.0;
    final c = rgb(foreground);
    String hex(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
    for (var i = 1; i < 20; i++) {
      int mix(double channel) => jsRound(channel + (towards - channel) * i / 20).toInt();
      final candidate = '#${hex(mix(c[0]))}${hex(mix(c[1]))}${hex(mix(c[2]))}';
      if (contrastRatio(candidate, background) >= minContrast) return candidate;
    }
    return towards == 0 ? '#000000' : '#FFFFFF';
  }

  /// Custom text or link below 4.5:1 against the custom background (the sheet warns).
  bool get customContrastIsLow =>
      contrastRatio(customFg, customBg) < minContrast || contrastRatio(customLink, customBg) < minContrast;

  @override
  bool operator ==(Object other) {
    if (other is! NovelReaderSettings) return false;
    for (final e in _v.entries) {
      if (other._v[e.key] != e.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_v.values);
}

/// The reader's colours as widget colours: the web reader paints the page, these paint the native chrome around it.
class NovelReaderPalette {
  NovelReaderPalette(NovelReaderSettings settings, {required bool systemDark})
      : _colours = settings.colours(systemDark: systemDark),
        isDark = settings.isDark(systemDark: systemDark);

  final NovelReaderColours _colours;
  final bool isDark;

  Color get background => novelHexColor(_colours.bg);
  Color get text => novelHexColor(_colours.fg);
  Color get link => novelHexColor(_colours.link);
}

/// A named set of reader settings (`novels.profiles`): at most 5, applied in one tap.
class NovelReaderProfile {
  const NovelReaderProfile({required this.name, required this.settings});
  final String name;
  final NovelReaderSettings settings;

  static const maxCount = 5;
  static const maxName = 40;

  String get id => name.toLowerCase();

  static String cleanName(String text) {
    final kept = String.fromCharCodes(text.runes.where((r) => r >= 32 && r != 127)).trim();
    return kept.runes.length > maxName ? String.fromCharCodes(kept.runes.take(maxName)) : kept;
  }

  /// `novels.profiles`: invalid JSON or not an array gives none; empty and repeated names are skipped.
  static List<NovelReaderProfile> parse(String json) {
    final Object? items;
    try {
      items = jsonDecode(json);
    } catch (_) {
      return const [];
    }
    if (items is! List) return const [];
    final out = <NovelReaderProfile>[];
    for (final item in items) {
      if (out.length >= maxCount || item is! Map || item['name'] is! String) continue;
      final name = cleanName(item['name'] as String);
      if (name.isEmpty || out.any((p) => p.id == name.toLowerCase())) continue;
      final stored = item['settings'];
      out.add(NovelReaderProfile(
        name: name,
        settings: stored is Map<String, dynamic> ? NovelReaderSettings().applying(stored) : NovelReaderSettings(),
      ));
    }
    return out;
  }

  static String encodeAll(List<NovelReaderProfile> profiles) =>
      jsonEncode([for (final p in profiles.take(maxCount)) {'name': p.name, 'settings': p.settings.toJson()}]);
}

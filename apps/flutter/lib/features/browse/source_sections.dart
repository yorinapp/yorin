/// The Browse tab's source grouping, as iOS `SourceSections.make` (`App/Browse/BrowseView.swift`): your servers
/// first (one section each), then the sources without a runtime group (built in, Mihon on this device) by language,
/// then "Our sources" (JS) by language ("all" first, then by language name).
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

import '../../domain/sources/source_rows.dart';
import '../../sources/manga_source.dart';
import '../../sources/runtime/suwayomi/suwayomi_client.dart' show SuwayomiSource;
import 'browse_prefs.dart' show BrowseSourcesOptions;
import '../../l10n/l10n.dart';

class SourceSection {
  const SourceSection({required this.id, required this.title, required this.sources});
  final String id;
  final String title;
  final List<MangaSource> sources;
}

/// iOS `SourceSections.make`'s runtime groups, in order: the sources whose runtime is neither JS nor Aidoku (built in,
/// Mihon on this device) listed under the language alone, then JS under "Our sources · English", then Aidoku under
/// "Aidoku · English" (the `yorin_aix` plugin, iOS).
enum _RuntimeGroup { plain, js, aidoku }

_RuntimeGroup _groupOf(SourceKind kind) => switch (kind) {
      SourceKind.js => _RuntimeGroup.js,
      SourceKind.aidoku => _RuntimeGroup.aidoku,
      _ => _RuntimeGroup.plain,
    };

String? _groupName(_RuntimeGroup group) => switch (group) {
      _RuntimeGroup.js => currentL10n().browseGroupOurSources,
      _RuntimeGroup.aidoku => 'Aidoku',
      _RuntimeGroup.plain => null,
    };

/// "Mihon on this iPhone" (iOS `LocalExtensionSource.runtimeName`); the device's own word elsewhere.
String get onDeviceRuntimeSuffix => currentL10n().browseOnThisDevice(onDeviceKind);

/// The `device` select value of the "on this iPhone" / "on this device" strings: `iPhone` on iOS, `other` elsewhere.
String get onDeviceKind => defaultTargetPlatform == TargetPlatform.iOS ? 'iPhone' : 'other';

/// The short runtime name (the source sheet's badge); null for built-in sources.
String? runtimeLabel(SourceKind kind) => switch (kind) {
      SourceKind.js => 'JS',
      SourceKind.aidoku => 'Aidoku',
      SourceKind.mihon => 'Mihon',
      SourceKind.yorinServer => currentL10n().browseRuntimeYorinServer,
      SourceKind.suwayomi => 'Suwayomi',
      SourceKind.demo => currentL10n().browseRuntimeDemo,
      SourceKind.builtIn => null,
    };

/// What a Browse row shows after the language (iOS `SourceItem.runtime`, the source's `runtimeName`): "JS",
/// "Mihon on this iPhone", "Suwayomi" (a Yorin server's engine is one too); nothing for built-in sources.
String? rowRuntimeLabel(SourceKind kind) => switch (kind) {
      SourceKind.mihon =>
        currentL10n().browseRuntimeMihonOnDevice(onDeviceKind),
      SourceKind.yorinServer => 'Suwayomi',
      _ => runtimeLabel(kind),
    };

/// iOS `SourceSections.title(server:)`: "Mac · Suwayomi".
String serverSectionTitle(String serverName) => '$serverName · Suwayomi';

/// Each server's sources (iOS `SourceSections.servers`): servers in the order they first appear, sources by name.
List<(String id, String name, List<MangaSource> sources)> serverGroups(List<MangaSource> sources) {
  final order = <String>[];
  final names = <String, String>{};
  final byServer = <String, List<MangaSource>>{};
  for (final s in sources.where((s) => s.kind.isRemoteServer)) {
    final (id, name) = s is SuwayomiSource ? ('${s.serverId}', s.serverName) : ('server', currentL10n().browseRuntimeYorinServer);
    if (!byServer.containsKey(id)) {
      order.add(id);
      names[id] = name;
    }
    byServer.putIfAbsent(id, () => []).add(s);
  }
  return [
    for (final id in order)
      (id, names[id]!, byServer[id]!..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))),
  ];
}

/// "English · JS", "English · Mihon on this iPhone".
String sourceSubtitle(MangaSource source) =>
    [languageName(source.lang), ?rowRuntimeLabel(source.kind)].join(' · ');

/// Sections for [sources] whose name contains [query] (case-insensitive), each sorted by name.
List<SourceSection> makeSourceSections(List<MangaSource> sources, {String query = ''}) {
  final needle = query.trim().toLowerCase();
  final visible = sources.where((s) => needle.isEmpty || s.name.toLowerCase().contains(needle)).toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  final sections = <SourceSection>[];
  // Each server's sources in every language under its own heading, as iOS lists a Suwayomi server's.
  for (final (id, name, list) in serverGroups(visible)) {
    sections.add(SourceSection(id: 'server-$id', title: '${serverSectionTitle(name)} · ${list.length}', sources: list));
  }
  for (final group in _RuntimeGroup.values) {
    final byLanguage = <String, List<MangaSource>>{};
    for (final source in visible.where((s) => !s.kind.isRemoteServer && _groupOf(s.kind) == group)) {
      byLanguage.putIfAbsent(source.lang, () => []).add(source);
    }
    for (final lang in sortedLanguages(byLanguage.keys)) {
      final name = _groupName(group);
      sections.add(SourceSection(
        id: 'lang-${group.name}-$lang',
        title: name == null ? languageName(lang) : '$name · ${languageName(lang)}',
        sources: byLanguage[lang]!,
      ));
    }
  }
  return sections;
}

/// J2K orders languages "all" first, then by display name.
List<String> sortedLanguages(Iterable<String> codes) => codes.toList()
  ..sort((a, b) {
    if (a == b) return 0;
    if (a == 'all') return -1;
    if (b == 'all') return 1;
    return languageName(a).toLowerCase().compareTo(languageName(b).toLowerCase());
  });

/// A language code's name as iOS shows it (`SourceSections.languageName`: `Locale.current.localizedString(forIdentifier:)`
/// capitalised): "Multi" for "all", "Other" for none; "pt-BR" is "Portuguese (Brazil)", "zh-Hans" "Chinese
/// (Simplified)". A code with no known language shows as written.
String languageName(String code) {
  if (code == 'all') return currentL10n().browseLanguageMulti;
  if (code.isEmpty || code == 'other') return currentL10n().browseLanguageOther;
  final parts = code.split(RegExp('[-_]'));
  final base = _languages[parts.first.toLowerCase()];
  if (base == null) return code;
  // Special names iOS uses for a whole identifier.
  final whole = _wholeNames[code.toLowerCase().replaceAll('_', '-')];
  if (whole != null) return whole;
  final qualifiers = <String>[];
  for (final part in parts.skip(1)) {
    if (part.length == 4) {
      final script = _scripts[part.toLowerCase()];
      if (script != null) qualifiers.add(script);
    } else if (part.length == 2 || part.length == 3) {
      final region = _regions[part.toUpperCase()];
      if (region != null) qualifiers.add(region);
    }
  }
  return _capitalized(qualifiers.isEmpty ? base : '$base (${qualifiers.join(', ')})');
}

/// Foundation's `capitalized`: each word's first letter upper case, the rest lower case.
String _capitalized(String text) => text.replaceAllMapped(
      RegExp(r'[^\s()\-,&]+'),
      (m) => m[0]!.substring(0, 1).toUpperCase() + m[0]!.substring(1).toLowerCase(),
    );

const _wholeNames = <String, String>{
  'zh-hans': 'Chinese (Simplified)', 'zh-hant': 'Chinese (Traditional)', //
};

const _languages = <String, String>{
  'aa': 'Afar', 'ab': 'Abkhazian', 'ae': 'Avestan', 'af': 'Afrikaans', 'ak': 'Akan', 'am': 'Amharic',
  'an': 'Aragonese', 'ar': 'Arabic', 'as': 'Assamese', 'av': 'Avaric', 'ay': 'Aymara', 'az': 'Azerbaijani',
  'ba': 'Bashkir', 'be': 'Belarusian', 'bg': 'Bulgarian', 'bi': 'Bislama', 'bm': 'Bambara', 'bn': 'Bangla',
  'bo': 'Tibetan', 'br': 'Breton', 'bs': 'Bosnian', 'ca': 'Catalan', 'ce': 'Chechen', 'ch': 'Chamorro',
  'co': 'Corsican', 'cr': 'Cree', 'cs': 'Czech', 'cu': 'Church Slavic', 'cv': 'Chuvash', 'cy': 'Welsh',
  'da': 'Danish', 'de': 'German', 'dv': 'Divehi', 'dz': 'Dzongkha', 'ee': 'Ewe', 'el': 'Greek', 'en': 'English',
  'eo': 'Esperanto', 'es': 'Spanish', 'et': 'Estonian', 'eu': 'Basque', 'fa': 'Persian', 'ff': 'Fula',
  'fi': 'Finnish', 'fj': 'Fijian', 'fo': 'Faroese', 'fr': 'French', 'fy': 'Western Frisian', 'ga': 'Irish',
  'gd': 'Scottish Gaelic', 'gl': 'Galician', 'gn': 'Guarani', 'gu': 'Gujarati', 'gv': 'Manx', 'ha': 'Hausa',
  'he': 'Hebrew', 'hi': 'Hindi', 'ho': 'Hiri Motu', 'hr': 'Croatian', 'ht': 'Haitian Creole', 'hu': 'Hungarian',
  'hy': 'Armenian', 'hz': 'Herero', 'ia': 'Interlingua', 'id': 'Indonesian', 'ie': 'Interlingue', 'ig': 'Igbo',
  'ii': 'Sichuan Yi', 'ik': 'Inupiaq', 'io': 'Ido', 'is': 'Icelandic', 'it': 'Italian', 'iu': 'Inuktitut',
  'ja': 'Japanese', 'jv': 'Javanese', 'ka': 'Georgian', 'kg': 'Kongo', 'ki': 'Kikuyu', 'kj': 'Kuanyama',
  'kk': 'Kazakh', 'kl': 'Kalaallisut', 'km': 'Khmer', 'kn': 'Kannada', 'ko': 'Korean', 'kr': 'Kanuri',
  'ks': 'Kashmiri', 'ku': 'Kurdish', 'kv': 'Komi', 'kw': 'Cornish', 'ky': 'Kyrgyz', 'la': 'Latin',
  'lb': 'Luxembourgish', 'lg': 'Ganda', 'li': 'Limburgish', 'ln': 'Lingala', 'lo': 'Lao', 'lt': 'Lithuanian',
  'lu': 'Luba-Katanga', 'lv': 'Latvian', 'mg': 'Malagasy', 'mh': 'Marshallese', 'mi': 'Māori', 'mk': 'Macedonian',
  'ml': 'Malayalam', 'mn': 'Mongolian', 'mr': 'Marathi', 'ms': 'Malay', 'mt': 'Maltese', 'my': 'Burmese',
  'na': 'Nauru', 'nb': 'Norwegian Bokmål', 'nd': 'North Ndebele', 'ne': 'Nepali', 'ng': 'Ndonga', 'nl': 'Dutch',
  'nn': 'Norwegian Nynorsk', 'no': 'Norwegian', 'nr': 'South Ndebele', 'nv': 'Navajo', 'ny': 'Nyanja',
  'oc': 'Occitan', 'oj': 'Ojibwa', 'om': 'Oromo', 'or': 'Odia', 'os': 'Ossetic', 'pa': 'Punjabi', 'pi': 'Pali',
  'pl': 'Polish', 'ps': 'Pashto', 'pt': 'Portuguese', 'qu': 'Quechua', 'rm': 'Romansh', 'rn': 'Rundi',
  'ro': 'Romanian', 'ru': 'Russian', 'rw': 'Kinyarwanda', 'sa': 'Sanskrit', 'sc': 'Sardinian', 'sd': 'Sindhi',
  'se': 'Northern Sami', 'sg': 'Sango', 'sh': 'Serbo-Croatian', 'si': 'Sinhala', 'sk': 'Slovak', 'sl': 'Slovenian',
  'sm': 'Samoan', 'sn': 'Shona', 'so': 'Somali', 'sq': 'Albanian', 'sr': 'Serbian', 'ss': 'Swati',
  'st': 'Southern Sotho', 'su': 'Sundanese', 'sv': 'Swedish', 'sw': 'Swahili', 'ta': 'Tamil', 'te': 'Telugu',
  'tg': 'Tajik', 'th': 'Thai', 'ti': 'Tigrinya', 'tk': 'Turkmen', 'tl': 'Tagalog', 'tn': 'Tswana', 'to': 'Tongan',
  'tr': 'Turkish', 'ts': 'Tsonga', 'tt': 'Tatar', 'tw': 'Twi', 'ty': 'Tahitian', 'ug': 'Uyghur', 'uk': 'Ukrainian',
  'ur': 'Urdu', 'uz': 'Uzbek', 've': 'Venda', 'vi': 'Vietnamese', 'vo': 'Volapük', 'wa': 'Walloon', 'wo': 'Wolof',
  'xh': 'Xhosa', 'yi': 'Yiddish', 'yo': 'Yoruba', 'za': 'Zhuang', 'zh': 'Chinese', 'zu': 'Zulu', 'fil': 'Filipino',
  'ceb': 'Cebuano', 'ckb': 'Central Kurdish', 'haw': 'Hawaiian', 'hmn': 'Hmong', 'yue': 'Cantonese',
  'ast': 'Asturian', 'chr': 'Cherokee', 'gsw': 'Swiss German', 'kok': 'Konkani', 'mai': 'Maithili', 'sat': 'Santali',
  'tok': 'Toki Pona', 'jbo': 'Lojban', 'grc': 'Ancient Greek', 'ang': 'Old English', 'ain': 'Ainu',
  'arz': 'Egyptian Arabic', 'syr': 'Syriac', 'tlh': 'Klingon', 'mo': 'Moldavian', 'in': 'Indonesian', 'iw': 'Hebrew',
  'ji': 'Yiddish', 'jw': 'Javanese',
};

const _regions = <String, String>{
  'US': 'United States', 'GB': 'United Kingdom', 'BR': 'Brazil', 'PT': 'Portugal', 'ES': 'Spain', 'MX': 'Mexico',
  'AR': 'Argentina', 'CO': 'Colombia', 'CL': 'Chile', 'PE': 'Peru', 'VE': 'Venezuela', '419': 'Latin America',
  'CA': 'Canada', 'AU': 'Australia', 'NZ': 'New Zealand', 'IN': 'India', 'IE': 'Ireland', 'FR': 'France',
  'BE': 'Belgium', 'CH': 'Switzerland', 'DE': 'Germany', 'AT': 'Austria', 'IT': 'Italy', 'NL': 'Netherlands',
  'CN': 'China mainland', 'TW': 'Taiwan', 'HK': 'Hong Kong', 'MO': 'Macao', 'SG': 'Singapore', 'MY': 'Malaysia',
  'ID': 'Indonesia', 'PH': 'Philippines', 'JP': 'Japan', 'KR': 'South Korea', 'VN': 'Vietnam', 'TH': 'Thailand',
  'RU': 'Russia', 'UA': 'Ukraine', 'PL': 'Poland', 'TR': 'Türkiye', 'SA': 'Saudi Arabia', 'EG': 'Egypt',
  'AE': 'United Arab Emirates', 'IR': 'Iran', 'IL': 'Israel', 'ZA': 'South Africa', 'NG': 'Nigeria', 'KE': 'Kenya',
  'SE': 'Sweden', 'NO': 'Norway', 'DK': 'Denmark', 'FI': 'Finland', 'GR': 'Greece', 'CZ': 'Czechia',
  'SK': 'Slovakia', 'HU': 'Hungary', 'RO': 'Romania', 'BG': 'Bulgaria', 'RS': 'Serbia', 'HR': 'Croatia',
  'BA': 'Bosnia & Herzegovina', 'LT': 'Lithuania', 'LV': 'Latvia', 'EE': 'Estonia', 'BD': 'Bangladesh',
  'PK': 'Pakistan', 'LK': 'Sri Lanka', 'NP': 'Nepal', 'MM': 'Myanmar (Burma)', 'KH': 'Cambodia', 'LA': 'Laos',
  'MN': 'Mongolia', 'KZ': 'Kazakhstan', 'BY': 'Belarus', 'GE': 'Georgia', 'AM': 'Armenia', 'AZ': 'Azerbaijan',
  'UZ': 'Uzbekistan', 'IQ': 'Iraq', 'MA': 'Morocco', 'DZ': 'Algeria', 'TN': 'Tunisia', 'CU': 'Cuba',
  'DO': 'Dominican Republic', 'PR': 'Puerto Rico', 'EC': 'Ecuador', 'BO': 'Bolivia', 'PY': 'Paraguay',
  'UY': 'Uruguay', 'CR': 'Costa Rica', 'GT': 'Guatemala', 'HN': 'Honduras', 'NI': 'Nicaragua', 'PA': 'Panama',
  'SV': 'El Salvador', 'AO': 'Angola', 'MZ': 'Mozambique',
};

const _scripts = <String, String>{
  'hans': 'Simplified', 'hant': 'Traditional', 'latn': 'Latin', 'cyrl': 'Cyrillic', 'arab': 'Arabic',
  'deva': 'Devanagari', 'beng': 'Bangla', 'jpan': 'Japanese', 'kore': 'Korean',
};


// MARK: Browse tab sections (iOS `SourceSections.make`)

enum BrowseSectionKind { lastUsed, pinned, server, installed }

class BrowseSection<T> {
  const BrowseSection({required this.kind, required this.id, required this.title, required this.rows});
  final BrowseSectionKind kind;
  final String id;
  final String title;
  final List<SourceGroupRow<T>> rows;
}

/// Last used, Pinned, your servers, then the installed sources A to Z, one row per source whatever its languages.
/// A source in Last used is not repeated in the list below while that section shows; pinned ones never are. [rows]
/// come filtered by language, hidden sources and the search field.
List<BrowseSection<T>> makeBrowseSections<T>(
  List<SourceGroupRow<T>> rows, {
  Set<String> pinned = const {},
  int lastUsed = -1,
  BrowseSourcesOptions options = const BrowseSourcesOptions(),
}) {
  final sections = <BrowseSection<T>>[];
  SourceGroupRow<T>? last;
  if (options.showLastUsed) {
    last = rows.where((r) => r.contains(lastUsed)).firstOrNull;
    if (last != null) {
      sections.add(BrowseSection(kind: BrowseSectionKind.lastUsed, id: 'last-used', title: currentL10n().browseSectionLastUsed, rows: [last]));
    }
  }
  if (options.showPinned) {
    final pinnedRows = [for (final r in rows) if (r.isPinned(pinned)) r];
    if (pinnedRows.isNotEmpty) {
      sections.add(BrowseSection(kind: BrowseSectionKind.pinned, id: 'pinned', title: currentL10n().browseSectionPinned, rows: pinnedRows));
    }
  }
  final rest = [for (final r in rows) if (!(options.showPinned && r.isPinned(pinned)) && r.id != last?.id) r];
  // Your own servers first, each under its name with its count ("Mac · Suwayomi · 12").
  final servers = <String, (String, List<SourceGroupRow<T>>)>{};
  for (final row in rest) {
    final source = row.open;
    if (source is MangaSource && source.kind.isRemoteServer) {
      final (id, name) = source is SuwayomiSource ? ('${source.serverId}', source.serverName) : ('server', currentL10n().browseRuntimeYorinServer);
      servers.putIfAbsent(id, () => (name, <SourceGroupRow<T>>[])).$2.add(row);
    }
  }
  for (final MapEntry(key: id, value: (name, list)) in servers.entries) {
    sections.add(BrowseSection(kind: BrowseSectionKind.server, id: 'server-$id', title: '${serverSectionTitle(name)} · ${list.length}', rows: list));
  }
  final installed = [for (final r in rest) if (!(r.open is MangaSource && (r.open as MangaSource).kind.isRemoteServer)) r];
  if (installed.isNotEmpty) {
    sections.add(BrowseSection(
      kind: BrowseSectionKind.installed,
      id: 'installed',
      title: currentL10n().browseInstalledSection(installed.length),
      rows: installed,
    ));
  }
  return sections;
}

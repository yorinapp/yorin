// The language table (contracts/fixtures/translation/languages.json) and the app-language default (README,
// "Languages").
import 'segments.dart';

class TranslationLanguage {
  const TranslationLanguage(
    this.code,
    this.name,
    this.google,
    this.deeplSource,
    this.deeplTarget, [
    this.rtl = false,
    this.promptName,
    this.script,
  ]);

  final String code;
  final String name;
  final String google;
  final String? deeplSource;
  final String? deeplTarget;
  final bool rtl;

  /// The name in the LLM prompt when it differs from [name] (`Serbian (Latin script)`).
  final String? promptName;

  /// The script Yorin writes the output in (`Latn` for `sr-Latn`, via [serbianLatin]).
  final String? script;
}

/// "Detect".
const translationAuto = 'auto';
const translationAutoSourceName = 'the source language';

const translationLanguages = <TranslationLanguage>[
  TranslationLanguage('ar', 'Arabic', 'ar', 'AR', 'AR', true),
  TranslationLanguage('bg', 'Bulgarian', 'bg', 'BG', 'BG'),
  TranslationLanguage('bn', 'Bengali', 'bn', null, null),
  TranslationLanguage('ca', 'Catalan', 'ca', null, null),
  TranslationLanguage('cs', 'Czech', 'cs', 'CS', 'CS'),
  TranslationLanguage('da', 'Danish', 'da', 'DA', 'DA'),
  TranslationLanguage('de', 'German', 'de', 'DE', 'DE'),
  TranslationLanguage('el', 'Greek', 'el', 'EL', 'EL'),
  TranslationLanguage('en', 'English', 'en', 'EN', 'EN-US'),
  TranslationLanguage('es', 'Spanish', 'es', 'ES', 'ES'),
  TranslationLanguage('et', 'Estonian', 'et', 'ET', 'ET'),
  TranslationLanguage('fa', 'Persian', 'fa', null, null, true),
  TranslationLanguage('fi', 'Finnish', 'fi', 'FI', 'FI'),
  TranslationLanguage('fil', 'Filipino', 'tl', null, null),
  TranslationLanguage('fr', 'French', 'fr', 'FR', 'FR'),
  TranslationLanguage('he', 'Hebrew', 'iw', null, null, true),
  TranslationLanguage('hi', 'Hindi', 'hi', null, null),
  TranslationLanguage('hr', 'Croatian', 'hr', null, null),
  TranslationLanguage('hu', 'Hungarian', 'hu', 'HU', 'HU'),
  TranslationLanguage('id', 'Indonesian', 'id', 'ID', 'ID'),
  TranslationLanguage('it', 'Italian', 'it', 'IT', 'IT'),
  TranslationLanguage('ja', 'Japanese', 'ja', 'JA', 'JA'),
  TranslationLanguage('ko', 'Korean', 'ko', 'KO', 'KO'),
  TranslationLanguage('lt', 'Lithuanian', 'lt', 'LT', 'LT'),
  TranslationLanguage('lv', 'Latvian', 'lv', 'LV', 'LV'),
  TranslationLanguage('ms', 'Malay', 'ms', null, null),
  TranslationLanguage('nb', 'Norwegian Bokmål', 'no', 'NB', 'NB'),
  TranslationLanguage('nl', 'Dutch', 'nl', 'NL', 'NL'),
  TranslationLanguage('pl', 'Polish', 'pl', 'PL', 'PL'),
  TranslationLanguage('pt', 'Portuguese', 'pt', 'PT', 'PT-BR'),
  TranslationLanguage('pt-PT', 'Portuguese (Portugal)', 'pt-PT', 'PT', 'PT-PT'),
  TranslationLanguage('ro', 'Romanian', 'ro', 'RO', 'RO'),
  TranslationLanguage('ru', 'Russian', 'ru', 'RU', 'RU'),
  TranslationLanguage('sk', 'Slovak', 'sk', 'SK', 'SK'),
  TranslationLanguage('sl', 'Slovenian', 'sl', 'SL', 'SL'),
  TranslationLanguage('sr', 'Serbian', 'sr', null, null),
  TranslationLanguage('sr-Latn', 'Serbian (Latin)', 'sr', null, null, false, 'Serbian (Latin script)', 'Latn'),
  TranslationLanguage('sv', 'Swedish', 'sv', 'SV', 'SV'),
  TranslationLanguage('th', 'Thai', 'th', null, null),
  TranslationLanguage('tr', 'Turkish', 'tr', 'TR', 'TR'),
  TranslationLanguage('uk', 'Ukrainian', 'uk', 'UK', 'UK'),
  TranslationLanguage('ur', 'Urdu', 'ur', null, null, true),
  TranslationLanguage('vi', 'Vietnamese', 'vi', null, null),
  TranslationLanguage('zh-Hans', 'Chinese (Simplified)', 'zh-CN', 'ZH', 'ZH-HANS'),
  TranslationLanguage('zh-Hant', 'Chinese (Traditional)', 'zh-TW', 'ZH', 'ZH-HANT'),
];

TranslationLanguage? translationLanguage(String code) {
  for (final l in translationLanguages) {
    if (l.code == code) return l;
  }
  return null;
}

/// The prompt's name: the English name, or "the source language" for `auto`.
String translationPromptName(String code) {
  if (code == translationAuto) return translationAutoSourceName;
  final l = translationLanguage(code);
  return l == null ? code : (l.promptName ?? l.name);
}

/// The code without its script (`sr-Latn` → `sr`), for engines that only know the language (on-device ones).
String translationBaseCode(String code) =>
    translationLanguage(code)?.script != null && code.contains('-') ? code.substring(0, code.indexOf('-')) : code;

/// Every engine's output for [target]: [serbianLatin] when the target is written in Latin (`sr-Latn`).
String translationScriptOutput(String text, String target) =>
    translationLanguage(target)?.script == 'Latn' ? serbianLatin(text) : text;

const _serbianUpper = 'АБВГДЂЕЖЗИЈКЛЉМНЊОПРСТЋУФХЦЧЏШ';
const _serbianLatin = [
  'A', 'B', 'V', 'G', 'D', 'Đ', 'E', 'Ž', 'Z', 'I', 'J', 'K', 'L', 'Lj', 'M', 'N', 'Nj', 'O', 'P', 'R', 'S', 'T', //
  'Ć', 'U', 'F', 'H', 'C', 'Č', 'Dž', 'Š',
];
final Map<int, String> _serbianMap = () {
  final m = <int, String>{};
  final upper = _serbianUpper.runes.toList();
  for (var i = 0; i < upper.length; i++) {
    m[upper[i]] = _serbianLatin[i];
    m[String.fromCharCode(upper[i]).toLowerCase().runes.first] = _serbianLatin[i].toLowerCase();
  }
  return m;
}();
final Set<int> _serbianDigraphs = 'ЉЊЏ'.runes.toSet();

/// Serbian Cyrillic to Gaj's Latin (README, "Serbian (Latin)"); everything else is left as it is.
String serbianLatin(String text) {
  final cps = text.runes.toList();
  if (!cps.any(_serbianMap.containsKey)) return text;
  String? at(int i) => i >= 0 && i < cps.length ? String.fromCharCode(cps[i]) : null;
  bool upper(int i) {
    final c = at(i);
    return c != null && c.toLowerCase() != c;
  }

  bool cased(int i) {
    final c = at(i);
    return c != null && (c.toLowerCase() != c || c.toUpperCase() != c);
  }

  final out = StringBuffer();
  for (var i = 0; i < cps.length; i++) {
    final c = cps[i];
    var r = _serbianMap[c];
    if (r == null) {
      out.writeCharCode(c);
      continue;
    }
    if (_serbianDigraphs.contains(c) && (upper(i + 1) || (!cased(i + 1) && upper(i - 1)))) {
      r = r.toUpperCase();
    }
    out.write(r);
  }
  return out.toString();
}

/// Google's code; `auto` stays `auto`.
String translationGoogleCode(String code) =>
    code == translationAuto ? translationAuto : (translationLanguage(code)?.google ?? code);

const _aliases = {'iw': 'he', 'tl': 'fil', 'no': 'nb', 'nn': 'nb', 'in': 'id'};

/// The default target for an app locale such as `pt-BR` or `zh_Hant_TW`.
String translationAppTarget(String locale) {
  final loc = translationTrim(locale).replaceAll('_', '-');
  if (loc.isEmpty) return 'en';
  final low = loc.toLowerCase();
  for (final l in translationLanguages) {
    if (l.code.toLowerCase() == low) return l.code;
  }
  final parts = low.split('-');
  if (parts[0] == 'zh') {
    return parts.any((p) => const {'hant', 'tw', 'hk', 'mo'}.contains(p)) ? 'zh-Hant' : 'zh-Hans';
  }
  if (parts[0] == 'sr') return parts.contains('latn') ? 'sr-Latn' : 'sr';
  final base = _aliases[parts[0]] ?? parts[0];
  for (final l in translationLanguages) {
    if (l.code.toLowerCase() == base) return l.code;
  }
  return 'en';
}

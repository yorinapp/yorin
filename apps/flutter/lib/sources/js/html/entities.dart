/// HTML character references: numeric ones and the named ones manga sites actually use. Unknown names stay as written,
/// which is what browsers do for a name that is not a reference.
library;

const _named = <String, String>{
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', //
  'copy': '©', 'reg': '®', 'trade': '™', 'hellip': '…', 'mdash': '—', 'ndash': '–', 'minus': '−',
  'lsquo': '‘', 'rsquo': '’', 'sbquo': '‚', 'ldquo': '“', 'rdquo': '”', 'bdquo': '„', 'laquo': '«', 'raquo': '»',
  'lsaquo': '‹', 'rsaquo': '›', 'middot': '·', 'bull': '•', 'deg': '°', 'plusmn': '±', 'times': '×', 'divide': '÷',
  'frac12': '½', 'frac14': '¼', 'frac34': '¾', 'sup1': '¹', 'sup2': '²', 'sup3': '³', 'micro': 'µ', 'para': '¶',
  'sect': '§', 'cent': '¢', 'pound': '£', 'yen': '¥', 'euro': '€', 'curren': '¤', 'iexcl': '¡', 'iquest': '¿',
  'shy': '­', 'zwnj': '‌', 'zwj': '‍', 'lrm': '‎', 'rlm': '‏', 'ensp': ' ',
  'emsp': ' ', 'thinsp': ' ', 'larr': '←', 'rarr': '→', 'uarr': '↑', 'darr': '↓', 'harr': '↔',
  'hearts': '♥', 'star': '☆', 'starf': '★', 'check': '✓', 'dagger': '†', 'Dagger': '‡', 'prime': '′',
  'Prime': '″', 'oline': '‾', 'frasl': '⁄', 'tilde': '˜', 'circ': 'ˆ', 'acute': '´', 'uml': '¨', 'cedil': '¸',
  'ordf': 'ª', 'ordm': 'º', 'not': '¬', 'macr': '¯', 'brvbar': '¦', 'infin': '∞', 'ne': '≠', 'le': '≤', 'ge': '≥',
  'Agrave': 'À', 'Aacute': 'Á', 'Acirc': 'Â', 'Atilde': 'Ã', 'Auml': 'Ä', 'Aring': 'Å', 'AElig': 'Æ',
  'Ccedil': 'Ç', 'Egrave': 'È', 'Eacute': 'É', 'Ecirc': 'Ê', 'Euml': 'Ë', 'Igrave': 'Ì', 'Iacute': 'Í',
  'Icirc': 'Î', 'Iuml': 'Ï', 'ETH': 'Ð', 'Ntilde': 'Ñ', 'Ograve': 'Ò', 'Oacute': 'Ó', 'Ocirc': 'Ô', 'Otilde': 'Õ',
  'Ouml': 'Ö', 'Oslash': 'Ø', 'Ugrave': 'Ù', 'Uacute': 'Ú', 'Ucirc': 'Û', 'Uuml': 'Ü', 'Yacute': 'Ý',
  'THORN': 'Þ', 'szlig': 'ß', 'agrave': 'à', 'aacute': 'á', 'acirc': 'â', 'atilde': 'ã', 'auml': 'ä',
  'aring': 'å', 'aelig': 'æ', 'ccedil': 'ç', 'egrave': 'è', 'eacute': 'é', 'ecirc': 'ê', 'euml': 'ë',
  'igrave': 'ì', 'iacute': 'í', 'icirc': 'î', 'iuml': 'ï', 'eth': 'ð', 'ntilde': 'ñ', 'ograve': 'ò',
  'oacute': 'ó', 'ocirc': 'ô', 'otilde': 'õ', 'ouml': 'ö', 'oslash': 'ø', 'ugrave': 'ù', 'uacute': 'ú',
  'ucirc': 'û', 'uuml': 'ü', 'yacute': 'ý', 'thorn': 'þ', 'yuml': 'ÿ', 'OElig': 'Œ', 'oelig': 'œ', 'Scaron': 'Š',
  'scaron': 'š', 'Yuml': 'Ÿ', 'fnof': 'ƒ',
};

/// Windows-1252 code points that HTML maps numeric references 0x80–0x9F to.
const _windows1252 = <int, int>{
  0x80: 0x20ac, 0x82: 0x201a, 0x83: 0x0192, 0x84: 0x201e, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, //
  0x88: 0x02c6, 0x89: 0x2030, 0x8a: 0x0160, 0x8b: 0x2039, 0x8c: 0x0152, 0x8e: 0x017d, 0x91: 0x2018, 0x92: 0x2019,
  0x93: 0x201c, 0x94: 0x201d, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02dc, 0x99: 0x2122, 0x9a: 0x0161,
  0x9b: 0x203a, 0x9c: 0x0153, 0x9e: 0x017e, 0x9f: 0x0178,
};

final _reference = RegExp(r'&(#[0-9]{1,8};?|#[xX][0-9a-fA-F]{1,8};?|[a-zA-Z][a-zA-Z0-9]{1,31};?)');

/// Decodes the character references in [text]. [inAttribute] keeps `&name=` in URLs as written, as browsers do.
String decodeEntities(String text, {bool inAttribute = false}) {
  if (!text.contains('&')) return text;
  return text.replaceAllMapped(_reference, (match) {
    final body = match.group(1)!;
    final terminated = body.endsWith(';');
    final name = terminated ? body.substring(0, body.length - 1) : body;
    if (name.startsWith('#')) {
      final hex = name.length > 1 && (name[1] == 'x' || name[1] == 'X');
      final code = int.tryParse(name.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
      if (code == null) return match.group(0)!;
      return String.fromCharCode(_codePoint(code));
    }
    final value = _named[name];
    if (value == null) return match.group(0)!;
    if (!terminated) {
      // Legacy names without ';' only count outside attributes, and never before '=' or an alphanumeric there.
      if (inAttribute) return match.group(0)!;
      if (!const {'amp', 'lt', 'gt', 'quot', 'nbsp', 'copy', 'reg'}.contains(name)) return match.group(0)!;
    }
    return value;
  });
}

int _codePoint(int code) {
  if (code == 0 || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) return 0xfffd;
  return _windows1252[code] ?? code;
}

/// One row per source, whatever its languages (contracts/fixtures/sources/language-groups.json; iOS MangaCore
/// `SourceLanguageGroups`). Pure.
library;

/// What grouping reads of one source of one language.
class LanguageSource {
  const LanguageSource({required this.id, required this.name, required this.lang, this.repository = '', this.package});
  final String id;
  final String name;
  final String lang;

  /// The repository it came from; empty when unknown.
  final String repository;

  /// The extension package, for Mihon and Aniyomi APKs only.
  final String? package;
}

class LanguageSourceGroup {
  LanguageSourceGroup(this.id, this.name, this.sources);

  /// Stable across launches: what the remembered language uses.
  final String id;
  final String name;

  /// Input order.
  final List<LanguageSource> sources;
}

abstract final class SourceLanguageGroups {
  /// Trimmed, lowercased, `_` as `-`; empty and `multi` are `all`.
  static String code(String language) {
    final code = language.trim().toLowerCase().replaceAll('_', '-');
    return code.isEmpty || code == 'multi' ? 'all' : code;
  }

  /// The names a repository may write as a source's language suffix.
  static const languageNames = <String, List<String>>{
    'ar': ['arabic', 'العربية'],
    'de': ['german', 'deutsch'],
    'en': ['english'],
    'es': ['spanish', 'español'],
    'es-419': ['latin american spanish', 'español latinoamérica'],
    'fr': ['french', 'français'],
    'id': ['indonesian', 'bahasa indonesia'],
    'it': ['italian', 'italiano'],
    'ja': ['japanese', '日本語'],
    'ko': ['korean', '한국어'],
    'pl': ['polish', 'polski'],
    'pt': ['portuguese', 'português'],
    'pt-br': ['portuguese (brazil)', 'português (brasil)'],
    'ru': ['russian', 'русский'],
    'th': ['thai', 'ไทย'],
    'tr': ['turkish', 'türkçe'],
    'vi': ['vietnamese', 'tiếng việt'],
    'zh': ['chinese', '中文'],
    'zh-hans': ['chinese (simplified)', '简体中文'],
    'zh-hant': ['chinese (traditional)', '繁體中文'],
  };

  /// The name without one trailing `(x)` or `[x]` that says the source's own language.
  static String strippedName(String name, String lang) {
    final trimmed = name.trim();
    if (!trimmed.endsWith(')') && !trimmed.endsWith(']')) return trimmed;
    final open = trimmed.lastIndexOf(trimmed.endsWith(')') ? '(' : '[');
    if (open < 0) return trimmed;
    final inner = trimmed.substring(open + 1, trimmed.length - 1);
    if (inner.contains(RegExp(r'[()\[\]]'))) return trimmed;
    final written = inner.trim().toLowerCase();
    if (written.isEmpty) return trimmed;
    final own = code(lang);
    final codes = [own, own.split('-').first];
    final matches = codes.contains(code(written)) ||
        codes.any((c) => languageNames[c]?.contains(written) ?? false) ||
        (own == 'all' && written == 'multi');
    final rest = trimmed.substring(0, open).trim();
    return matches && rest.isNotEmpty ? rest : trimmed;
  }

  /// Sources that are the same source in different languages, in input order.
  static List<LanguageSourceGroup> group(List<LanguageSource> sources) {
    final groups = <String, LanguageSourceGroup>{};
    final seen = <String, int>{};
    for (final source in sources) {
      final name = strippedName(source.name, source.lang);
      final key = source.package != null ? 'pkg:${source.package}' : 'name:${source.repository}:${name.toLowerCase()}';
      // The k-th source of one language under a key goes to the key's k-th group.
      final language = '$key\u0000${code(source.lang)}';
      final turn = (seen[language] ?? 0) + 1;
      seen[language] = turn;
      final id = turn == 1 ? key : '$key#$turn';
      groups.putIfAbsent(id, () => LanguageSourceGroup(id, name, [])).sources.add(source);
    }
    return groups.values.toList();
  }

  /// Whether a source in [lang] shows: `all` always does, and no chosen languages means no filter.
  static bool isVisible(String lang, Iterable<String> languages, {bool showEvery = false}) {
    final own = code(lang);
    return showEvery || languages.isEmpty || own == 'all' || languages.any((l) => code(l) == own);
  }

  /// The order of a source's languages: the user's (without `all`), then `all`, then the rest by code.
  static List<T> ordered<T>(List<T> items, List<String> languages, String Function(T) lang) {
    final rank = <String, int>{};
    for (final language in languages.map(code)) {
      if (language != 'all') rank.putIfAbsent(language, () => rank.length);
    }
    rank['all'] = rank.length;
    final other = rank.length;
    final indexed = [for (var i = 0; i < items.length; i++) (i, code(lang(items[i])), items[i])];
    indexed.sort((a, b) {
      final first = rank[a.$2] ?? other;
      final second = rank[b.$2] ?? other;
      if (first != second) return first.compareTo(second);
      return a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$3];
  }

  /// The one a row opens: the language used last for this group, else the first in menu order; null when nothing
  /// shows. [visible] is in menu order.
  static T? opens<T>(List<T> visible, String Function(T) lang, {String? lastUsed}) {
    final last = lastUsed == null ? null : code(lastUsed);
    for (final item in visible) {
      if (code(lang(item)) == last) return item;
    }
    return visible.isEmpty ? null : visible.first;
  }

  /// "EN", "PT-BR", "MULTI".
  static String shortCode(String lang) {
    final own = code(lang);
    return own == 'all' ? 'MULTI' : own.toUpperCase();
  }

  /// The Add repo pick list names up to this many languages and counts more.
  static const namedLanguages = 2;
}

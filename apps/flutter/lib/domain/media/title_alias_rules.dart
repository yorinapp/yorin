/// Which name a title label shows under "English titles" (port of `TitleAliasRules.display` and `otherName`,
/// `docs/english-titles.md`). Only anime have an English name ([hasKind] false shows the title as it is).
library;

abstract final class TitleAliasRules {
  /// NFKC-ish folding: lowercase, everything but letters and digits to spaces, spaces collapsed.
  static String normalise(String title) {
    final known = _normalised.remove(title);
    final key = known ?? title.toLowerCase().replaceAll(_separators, ' ').trim();
    // Kept most recent last; labels ask for the same titles on every build (Library cells, Recents rows).
    _normalised[title] = key;
    if (_normalised.length > 2048) _normalised.remove(_normalised.keys.first);
    return key;
  }

  static final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
  static final _normalised = <String, String>{};

  static String? _cleaned(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  /// The title a label shows: the English one while the switch is on and it is known and different.
  static String display({required String title, required bool hasKind, required bool englishOn, String? english}) {
    final cleaned = _cleaned(english);
    if (!englishOn || !hasKind || cleaned == null || normalise(cleaned) == normalise(title)) return title;
    return cleaned;
  }

  /// The other name, for a title page's second line: the original while English is shown, otherwise the English
  /// one when known and different.
  static String? otherName({required String title, required bool hasKind, required bool englishOn, String? english}) {
    final cleaned = _cleaned(english);
    if (!hasKind || cleaned == null || normalise(cleaned) == normalise(title)) return null;
    return englishOn ? title : cleaned;
  }
}

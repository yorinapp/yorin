/// `groupAvailable` (iOS `SourceGrouping`, fixture `contracts/fixtures/sources/group-cases.json`): the sources a
/// repository offers, grouped by language for the pick list. Pure.
library;

/// What the grouping reads of one extension.
class AvailableSource {
  const AvailableSource({
    required this.id,
    required this.name,
    required this.lang,
    this.popular = false,
    this.runnable = true,
    this.installed = false,
    this.updated = 0,
  });
  final String id;
  final String name;
  final String lang;
  final bool popular;
  final bool runnable;
  final bool installed;

  /// Seconds since the epoch of its last update, for the newest-first order.
  final int updated;
}

enum SourceOrder { popular, az, newest }

class LanguageGroup {
  const LanguageGroup({
    required this.lang,
    required this.open,
    required this.count,
    required this.ids,
    required this.visible,
    required this.more,
    required this.ticked,
  });
  final String lang;
  final bool open;
  final int count;
  final List<String> ids;
  final int visible;
  final int more;
  final List<String> ticked;
}

class SourceGroups {
  const SourceGroups({required this.sections, required this.leftOut, required this.total});
  final List<LanguageGroup> sections;

  /// Sources this build cannot run.
  final int leftOut;
  final int total;
}

abstract final class SourceGrouping {
  static const previewRows = 5;

  static String _key(String language) {
    final code = language.trim().toLowerCase();
    return code.isEmpty || code == 'multi' ? 'all' : code;
  }

  static int _compare(AvailableSource a, AvailableSource b, SourceOrder order) {
    if (order == SourceOrder.popular && a.popular != b.popular) return a.popular ? -1 : 1;
    if (order == SourceOrder.newest && a.updated != b.updated) return b.updated.compareTo(a.updated);
    final left = a.name.toLowerCase();
    final right = b.name.toLowerCase();
    return left != right ? left.compareTo(right) : a.id.compareTo(b.id);
  }

  /// Languages the user picked come first, in their order and open (five rows, the popular ones ticked); the other
  /// languages follow folded, the biggest first. Inside a language: popular first, newest first or by name.
  static SourceGroups groupAvailable(List<AvailableSource> sources, {required List<String> languages, SourceOrder order = SourceOrder.popular}) {
    var leftOut = 0;
    final byLanguage = <String, List<AvailableSource>>{};
    final spelling = <String, String>{};
    for (final source in sources.where((s) => !s.installed)) {
      if (!source.runnable) {
        leftOut++;
        continue;
      }
      final key = _key(source.lang);
      byLanguage.putIfAbsent(key, () => []).add(source);
      spelling[key] ??= key == 'all' ? 'all' : source.lang;
    }
    final mine = <String>[];
    for (final language in languages) {
      if (!mine.contains(_key(language))) mine.add(_key(language));
    }
    for (final language in languages) {
      spelling[_key(language)] = _key(language) == 'all' ? 'all' : language;
    }
    final open = mine.where(byLanguage.containsKey).toList();
    final rest = byLanguage.keys.where((k) => !mine.contains(k)).toList()
      ..sort((a, b) {
        final left = byLanguage[a]!.length;
        final right = byLanguage[b]!.length;
        return left != right ? right.compareTo(left) : a.compareTo(b);
      });
    final sections = <LanguageGroup>[];
    for (final code in [...open, ...rest]) {
      final sorted = [...?byLanguage[code]]..sort((a, b) => _compare(a, b, order));
      final isOpen = open.contains(code);
      final visible = isOpen ? (previewRows < sorted.length ? previewRows : sorted.length) : 0;
      sections.add(LanguageGroup(
        lang: spelling[code] ?? code,
        open: isOpen,
        count: sorted.length,
        ids: [for (final s in sorted) s.id],
        visible: visible,
        more: sorted.length - visible,
        ticked: isOpen ? [for (final s in sorted) if (s.popular) s.id] : const [],
      ));
    }
    return SourceGroups(sections: sections, leftOut: leftOut, total: sections.fold(0, (n, s) => n + s.count));
  }
}

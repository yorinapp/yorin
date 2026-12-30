/// A source in every language it has, as a list shows it (iOS `SourceGroupRow`, `SourcesRepoPicker.swift`). Pure.
library;

import 'source_language_groups.dart';

/// Where an installed source came from, as grouping reads it.
class SourceOrigin {
  const SourceOrigin({this.repository = '', this.package});
  final String repository;

  /// The extension package, for Mihon and Aniyomi extensions only.
  final String? package;
}

class SourceGroupRow<T> {
  SourceGroupRow({
    required this.id,
    required this.name,
    required this.members,
    required this.ids,
    required this.open,
    required this.openId,
    this.otherLanguages = 0,
  });

  final String id;
  final String name;

  /// The languages that show, in menu order; never empty.
  final List<T> members;

  /// The source ids of [members], as Browse pins and hides them.
  final List<int> ids;

  /// What tapping the row opens.
  final T open;
  final int openId;

  /// Languages left out by the Source languages setting.
  final int otherLanguages;

  /// Its name appears in another row too, so the row says which runtime it is.
  bool ambiguous = false;

  List<String> get keys => [for (final id in ids) '$id'];
  bool isPinned(Set<String> pinned) => keys.any(pinned.contains);
  bool contains(int id) => ids.contains(id);

  /// The groups of [sources], A to Z, without hidden sources and languages the settings leave out. Groups are made
  /// from every source first, so their ids don't change with the filters. [always] stays whatever its language.
  static List<SourceGroupRow<T>> make<T>(
    List<T> sources, {
    required int Function(T) idOf,
    required String Function(T) nameOf,
    required String Function(T) langOf,
    SourceOrigin? Function(T)? originOf,
    Set<String> hidden = const {},
    List<String> languages = const [],
    bool showEvery = false,
    Set<int> always = const {},
    String? Function(String group)? remembered,
  }) {
    final items = <String, T>{};
    final inputs = [
      for (final source in sources)
        () {
          final id = '${idOf(source)}';
          items[id] = source;
          final origin = originOf?.call(source);
          return LanguageSource(
            id: id,
            name: nameOf(source),
            lang: langOf(source),
            repository: origin?.repository ?? '',
            package: origin?.package,
          );
        }(),
    ];
    final rows = <SourceGroupRow<T>>[];
    for (final group in SourceLanguageGroups.group(inputs)) {
      final present = [for (final s in group.sources) if (!hidden.contains(s.id)) s];
      final shown = SourceLanguageGroups.ordered(
        [
          for (final s in present)
            if (always.contains(int.parse(s.id)) || SourceLanguageGroups.isVisible(s.lang, languages, showEvery: showEvery)) s,
        ],
        languages,
        (s) => s.lang,
      );
      final first = SourceLanguageGroups.opens(shown, (s) => s.lang, lastUsed: remembered?.call(group.id));
      if (first == null) continue;
      rows.add(SourceGroupRow<T>(
        id: group.id,
        name: group.name,
        members: [for (final s in shown) items[s.id] as T],
        ids: [for (final s in shown) int.parse(s.id)],
        open: items[first.id] as T,
        openId: int.parse(first.id),
        otherLanguages: present.length - shown.length,
      ));
    }
    final names = <String, int>{};
    for (final row in rows) {
      names.update(row.name.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
    }
    for (final row in rows) {
      row.ambiguous = names[row.name.toLowerCase()]! > 1;
    }
    return rows..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}

// MARK: Pick what to install

/// One entry a repository offers, of any format.
class SourcePick {
  const SourcePick({
    required this.id,
    required this.name,
    required this.lang,
    this.languages = const [],
    this.repository = '',
    this.package,
    this.popular = false,
    this.runnable = true,
    this.installed = false,
  });

  final String id;
  final String name;

  /// Its one language code, as grouping reads it; empty for entries without one.
  final String lang;

  /// Every language it serves (a Mihon extension has several); empty for entries without one.
  final List<String> languages;
  final String repository;
  final String? package;
  final bool popular;
  final bool runnable;
  final bool installed;
}

/// A source of a repository in every language it has.
class SourcePickGroup {
  const SourcePickGroup({required this.id, required this.name, required this.picks, required this.languages, required this.wanted});

  final String id;
  final String name;
  final List<SourcePick> picks;

  /// The languages that show, in the user's order; empty when the source has none to say.
  final List<String> languages;

  /// What installing it takes: the picks in a language that shows, or all when none does.
  final List<SourcePick> wanted;

  bool get installed => wanted.every((p) => p.installed);
  bool get runnable => wanted.any((p) => p.runnable);
  bool get popular => picks.any((p) => p.popular);

  /// The ids a tick on this row ticks.
  List<String> get ids => [for (final p in wanted) if (p.runnable && !p.installed) p.id];

  bool isTicked(Set<String> ticked) => picks.any((p) => ticked.contains(p.id));
}

/// A repository's sources as the user sees them: theirs, and the ones only in other languages.
class SourcePickList {
  const SourcePickList({this.shown = const [], this.others = const [], this.hiddenEntries = 0, this.entries = 0, this.languageCount = 0});

  factory SourcePickList.make(List<SourcePick> picks, {List<String> languages = const [], bool showEvery = false}) {
    bool shows(String lang) => SourceLanguageGroups.isVisible(lang, languages, showEvery: showEvery);
    final byId = <String, SourcePick>{};
    for (final pick in picks) {
      byId.putIfAbsent(pick.id, () => pick);
    }
    final shown = <SourcePickGroup>[];
    final others = <SourcePickGroup>[];
    var hidden = 0;
    final grouped = SourceLanguageGroups.group([
      for (final p in picks) LanguageSource(id: p.id, name: p.name, lang: p.lang, repository: p.repository, package: p.package),
    ]);
    for (final group in grouped) {
      final members = [for (final s in group.sources) byId[s.id]!];
      final seen = <String>{};
      final visible = [
        for (final m in members)
          for (final lang in m.languages)
            if (shows(lang) && seen.add(SourceLanguageGroups.code(lang))) lang,
      ];
      final wanted = [for (final m in members) if (m.languages.isEmpty || m.languages.any(shows)) m];
      final row = SourcePickGroup(
        id: group.id,
        name: group.name,
        picks: members,
        languages: SourceLanguageGroups.ordered(
          wanted.isEmpty ? [for (final m in members) ...m.languages] : visible,
          languages,
          (l) => l,
        ),
        wanted: wanted.isEmpty ? members : wanted,
      );
      if (wanted.isEmpty) {
        others.add(row);
        hidden += members.length;
      } else {
        shown.add(row);
      }
    }
    // Popular first, then A to Z; what does not run here goes last.
    int order(SourcePickGroup a, SourcePickGroup b) {
      if (a.runnable != b.runnable) return a.runnable ? -1 : 1;
      if (a.popular != b.popular) return a.popular ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }

    shown.sort(order);
    others.sort(order);
    final codes = {
      for (final p in picks)
        for (final l in p.languages)
          if (SourceLanguageGroups.code(l) != 'all') SourceLanguageGroups.code(l),
    };
    return SourcePickList(shown: shown, others: others, hiddenEntries: hidden, entries: picks.length, languageCount: codes.length);
  }

  final List<SourcePickGroup> shown;
  final List<SourcePickGroup> others;

  /// Entries only in other languages.
  final int hiddenEntries;
  final int entries;

  /// Every language of the repository.
  final int languageCount;

  List<SourcePickGroup> get all => [...shown, ...others];

  /// How many of the shown sources are in a language.
  int count(String language) {
    final code = SourceLanguageGroups.code(language);
    return shown.where((g) => g.languages.any((l) => SourceLanguageGroups.code(l) == code)).length;
  }

  /// The rows ticked when a repository opens: the popular ones, or all of a short list.
  Set<String> get seed {
    final popular = [for (final g in shown) if (g.popular) g];
    final chosen = popular.isEmpty && shown.where((g) => g.ids.isNotEmpty).length <= 3 ? shown : popular;
    return {for (final g in chosen) ...g.ids};
  }

  /// Rows with something ticked: what "install N" counts.
  int chosen(Set<String> ticked) => all.where((g) => g.isTicked(ticked)).length;
}

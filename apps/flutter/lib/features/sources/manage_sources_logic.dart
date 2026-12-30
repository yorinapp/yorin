/// The Manage sources page's rules (iOS `ManagedSourceItem` and `ManageSourcesLogic`): search, sections, repository
/// groups, what a removal takes with it and how many library titles it touches. Pure, so it is tested on its own.
library;

import 'repository_siblings.dart' as siblings;
import '../../l10n/l10n.dart';

/// The page's sections, in order.
enum ManagedSection {
  repositories,
  sources,
  addons,
  servers;

  /// The section's header, in the device's language.
  String get title => switch (this) {
        repositories => currentL10n().browseManagedRepositories,
        sources => currentL10n().browseManagedInstalled,
        addons => currentL10n().browseManagedAddons,
        servers => currentL10n().browseManagedServers,
      };
}

/// What an item is, with what removing it needs.
sealed class ManagedKind {
  const ManagedKind();
}

/// A manga repository (JS index or Mihon/Aniyomi repo).
class ManagedMangaRepository extends ManagedKind {
  const ManagedMangaRepository(this.url);
  final String url;
  @override
  bool operator ==(Object other) => other is ManagedMangaRepository && other.url == url;
  @override
  int get hashCode => Object.hash('mangaRepo', url);
}

/// An installed extension by its catalog id (`js:<pkg>`, `mihon:<pkg>`).
class ManagedPackage extends ManagedKind {
  const ManagedPackage(this.entryId);
  final String entryId;
  @override
  bool operator ==(Object other) => other is ManagedPackage && other.entryId == entryId;
  @override
  int get hashCode => Object.hash('package', entryId);
}

class ManagedMediaRepository extends ManagedKind {
  const ManagedMediaRepository(this.url);
  final String url;
  @override
  bool operator ==(Object other) => other is ManagedMediaRepository && other.url == url;
  @override
  int get hashCode => Object.hash('mediaRepo', url);
}

class ManagedMediaSource extends ManagedKind {
  const ManagedMediaSource(this.id);
  final int id;
  @override
  bool operator ==(Object other) => other is ManagedMediaSource && other.id == id;
  @override
  int get hashCode => Object.hash('mediaSource', id);
}

class ManagedStremioAddon extends ManagedKind {
  const ManagedStremioAddon(this.key);
  final String key;
  @override
  bool operator ==(Object other) => other is ManagedStremioAddon && other.key == key;
  @override
  int get hashCode => Object.hash('stremio', key);
}

/// One thing on the page.
class ManagedSourceItem {
  const ManagedSourceItem({
    required this.kind,
    required this.section,
    required this.title,
    this.subtitle = '',
    this.iconUrl,
    this.repository,
    this.sourceIds = const [],
    this.isBroken = false,
    this.enabled,
  });

  final ManagedKind kind;
  final ManagedSection section;
  final String title;
  final String subtitle;
  final String? iconUrl;

  /// For a source: the repository it was installed from.
  final String? repository;

  /// The source ids library titles would use.
  final List<int> sourceIds;
  final bool isBroken;

  /// The on/off switch, for what has one (Stremio add-ons).
  final bool? enabled;

  bool get isRepository => kind is ManagedMangaRepository || kind is ManagedMediaRepository;

  String? get repositoryUrl => switch (kind) {
        ManagedMangaRepository(:final url) || ManagedMediaRepository(:final url) => url,
        _ => null,
      };
}

/// A group of installed sources: by the repository they came from, else by kind.
class ManagedGroup {
  const ManagedGroup({required this.id, required this.title, required this.items});
  final String id;
  final String title;
  final List<ManagedSourceItem> items;
}

abstract final class ManageSourcesLogic {
  /// Sections longer than this start collapsed (unless searching).
  static const collapseThreshold = 12;

  /// Groups with more rows than this start collapsed.
  static const groupCollapseThreshold = 8;

  static List<ManagedSourceItem> filter(List<ManagedSourceItem> items, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return [
      for (final item in items)
        if (item.title.toLowerCase().contains(q) || item.subtitle.toLowerCase().contains(q)) item,
    ];
  }

  /// Non-empty sections in page order, items by title.
  static List<(ManagedSection, List<ManagedSourceItem>)> grouped(List<ManagedSourceItem> items) => [
        for (final section in ManagedSection.values)
          if (items.where((i) => i.section == section).toList() case final list when list.isNotEmpty)
            (section, list..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()))),
      ];

  /// Installed rows under the repository they came from (named after the repository item, else its address), by
  /// name; rows with no repository follow, grouped by kind. Inside a group, broken rows first, then by title.
  static List<ManagedGroup> repositoryGroups(List<ManagedSourceItem> sources, List<ManagedSourceItem> repositories) {
    final byRepo = <String, List<ManagedSourceItem>>{};
    final names = <String, String>{};
    final loose = <String, List<ManagedSourceItem>>{};
    final looseTitles = <String, String>{};
    for (final item in sources) {
      final repo = item.repository;
      if (repo != null && repo.isNotEmpty) {
        final key = comparable(repo);
        byRepo.putIfAbsent(key, () => []).add(item);
        names[key] ??= repositories.where((r) => r.repositoryUrl != null && sameRepository(r.repositoryUrl!, repo)).firstOrNull?.title ??
            repositoryLabel(repo);
      } else {
        final (key, title) = switch (item.kind) {
          ManagedStremioAddon() => ('stremio', currentL10n().browseManagedStremioAddons),
          _ => ('other', currentL10n().browseManagedOtherSources),
        };
        loose.putIfAbsent(key, () => []).add(item);
        looseTitles[key] = title;
      }
    }
    int byName(ManagedGroup a, ManagedGroup b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
    return [
      ...[
        for (final MapEntry(:key, :value) in byRepo.entries)
          ManagedGroup(id: 'repo:$key', title: names[key] ?? key, items: _sortedRows(value)),
      ]..sort(byName),
      ...[
        for (final MapEntry(:key, :value) in loose.entries)
          ManagedGroup(id: 'kind:$key', title: looseTitles[key] ?? key, items: _sortedRows(value)),
      ]..sort(byName),
    ];
  }

  static List<ManagedSourceItem> _sortedRows(List<ManagedSourceItem> rows) => [...rows]
    ..sort((a, b) {
      if (a.isBroken != b.isBroken) return a.isBroken ? -1 : 1;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });

  /// A group is open when it is small, or searching, unless the user flipped it.
  static bool isExpanded(ManagedGroup group, {required bool searching, required Set<String> flipped}) {
    if (searching) return true;
    return (group.items.length <= groupCollapseThreshold) != flipped.contains(group.id);
  }

  static bool startsCollapsed(int count, {required bool searching}) => !searching && count > collapseThreshold;

  /// The same address written two ways: case, trailing slashes and http/https don't count.
  static bool sameRepository(String a, String b) => comparable(a) == comparable(b);

  static String comparable(String text) {
    var value = text.trim().toLowerCase();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.startsWith('http://')) value = 'https://${value.substring('http://'.length)}';
    return value;
  }

  /// iOS `AppModel.repositoryLabel`: the GitHub repository for raw.githubusercontent links, the account for github.io
  /// pages, else the host without `www.`; the address when it has no host.
  static String repositoryLabel(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.host.isEmpty) return url;
    return siblings.repositoryLabel(parsed);
  }

  /// The installed sources that came from [repository].
  static List<ManagedSourceItem> sourcesOf(ManagedSourceItem repository, List<ManagedSourceItem> items) {
    final url = repository.repositoryUrl;
    if (url == null) return const [];
    return [
      for (final item in items)
        if (item.section == ManagedSection.sources && item.repository != null && sameRepository(item.repository!, url)) item,
    ];
  }

  /// What removing [selected] removes: the items, plus (with [includeSources]) the sources their repositories
  /// installed. Sources come before repositories, each once.
  static List<ManagedSourceItem> removal(List<ManagedSourceItem> selected, List<ManagedSourceItem> items, {required bool includeSources}) {
    final extra = includeSources ? [for (final r in selected.where((s) => s.isRepository)) ...sourcesOf(r, items)] : const <ManagedSourceItem>[];
    final all = [...selected, ...extra];
    final ordered = [...all.where((i) => !i.isRepository), ...all.where((i) => i.isRepository)];
    final seen = <ManagedKind>{};
    return [for (final item in ordered) if (seen.add(item.kind)) item];
  }

  /// Sources the repositories in [selected] installed that are not selected themselves.
  static List<ManagedSourceItem> extraSources(List<ManagedSourceItem> selected, List<ManagedSourceItem> items) {
    final chosen = {for (final s in selected) s.kind};
    final seen = <ManagedKind>{};
    return [
      for (final r in selected.where((s) => s.isRepository))
        for (final source in sourcesOf(r, items))
          if (!chosen.contains(source.kind) && seen.add(source.kind)) source,
    ];
  }

  /// Library titles on any of the items' sources.
  static int libraryCount(List<ManagedSourceItem> items, Map<int, int> counts) =>
      {for (final i in items) ...i.sourceIds}.fold(0, (n, id) => n + (counts[id] ?? 0));

  /// "Remove “X”?" or "Remove 3 items?".
  static String title(List<ManagedSourceItem> items) =>
      items.length == 1 ? currentL10n().browseRemoveNamed(items.first.title) : currentL10n().browseRemoveItems(items.length);

  /// The confirmation's message (iOS `confirmationMessage`).
  static String message(List<ManagedSourceItem> selected, List<ManagedSourceItem> items, Map<int, int> counts, {required bool manga}) {
    final l10n = currentL10n();
    final extra = extraSources(selected, items);
    final lines = <String>[];
    if (extra.isNotEmpty) {
      final names = extra.take(3).map((e) => e.title).join(', ');
      lines.add(l10n.browseAlsoRemoveSources(extra.length > 3 ? l10n.browseAndMore(names, extra.length - 3) : names));
    }
    final all = removal(selected, items, includeSources: true);
    final titles = libraryCount(all, counts);
    if (titles > 0) {
      final use = all.length == 1 ? l10n.browseTitlesUseThis(titles) : l10n.browseTitlesUseThese(titles);
      lines.add('$use ${manga ? l10n.browseTheyStayMigrate : l10n.browseTheyStay}');
    }
    if (selected.any((i) => i.section == ManagedSection.servers)) {
      lines.add(l10n.browseServerPasswordForgotten);
    }
    return lines.isEmpty ? l10n.browseCantBeUndone : lines.join('\n\n');
  }

  /// The first of the item's (or its repository's) sources with library titles.
  static int? migrationSource(ManagedSourceItem item, List<ManagedSourceItem> items, Map<int, int> counts) {
    final covered = item.isRepository ? sourcesOf(item, items) : [item];
    for (final source in covered) {
      for (final id in source.sourceIds) {
        if ((counts[id] ?? 0) > 0) return id;
      }
    }
    return null;
  }

  /// The notes line: "3 installed · 2 in library · Can't be loaded".
  static String notes(ManagedSourceItem item, {required int libraryCount, int? installedCount}) => [
        if (installedCount != null && installedCount > 0) currentL10n().browseNotesInstalled(installedCount),
        if (libraryCount > 0) currentL10n().browseNotesInLibrary(libraryCount),
        if (item.isBroken) currentL10n().browseCantBeLoaded,
      ].join(' · ');
}

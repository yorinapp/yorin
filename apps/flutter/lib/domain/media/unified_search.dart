/// Search › All (port of `MediaCore/UnifiedSearch.swift`): results split by type like Stremio. "In your library"
/// first, then Movies, TV shows, Anime, Manga and Books, each a row with "See all". The views collect hits from
/// every place; this groups, de-duplicates and orders them.
library;

import 'media_text.dart';
import '../../l10n/l10n.dart';

enum SearchSection {
  library,
  movies,
  shows,
  anime,
  manga,

  /// Books and light novels of the catalogues (Open Library, Google Books, AniList), when Novels is on.
  books;

  /// The row's title, in the device's language.
  String get title => switch (this) {
        library => currentL10n().coreSearchInLibrary,
        movies => currentL10n().coreSearchMovies,
        shows => currentL10n().coreSearchShows,
        anime => currentL10n().coreModeAnime,
        manga => currentL10n().coreModeManga,
        books => currentL10n().coreSwitchNovels,
      };

  String get id => name;
}

/// A row of results of one section; `items` are all of them, `preview` what the row shows before "See all".
class SearchRow<Item> {
  const SearchRow({required this.section, required this.items, required this.previewLimit});

  final SearchSection section;
  final List<Item> items;
  final int previewLimit;

  String get id => section.name;

  List<Item> get preview => items.take(previewLimit).toList();

  /// "See all" shows when the row hides some.
  bool get hasMore => items.length > previewLimit;
}

/// One place in the results: a section's row once it has results, else its loading placeholder.
sealed class SearchSlot<Item> {
  const SearchSlot();

  SearchSection get section;

  /// The section: each appears once, so a lazy list never sees two children with one key.
  String get id => section.name;
}

final class SearchRowSlot<Item> extends SearchSlot<Item> {
  const SearchRowSlot(this.row);
  final SearchRow<Item> row;

  @override
  SearchSection get section => row.section;
}

final class SearchLoadingSlot<Item> extends SearchSlot<Item> {
  const SearchLoadingSlot(this.section);

  @override
  final SearchSection section;
}

abstract final class UnifiedSearch {
  /// The section an add-on catalog item of `type` belongs to (Stremio's `movie`, `series`, `anime`, `tv` …).
  static SearchSection? sectionForCatalogType(String type) => switch (type.toLowerCase()) {
    'movie' || 'movies' || 'film' => SearchSection.movies,
    'series' || 'show' || 'tv' || 'tvshow' || 'channel' => SearchSection.shows,
    'anime' => SearchSection.anime,
    _ => null,
  };

  /// The sections in display order, empty ones dropped. Within a section the first of each `key` stays; catalog
  /// sections drop what "In your library" already shows.
  static List<SearchRow<Item>> group<Item>(
    Map<SearchSection, List<Item>> hits,
    String Function(Item) key, {
    int previewLimit = 12,
  }) {
    final libraryKeys = {for (final item in hits[SearchSection.library] ?? <Item>[]) normalizedKey(key(item))};
    final rows = <SearchRow<Item>>[];
    for (final section in SearchSection.values) {
      final seen = <String>{};
      final items = (hits[section] ?? <Item>[]).where((item) {
        final k = normalizedKey(key(item));
        if (!seen.add(k)) return false;
        return section == SearchSection.library || !libraryKeys.contains(k);
      }).toList();
      if (items.isNotEmpty) rows.add(SearchRow(section: section, items: items, previewLimit: previewLimit));
    }
    return rows;
  }

  /// The results in section order: each section's row, or its placeholder while it is still loading.
  static List<SearchSlot<Item>> slots<Item>(List<SearchRow<Item>> rows, Set<SearchSection> loading) {
    final bySection = <SearchSection, SearchRow<Item>>{};
    for (final row in rows) {
      bySection.putIfAbsent(row.section, () => row);
    }
    return [
      for (final section in SearchSection.values)
        if (bySection[section] case final row?)
          SearchRowSlot<Item>(row)
        else if (loading.contains(section))
          SearchLoadingSlot<Item>(section),
    ];
  }

  /// A search started from inside a section shows only that section's types: the sections not in `sections` are
  /// dropped and "In your library" keeps only the titles whose own type (`librarySection`) is one of them.
  static Map<SearchSection, List<Item>> scoped<Item>(
    Map<SearchSection, List<Item>> hits,
    Set<SearchSection> sections,
    SearchSection? Function(Item) librarySection,
  ) {
    final kept = <SearchSection, List<Item>>{
      for (final e in hits.entries)
        if (sections.contains(e.key)) e.key: e.value,
    };
    final library = kept[SearchSection.library];
    if (library != null) {
      kept[SearchSection.library] = library.where((item) {
        final s = librarySection(item);
        return s != null && sections.contains(s);
      }).toList();
    }
    return kept;
  }

  /// Lowercased, accents and punctuation dropped, spaces collapsed: "Spirited Away!" and "spirited away" match.
  static String normalizedKey(String text) {
    final folded = foldMarks(text).toLowerCase();
    final kept = StringBuffer();
    for (final ch in codePoints(folded)) {
      kept.write(isAlphanumericChar(ch) ? ch : ' ');
    }
    return kept.toString().split(' ').where((w) => w.isNotEmpty).join(' ');
  }

  /// Whether a library title matches the query: every word of the query appears in the title (any order).
  static bool libraryMatches({required String title, required String query}) {
    final words = normalizedKey(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return false;
    final haystack = normalizedKey(title);
    return words.every(haystack.contains);
  }
}

/// J2K's global search (iOS `GlobalSearchModel`): the query runs on every enabled source (or only pinned ones), a few
/// at a time, and each source's first page shows as a horizontal row.
library;

import '../../domain/sources/source_language_groups.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../app/services/webview_service.dart' show WebPage;
import '../../data/db/records.dart';
import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import '../../sources/media/media_errors.dart' show ChallengeRequired;
import '../../sources/runtime/http_models.dart' show HttpChallengeException;
import '../browse/source_sections.dart' show languageName;
import 'search_logic.dart' show SourceSearch, duplicateManga;
import 'search_preferences.dart';

/// One manga a source returned, linked to its row in the database (iOS `BrowseItem`).
class SearchMangaItem {
  const SearchMangaItem({required this.record, required this.manga});

  final MangaRecord record;
  final SourceManga manga;

  int get id => record.id ?? 0;
  bool get favorite => record.favorite;

  SearchMangaItem withFavorite(bool favorite) => SearchMangaItem(record: record.copyWith(favorite: favorite), manga: manga);
}

sealed class SourceSearchState {
  const SourceSearchState();
}

class SourceSearchLoading extends SourceSearchState {
  const SourceSearchLoading();
}

class SourceSearchResults extends SourceSearchState {
  const SourceSearchResults(this.items);
  final List<SearchMangaItem> items;
}

class SourceSearchFailed extends SourceSearchState {
  const SourceSearchFailed(this.message, {this.challenge});
  final String message;

  /// The site to open when the failure is a Cloudflare check (iOS `.failed(_, challenge:)`).
  final WebPage? challenge;
}

/// The page to open in the in-app browser when [error] is a Cloudflare check (iOS `WebPage.challenge(in:)`).
WebPage? challengePageIn(Object error) => switch (error) {
      HttpChallengeException(:final url) => WebPage.challenge(url),
      ChallengeRequired(:final url) => WebPage.challenge(url),
      _ => null,
    };

/// One source's row; [order] is its place in the search order, which ties keep when rows are ranked.
class SourceSearchRow {
  const SourceSearchRow({required this.source, required this.state, this.order = 0});

  final MangaSource source;
  final SourceSearchState state;
  final int order;

  int get id => source.id;
  bool get isLoading => state is SourceSearchLoading;
  bool get hasResults => switch (state) {
        SourceSearchResults(:final items) => items.isNotEmpty,
        _ => false,
      };

  SourceSearchRow withState(SourceSearchState state) => SourceSearchRow(source: source, state: state, order: order);
}

class GlobalSearchState {
  const GlobalSearchState({this.query = '', this.rows = const []});
  final String query;
  final List<SourceSearchRow> rows;

  /// How many sources have answered, for the progress bar.
  int get finishedCount => rows.where((r) => !r.isLoading).length;
}

/// The sources global search uses: enabled languages, not hidden, pinned ones first (iOS `searchableSources`).
List<MangaSource> searchableSources(
  List<MangaSource> sources, {
  required Set<String> pinned,
  required Set<String> hidden,
  required Set<String> languages,
  required bool onlyPinned,
}) {
  bool isPinned(MangaSource s) => pinned.contains('${s.id}');
  final visible = sources.where((s) =>
      !hidden.contains('${s.id}') && (s.kind.isRemoteServer || SourceLanguageGroups.isVisible(s.lang, languages)));
  final candidates = onlyPinned ? visible.where(isPinned).toList() : visible.toList();
  candidates.sort((a, b) {
    if (isPinned(a) != isPinned(b)) return isPinned(a) ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return candidates;
}

/// J2K moves sources with results above those still loading, then those without results, then failures; within each
/// group the search order stays.
List<SourceSearchRow> rankRows(List<SourceSearchRow> rows) {
  int rank(SourceSearchState s) => switch (s) {
        SourceSearchResults(:final items) => items.isEmpty ? 2 : 0,
        SourceSearchLoading() => 1,
        SourceSearchFailed() => 3,
      };
  return [...rows]..sort((a, b) {
      final l = rank(a.state);
      final r = rank(b.state);
      return l != r ? l.compareTo(r) : a.order.compareTo(b.order);
    });
}

/// The rows to show: all of them, or with [onlyWithResults] those with results and those still loading.
List<SourceSearchRow> visibleRows(List<SourceSearchRow> rows, {required bool onlyWithResults}) =>
    onlyWithResults ? [for (final r in rows) if (r.hasResults || r.isLoading) r] : rows;

/// "English" under a source's name in its row.
String sourceLanguageLabel(MangaSource source) => languageName(source.lang);

class GlobalSearchNotifier extends Notifier<GlobalSearchState> {
  GlobalSearchNotifier(this.scope);

  /// Tells instances apart (the Search tab's and the results page's each have their own).
  final String scope;

  /// Sources searched at once. J2K uses 5.
  static const concurrency = 5;

  /// Bumped by every [search], so answers to an old query are dropped.
  int _generation = 0;

  @override
  GlobalSearchState build() => const GlobalSearchState();

  /// Searches [query] on the usual selection of sources, or on [only] in that order; [excluding] leaves one out
  /// (migration searches every other source).
  Future<void> search(String query, {int? excluding, List<MangaSource>? only}) async {
    final generation = ++_generation;
    final preferences = ref.read(searchPreferencesProvider);
    final sources = only ??
        searchableSources(
          [for (final s in ref.read(browseSourcesProvider)) if (s.id != excluding) s],
          pinned: preferences.pinned,
          hidden: preferences.hidden,
          languages: preferences.languages,
          onlyPinned: preferences.onlyPinned,
        );
    state = GlobalSearchState(
      query: query,
      rows: [
        for (final (i, s) in sources.indexed) SourceSearchRow(source: s, state: const SourceSearchLoading(), order: i),
      ],
    );
    final pending = sources.iterator;
    Future<void> worker() async {
      while (generation == _generation && pending.moveNext()) {
        await _searchOne(pending.current, query, generation);
      }
    }

    await Future.wait([for (var i = 0; i < concurrency && i < sources.length; i++) worker()]);
  }

  /// Stops the searches still waiting; results so far stay.
  void cancel() => _generation++;

  Future<void> _searchOne(MangaSource source, String query, int generation) async {
    SourceSearchState result;
    try {
      // A source that hangs fails alone after 25 s (iOS `UnifiedSearch.sourceTimeout`).
      final page = await source.search(query, 1).timeout(SourceSearch.timeout);
      final repository = ref.read(mangaRepositoryProvider);
      result = SourceSearchResults([
        for (final manga in page.mangas)
          SearchMangaItem(record: repository.networkToLocal(manga, source.id), manga: manga),
      ]);
    } catch (error) {
      result = SourceSearchFailed(_describe(error), challenge: challengePageIn(error));
    }
    if (!ref.mounted || generation != _generation) return;
    final rows = [
      for (final r in state.rows)
        if (r.id == source.id) r.withState(result) else r,
    ];
    state = GlobalSearchState(query: state.query, rows: rankRows(rows));
  }

  /// Searches one source again (after a Cloudflare check was passed).
  Future<void> retry(int sourceId) async {
    final row = state.rows.where((r) => r.id == sourceId).firstOrNull;
    if (row == null) return;
    state = GlobalSearchState(
      query: state.query,
      rows: [for (final r in state.rows) if (r.id == sourceId) r.withState(const SourceSearchLoading()) else r],
    );
    await _searchOne(row.source, state.query, _generation);
  }

  /// Marks a result as in or out of the library after it was added from the row.
  void setFavorite(int mangaId, bool favorite) {
    state = GlobalSearchState(
      query: state.query,
      rows: [
        for (final row in state.rows)
          if (row.state case SourceSearchResults(:final items) when items.any((i) => i.id == mangaId))
            row.withState(SourceSearchResults([for (final i in items) i.id == mangaId ? i.withFavorite(favorite) : i]))
          else
            row,
      ],
    );
  }

  /// Adds or removes a result from the library (the duplicate check runs before, in the page).
  void toggleFavorite(SearchMangaItem item) {
    final favorite = !item.favorite;
    ref.read(mangaRepositoryProvider).setFavorite(item.id, favorite);
    setFavorite(item.id, favorite);
  }

  /// Library entries that are probably the same series as [item] (iOS `DuplicateFinder`).
  List<MangaRecord> duplicatesOf(SearchMangaItem item) => duplicateManga(
        item.record,
        [for (final entry in ref.read(mangaRepositoryProvider).library()) entry.manga],
      );

  /// Re-reads favourites after the details page may have changed them.
  void refreshLibraryState() {
    final repository = ref.read(mangaRepositoryProvider);
    for (final row in state.rows) {
      if (row.state case SourceSearchResults(:final items)) {
        for (final item in items) {
          final fresh = repository.byId(item.id);
          if (fresh != null && fresh.favorite != item.favorite) setFavorite(item.id, fresh.favorite);
        }
      }
    }
  }

  static String _describe(Object error) {
    final text = '$error';
    return text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text;
  }
}

/// The [globalSearchProvider] scope of the [index]th global search results page: every page has its own.
String globalSearchPageScope(int index) => 'global-page-$index';

final globalSearchProvider = NotifierProvider.autoDispose.family<GlobalSearchNotifier, GlobalSearchState, String>(
  GlobalSearchNotifier.new,
);

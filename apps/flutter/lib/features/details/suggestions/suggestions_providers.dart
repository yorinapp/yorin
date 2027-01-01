/// State of the series page's Suggestions section (docs/suggestions.md): the remembered collapsed state, the two
/// rows' loads and what is already in the library. A row loads only while the section is built expanded, which a
/// sliver does lazily, so nothing is asked for a page the user has not scrolled to.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../data/db/repositories/track_repository.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/suggestions/suggestions_cache.dart';
import '../../../data/suggestions/suggestions_service.dart';
import '../../../domain/manga.dart';
import '../../../domain/media/media_http.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../sources/local/local_source.dart' show LocalMangaSource;
import '../../../sources/manga_source.dart';
import '../../library/title_aliases.dart' show titleAliasesProvider;
import '../../settings/settings_keys.dart';
import '../details_database.dart';

/// Whether the section is expanded; one choice for every series, kept under the iPhone app's key
/// (`DetailsExtras.moreLikeThisExpandedKey`).
const suggestionsExpandedKey = BoolKey('details.moreLikeThisExpanded', SettingKind.bool, true, synced: false);

/// The last action chosen in the recommendation sheet, per mode: `open` (Open in <source>) or `search`.
const suggestionsChoiceMangaKey = StringKey('details.suggestionsChoice.manga', SettingKind.string, 'open', synced: false);

/// The caches' saved text, on this device only.
const suggestionsCacheKey = StringKey('suggestions_cache_v1', SettingKind.string, '', synced: false);

/// The loader behind both rows. Overridable in tests.
final suggestionsServiceProvider = Provider<SuggestionsService>((ref) {
  final store = ref.watch(settingsStoreProvider).value;
  return SuggestionsService(
    http: DioMediaHttp(),
    cache: SuggestionsCache.decode(store?.get(suggestionsCacheKey)),
    persist: store == null ? null : (text) => store.set(suggestionsCacheKey, text),
  );
});

/// A series page's identity for the rows.
typedef SuggestionsSeries = ({int mangaId, int sourceId, String url, String title});

/// The From <source> row for a series; the cards are the source's own entries.
final fromSourceProvider = FutureProvider.autoDispose.family<List<SourceSuggestionItem>, SuggestionsSeries>((ref, series) async {
  final source = ref.read(sourceByIdProvider(series.sourceId));
  if (source == null) return const [];
  final other = ref.read(titleAliasesProvider).otherName(series.title);
  return ref.read(suggestionsServiceProvider).fromSource(
    source: source,
    series: SourceManga(url: series.url, title: series.title),
    altTitles: [?other],
  );
}, retry: (_, _) => null);

/// The Suggestions page's state: everything found so far, and whether scrolling can bring more.
typedef FullSourceList = ({List<SourceSuggestionItem> items, bool hasMore});

class FullFromSourceList extends AsyncNotifier<FullSourceList> {
  FullFromSourceList(this.series);

  final SuggestionsSeries series;
  FromSourcePager? _pager;
  bool _loading = false;

  @override
  Future<FullSourceList> build() async {
    _pager = null;
    _loading = false;
    final source = ref.read(sourceByIdProvider(series.sourceId));
    if (source == null) return (items: const <SourceSuggestionItem>[], hasMore: false);
    final other = ref.read(titleAliasesProvider).otherName(series.title);
    final pager = await ref.read(suggestionsServiceProvider).fromSourcePager(
      source: source,
      series: SourceManga(url: series.url, title: series.title),
      altTitles: [?other],
    );
    _pager = pager;
    return (items: pager.items(suggestionsFullCap), hasMore: pager.hasMore);
  }

  /// The next page of each query; called while the end of the list is on screen.
  Future<void> loadMore() async {
    final pager = _pager;
    if (pager == null || _loading || !pager.hasMore || (state.value?.items.length ?? 0) >= suggestionsFullCap) return;
    _loading = true;
    await pager.loadMore();
    if (!ref.mounted || pager != _pager) return;
    _loading = false;
    final items = pager.items(suggestionsFullCap);
    state = AsyncData((items: items, hasMore: pager.hasMore && items.length < suggestionsFullCap));
  }
}

final fullFromSourceProvider = AsyncNotifierProvider.autoDispose.family<FullFromSourceList, FullSourceList, SuggestionsSeries>(
  FullFromSourceList.new,
  retry: (_, _) => null,
);

/// Which rows a series of a source offers, by Settings › Library; both false with Suggestions off. Drives the
/// section and the series menu's Suggestions and Recommendations.
final suggestionsRowsProvider = Provider.autoDispose.family<({bool fromSource, bool recommended}), int>((ref, sourceId) {
  final on = ref.watch(boolSettingProvider(AppSettingKeys.suggestions));
  final source = ref.watch(sourceByIdProvider(sourceId));
  return (
    fromSource: on &&
        ref.watch(boolSettingProvider(AppSettingKeys.suggestionsFromSource)) &&
        source != null &&
        source is! LocalMangaSource,
    recommended: on && ref.watch(boolSettingProvider(AppSettingKeys.suggestionsRecommended)),
  );
});

/// The Recommended row for a series: ids from its trackers first (AniList 2, MyAnimeList 1, MangaUpdates 7).
final recommendedProvider = FutureProvider.autoDispose.family<RecommendedResult, SuggestionsSeries>((ref, series) async {
  int? al, mal, mu;
  try {
    final db = await ref.read(appDatabaseProvider.future);
    for (final t in TrackRepository(db).tracksOf(series.mangaId)) {
      if (t.mediaId <= 0) continue;
      switch (t.syncId) {
        case 2:
          al ??= t.mediaId;
        case 1:
          mal ??= t.mediaId;
        case 7:
          mu ??= t.mediaId;
      }
    }
  } catch (_) {}
  final other = ref.read(titleAliasesProvider).otherName(series.title);
  return ref.read(suggestionsServiceProvider).recommended(
    title: series.title,
    altTitles: [?other],
    tracked: SuggestionIds(anilist: al, mal: mal, mangaupdates: mu),
  );
}, retry: (_, _) => null);

/// What of the library the cards mark: this source's urls, and every title's normalised name (Recommended cards
/// come from the sites, so they match by title).
class SuggestionsLibrary {
  const SuggestionsLibrary({this.urls = const {}, this.titles = const {}});
  final Set<String> urls;
  final Set<String> titles;

  bool hasUrl(String url) => urls.contains(url);
  bool hasTitle(String title) => titles.contains(normaliseSuggestionTitle(title));
}

final suggestionsLibraryProvider = Provider.autoDispose.family<SuggestionsLibrary, int>((ref, sourceId) {
  final library = ref.watch(libraryProvider).value ?? const [];
  return SuggestionsLibrary(
    urls: {for (final m in library) if (m.manga.source == sourceId) m.manga.url},
    titles: {for (final m in library) normaliseSuggestionTitle(m.manga.title)},
  );
});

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
import '../../../sources/manga_source.dart';
import '../../library/title_aliases.dart' show titleAliasesProvider;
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

/// What a tap on a Suggestions card does: open a source entry, add it to the library, open a recommendation in
/// its sheet, or follow the sheet's choice.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/db/providers.dart' show mangaRepositoryProvider;
import '../../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../../data/suggestions/suggestion_lookup.dart';
import '../../../sources/manga_source.dart';
import '../../../design/haptics.dart';
import '../../../domain/manga.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../browse/duplicate_sheet.dart' show runDuplicateCheck;
import '../../search/global_search_screen.dart' show openGlobalSearch;
import '../../search/search_navigation.dart' show openMangaDetails;
import '../details_model.dart' show sourceDisplayName;
import 'recommendation_sheet.dart';
import 'suggestions_providers.dart';

/// Long press on a From <source> card: adds the title to the library or removes it, with the duplicate check the
/// Browse listing runs.
Future<void> toggleSuggestionFavorite(
  BuildContext context,
  WidgetRef ref,
  SourceManga manga,
  int sourceId,
  bool favorite,
) async {
  final repository = ref.read(mangaRepositoryProvider);
  final record = repository.networkToLocal(manga, sourceId);
  final id = record.id;
  if (id == null) return;
  void set() {
    repository.setFavorite(id, !favorite);
    Haptics.play(HapticEvent.success);
  }

  if (favorite) return set();
  await runDuplicateCheck(context, ref, record, set);
}

/// A provider's page for a recommendation.
Uri? suggestionProviderUrl(MergedRecommendation item, SuggestionProvider provider, {bool anime = false}) {
  final kind = anime ? 'anime' : 'manga';
  final id = switch (provider) {
    SuggestionProvider.myanimelist => item.malId ?? item.ids[provider],
    _ => item.ids[provider],
  };
  if (id == null) return null;
  return switch (provider) {
    SuggestionProvider.anilist => Uri.parse('https://anilist.co/$kind/$id'),
    SuggestionProvider.myanimelist => Uri.parse('https://myanimelist.net/$kind/$id'),
    SuggestionProvider.mangaupdates => Uri.parse('https://www.mangaupdates.com/series.html?id=$id'),
  };
}

Future<void> openProviderPage(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// Opens a found title, else the global search results for [title].
void openSourceHitOrSearch(BuildContext context, SourceHit? hit, String title) {
  if (hit == null) {
    openGlobalSearch(context, title);
  } else {
    openMangaDetails(context, hit.sourceId, hit.manga);
  }
}

/// A tap on a recommendation: the sheet, then what it chose. The choice between Open in <source> and Search all
/// sources is remembered for the mode.
Future<void> openRecommendation(
  BuildContext context,
  WidgetRef ref, {
  required MergedRecommendation item,
  required SuggestionsSeries series,
}) async {
  final source = ref.read(sourceByIdProvider(series.sourceId));
  final canSearch = source != null;
  final choice = ref.read(settingsStoreProvider).value?.get(suggestionsChoiceMangaKey) ?? 'open';
  final outcome = await showRecommendationSheet(
    context,
    item: item,
    sourceName: canSearch ? sourceDisplayName(source) : null,
    searchFirst: choice == 'search',
    openInSource: () => findInSource(source!, item.title),
    smartSearchAll: () => smartSearch(ref.read(browseSourcesProvider), item.title),
  );
  if (outcome == null || !context.mounted) return;
  final store = ref.read(settingsStoreProvider).value;
  await store?.set(suggestionsChoiceMangaKey, outcome.search ? 'search' : 'open');
  if (!context.mounted) return;
  openSourceHitOrSearch(context, outcome.hit, item.title);
}

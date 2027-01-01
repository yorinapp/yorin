/// Suggestions on an anime's title page: the Recommended row (AniList ANIME and Jikan anime), as a tab. Movies and TV
/// keep TMDB/Trakt, and the From <source> row is manga only (docs/suggestions.md).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/suggestions/suggestions_service.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../l10n/l10n.dart';
import 'suggestion_widgets.dart';
import 'suggestions_full_pages.dart';
import 'suggestions_providers.dart';

/// An anime page's identity for the row.
typedef AnimeSuggestionsSeries = ({String title, int? anilistId});

final animeRecommendedProvider = FutureProvider.autoDispose.family<RecommendedResult, AnimeSuggestionsSeries>(
  (ref, series) => ref.read(suggestionsServiceProvider).recommended(
    title: series.title,
    tracked: SuggestionIds(anilist: series.anilistId),
    anime: true,
  ),
  retry: (_, _) => null,
);

class AnimeSuggestionsTab extends ConsumerWidget {
  const AnimeSuggestionsTab({super.key, required this.series, required this.onOpen});

  final AnimeSuggestionsSeries series;
  final void Function(MergedRecommendation item) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(animeRecommendedProvider(series));
    final result = state.value;
    final items = result?.row ?? const <MergedRecommendation>[];
    final phase = switch (state) {
      AsyncData() => items.isEmpty ? SuggestionRowPhase.empty : SuggestionRowPhase.loaded,
      AsyncError() => SuggestionRowPhase.failed,
      _ => SuggestionRowPhase.loading,
    };
    void retry() => ref.invalidate(animeRecommendedProvider(series));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SuggestionRowView(
        title: context.l10n.detailsSuggestionsRecommended,
        subtitle: context.l10n.detailsSuggestionsRecommendedSubtitle,
        phase: phase,
        emptyText: context.l10n.detailsSuggestionsNoRecommended,
        errorText: context.l10n.detailsSuggestionsRowFailed,
        onRetry: retry,
        onSeeAll: () => openAnimeRecommendationsPage(context, series: series, onOpen: onOpen),
        notes: [
          for (final p in result?.failed ?? const <SuggestionProvider>[])
            SuggestionRowNote(context.l10n.detailsSuggestionsProviderFailed(suggestionProviderName(p)), retry),
        ],
        cards: [
          for (final item in items)
            SuggestionCard(
              title: item.title,
              cover: item.cover,
              marks: item.providers.map(suggestionMark).join(' · '),
              onTap: () => onOpen(item),
            ),
        ],
      ),
    );
  }
}

/// The anime title's full Recommendations list (See all, and the ⋯ menu's Recommendations).
void openAnimeRecommendationsPage(
  BuildContext context, {
  required AnimeSuggestionsSeries series,
  required void Function(MergedRecommendation item) onOpen,
}) {
  Navigator.of(context).push(
    YorinPageRoute<void>(
      builder: (_) => Consumer(
        builder: (context, ref, _) => RecommendationsPage(
          result: ref.watch(animeRecommendedProvider(series)),
          onRetry: () => ref.invalidate(animeRecommendedProvider(series)),
          card: (item) => SuggestionCard(
            title: item.title,
            cover: item.cover,
            marks: item.providers.map(suggestionMark).join(' · '),
            width: SuggestionMetrics.gridCardWidth,
            onTap: () => onOpen(item),
          ),
        ),
      ),
    ),
  );
}

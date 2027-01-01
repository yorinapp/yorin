/// The series page's Suggestions section (docs/suggestions.md, boards `i-iphone-sugg-*`): one collapsible section
/// under the header with the rows "From <source>" and "Recommended". It replaced the AniList-only "More like this"
/// row. Collapsed or expanded is remembered for every series; a row that is switched off in Settings › Library is
/// neither shown nor loaded, and neither is anything while the section is collapsed.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/suggestions/suggestions_service.dart';
import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../../search/search_navigation.dart' show openMangaDetails;
import '../details_model.dart' show sourceDisplayName;
import 'suggestion_actions.dart';
import 'suggestion_widgets.dart';
import 'suggestions_providers.dart';
import 'suggestions_full_pages.dart';

class SuggestionsSection extends ConsumerWidget {
  const SuggestionsSection({super.key, required this.series});

  final SuggestionsSeries series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final (:fromSource, :recommended) = ref.watch(suggestionsRowsProvider(series.sourceId));
    final source = ref.watch(sourceByIdProvider(series.sourceId));
    if (!fromSource && !recommended) return const SizedBox.shrink();
    final expanded = ref.watch(boolSettingProvider(suggestionsExpandedKey));
    final header = Semantics(
      button: true,
      header: true,
      label: context.l10n.detailsSuggestions,
      value: expanded ? context.l10n.detailsExpanded : context.l10n.detailsCollapsed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.play(HapticEvent.toggle);
          ref.read(boolSettingProvider(suggestionsExpandedKey).notifier).set(!expanded);
        },
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
            child: Row(
              children: [
                Expanded(child: Text(context.l10n.detailsSuggestions, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
                AnimatedRotation(
                  turns: expanded ? 0.25 : 0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  child: SfSymbol(
                    'chevron.right',
                    size: 13,
                    weight: FontWeight.w600,
                    color: palette.secondaryText,
                    placeholder: Icon(CupertinoIcons.chevron_right, size: 15, color: palette.secondaryText),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (expanded) ...[
            if (fromSource) FromSourceRow(series: series, source: source!),
            if (fromSource && recommended) const SizedBox(height: 16),
            if (recommended) RecommendedRow(series: series),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

/// "From <source>": the series' own source's entries.
class FromSourceRow extends ConsumerWidget {
  const FromSourceRow({super.key, required this.series, required this.source});

  final SuggestionsSeries series;
  final MangaSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = sourceDisplayName(source);
    final state = ref.watch(fromSourceProvider(series));
    final library = ref.watch(suggestionsLibraryProvider(series.sourceId));
    final items = state.value ?? const <SourceSuggestionItem>[];
    final phase = switch (state) {
      AsyncData() => items.isEmpty ? SuggestionRowPhase.empty : SuggestionRowPhase.loaded,
      AsyncError() => SuggestionRowPhase.failed,
      _ => SuggestionRowPhase.loading,
    };
    return SuggestionRowView(
      title: context.l10n.detailsSuggestionsFromSource(name),
      subtitle: context.l10n.detailsSuggestionsFromSourceSubtitle,
      phase: phase,
      loadingText: context.l10n.detailsSuggestionsSearching,
      emptyText: context.l10n.detailsSuggestionsNothingOn(name),
      errorText: context.l10n.detailsSuggestionsRowFailed,
      onRetry: () => ref.invalidate(fromSourceProvider(series)),
      onSeeAll: () => openSuggestionsPage(context, series),
      cards: [
        for (final item in items)
          sourceSuggestionCard(context, ref, item, source, library.hasUrl(item.manga.url)),
      ],
    );
  }
}

/// A From <source> card: tap opens the title's page directly, long press adds it to the library.
Widget sourceSuggestionCard(
  BuildContext context,
  WidgetRef ref,
  SourceSuggestionItem item,
  MangaSource source,
  bool inLibrary, {
  double width = SuggestionMetrics.cardWidth,
}) => YorinContextMenu(
  cornerRadius: 8,
  entries: () => [
    YorinMenuAction(
      label: inLibrary ? context.l10n.browseRemoveFromLibrary : context.l10n.browseAddToLibrary,
      icon: inLibrary ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
      onTap: () => toggleSuggestionFavorite(context, ref, item.manga, source.id, inLibrary),
    ),
  ],
  onTap: () => openMangaDetails(context, source.id, item.manga),
  child: SuggestionCard(
    title: item.manga.title,
    cover: item.manga.thumbnailUrl,
    headers: source.headers,
    inLibrary: inLibrary,
    width: width,
  ),
);

/// "Recommended": AniList, MangaUpdates and MyAnimeList merged.
class RecommendedRow extends ConsumerWidget {
  const RecommendedRow({super.key, required this.series});

  final SuggestionsSeries series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(recommendedProvider(series));
    final library = ref.watch(suggestionsLibraryProvider(series.sourceId));
    final result = state.value;
    final items = result?.row ?? const <MergedRecommendation>[];
    final phase = switch (state) {
      AsyncData() => items.isEmpty ? SuggestionRowPhase.empty : SuggestionRowPhase.loaded,
      AsyncError() => SuggestionRowPhase.failed,
      _ => SuggestionRowPhase.loading,
    };
    return SuggestionRowView(
      title: context.l10n.detailsSuggestionsRecommended,
      subtitle: context.l10n.detailsSuggestionsRecommendedSubtitle,
      phase: phase,
      emptyText: context.l10n.detailsSuggestionsNoRecommended,
      errorText: context.l10n.detailsSuggestionsRowFailed,
      onRetry: () => ref.invalidate(recommendedProvider(series)),
      onSeeAll: () => openRecommendationsPage(context, series),
      notes: [
        for (final provider in result?.failed ?? const <SuggestionProvider>[])
          SuggestionRowNote(
            context.l10n.detailsSuggestionsProviderFailed(suggestionProviderName(provider)),
            () => ref.invalidate(recommendedProvider(series)),
          ),
      ],
      cards: [for (final item in items) recommendationCard(context, ref, item, series, library.hasTitle(item.title))],
    );
  }
}

/// A Recommended card: provider marks under the title; a tap opens the sheet.
Widget recommendationCard(
  BuildContext context,
  WidgetRef ref,
  MergedRecommendation item,
  SuggestionsSeries series,
  bool inLibrary, {
  double width = SuggestionMetrics.cardWidth,
}) => SuggestionCard(
  title: item.title,
  cover: item.cover,
  marks: item.providers.map(suggestionMark).join(' · '),
  inLibrary: inLibrary,
  width: width,
  onTap: () => openRecommendation(context, ref, item: item, series: series),
);

/// Pushes the full From <source> list (See all, and the series menu's Suggestions) in the current tab.
void openSuggestionsPage(BuildContext context, SuggestionsSeries series) {
  Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => SuggestionsPage(series: series)));
}

/// Pushes the full Recommended list (See all, and the series menu's Recommendations) in the current tab.
void openRecommendationsPage(BuildContext context, SuggestionsSeries series) {
  Navigator.of(context).push(
    YorinPageRoute<void>(
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final library = ref.watch(suggestionsLibraryProvider(series.sourceId));
          return RecommendationsPage(
            result: ref.watch(recommendedProvider(series)),
            onRetry: () => ref.invalidate(recommendedProvider(series)),
            card: (item) => recommendationCard(
              context,
              ref,
              item,
              series,
              library.hasTitle(item.title),
              width: SuggestionMetrics.gridCardWidth,
            ),
          );
        },
      ),
    ),
  );
}

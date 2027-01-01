/// The two full lists (docs/suggestions.md, "Full list"), each its own page: Suggestions is From <source>, paged while
/// the user scrolls; Recommendations is every merged recommendation, grouped: the titles several sites agree on, then
/// each site's own, a shelf each. Both go up to 300, so they build lazily.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/suggestions/suggestions_service.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/large_title_page.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../details_model.dart' show sourceDisplayName;
import 'suggestion_widgets.dart';
import 'suggestions_providers.dart';
import 'suggestions_section.dart' show sourceSuggestionCard;

/// Cards of [SuggestionMetrics.gridCardWidth], as many to a line as fit, built a line at a time.
class _CardGrid extends StatelessWidget {
  const _CardGrid({required this.count, required this.card});

  final int count;
  final Widget Function(int index) card;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(SuggestionMetrics.margin, 0, SuggestionMetrics.margin, Spacing.l),
    sliver: SliverLayoutBuilder(
      builder: (context, constraints) {
        final fit = (constraints.crossAxisExtent + SuggestionMetrics.gap) ~/
            (SuggestionMetrics.gridCardWidth + SuggestionMetrics.gap);
        final columns = fit < 1 ? 1 : fit;
        final lines = (count + columns - 1) ~/ columns;
        return SliverList.builder(
          itemCount: lines,
          itemBuilder: (context, line) => Padding(
            padding: EdgeInsets.only(bottom: line == lines - 1 ? 0 : Spacing.m),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: SuggestionMetrics.gap,
              children: [for (var i = line * columns; i < count && i < (line + 1) * columns; i++) card(i)],
            ),
          ),
        );
      },
    ),
  );
}

Widget _skeletons() => _CardGrid(
  count: SuggestionMetrics.skeletonCount,
  card: (_) => const SuggestionSkeletonCard(width: SuggestionMetrics.gridCardWidth),
);

Widget _heading(BuildContext context, String title, String subtitle) => SliverPadding(
  padding: const EdgeInsets.fromLTRB(SuggestionMetrics.margin, Spacing.s, SuggestionMetrics.margin, Spacing.s),
  sliver: SliverToBoxAdapter(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: IosType.headline.copyWith(color: context.palette.onSurface)),
        Text(subtitle, style: IosType.caption.copyWith(color: context.palette.secondaryText)),
      ],
    ),
  ),
);

Widget _message(BuildContext context, String text, {VoidCallback? retry}) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
  sliver: SliverToBoxAdapter(
    child: Row(
      children: [
        Expanded(child: Text(text, style: IosType.footnote.copyWith(color: context.palette.secondaryText))),
        if (retry != null)
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 30),
            onPressed: retry,
            child: Text(context.l10n.commonRetry, style: IosType.footnote.semibold.copyWith(color: context.palette.primary)),
          ),
      ],
    ),
  ),
);

/// "Suggestions": the series' own source's full list.
class SuggestionsPage extends ConsumerWidget {
  const SuggestionsPage({super.key, required this.series});

  final SuggestionsSeries series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final source = ref.watch(sourceByIdProvider(series.sourceId));
    final library = ref.watch(suggestionsLibraryProvider(series.sourceId));
    final sourceName = source == null ? '' : sourceDisplayName(source);
    final state = ref.watch(fullFromSourceProvider(series));
    final list = state.value;
    final items = list?.items ?? const <SourceSuggestionItem>[];
    return LargeTitlePage(
      title: l10n.detailsSuggestions,
      slivers: [
        if (source != null) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(SuggestionMetrics.margin, Spacing.s, SuggestionMetrics.margin, Spacing.l),
            sliver: SliverToBoxAdapter(
              child: Text(
                l10n.detailsSuggestionsFromSource(sourceName),
                style: IosType.subheadline.copyWith(color: context.palette.secondaryText),
              ),
            ),
          ),
          switch (state) {
            AsyncData() when items.isNotEmpty => _CardGrid(
              count: items.length,
              card: (i) => sourceSuggestionCard(
                context,
                ref,
                items[i],
                source,
                library.hasUrl(items[i].manga.url),
                width: SuggestionMetrics.gridCardWidth,
              ),
            ),
            AsyncData() when !(list?.hasMore ?? false) => _message(context, l10n.detailsSuggestionsNothingOn(sourceName)),
            AsyncError() => _message(
              context,
              l10n.detailsSuggestionsRowFailed,
              retry: () => ref.invalidate(fullFromSourceProvider(series)),
            ),
            _ => _skeletons(),
          },
          // The end of the list: while it is on screen (or nearly), each answer asks for the next pages.
          if (state is AsyncData && (list?.hasMore ?? false))
            SliverLayoutBuilder(
              builder: (context, constraints) {
                if (constraints.remainingCacheExtent > 0) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (context.mounted) ref.read(fullFromSourceProvider(series).notifier).loadMore();
                  });
                }
                return const SliverToBoxAdapter(child: SizedBox(height: Spacing.l));
              },
            ),
        ],
      ],
    );
  }
}

/// One provider's (or the best matches') cards on a line that scrolls sideways.
class _Shelf extends StatelessWidget {
  const _Shelf({required this.items, required this.card});

  final List<MergedRecommendation> items;
  final Widget Function(MergedRecommendation item) card;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.only(bottom: Spacing.l),
    sliver: SliverToBoxAdapter(
      child: SizedBox(
        height: SuggestionMetrics.gridCardWidth / coverAspectRatio + Spacing.xxl + Spacing.xl + Spacing.s,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: SuggestionMetrics.gap),
          itemBuilder: (_, i) => card(items[i]),
        ),
      ),
    ),
  );
}

/// "Recommendations": every merged recommendation, grouped.
class RecommendationsPage extends StatelessWidget {
  const RecommendationsPage({super.key, required this.result, required this.onRetry, required this.card});

  final AsyncValue<RecommendedResult> result;
  final VoidCallback onRetry;
  final Widget Function(MergedRecommendation item) card;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final answer = result.value;
    final slivers = <Widget>[];
    switch (result) {
      case AsyncData() when answer != null && answer.items.isNotEmpty:
        final agreed = [for (final m in answer.items) if (m.providers.length > 1) m];
        if (agreed.isNotEmpty) {
          slivers
            ..add(_heading(context, l10n.detailsSuggestionsBestMatches, l10n.detailsSuggestionsBestMatchesSubtitle))
            ..add(_Shelf(items: agreed, card: card));
        }
        for (final provider in SuggestionProvider.values) {
          final own = [for (final m in answer.items) if (m.providers.contains(provider)) m];
          if (own.isEmpty) continue;
          slivers
            ..add(_heading(
              context,
              suggestionProviderName(provider),
              switch (provider) {
                SuggestionProvider.anilist => l10n.detailsSuggestionsByRating,
                SuggestionProvider.mangaupdates => l10n.detailsSuggestionsCommunity,
                SuggestionProvider.myanimelist => l10n.detailsSuggestionsByVotes,
              },
            ))
            ..add(_Shelf(items: own, card: card));
        }
        for (final provider in answer.failed) {
          slivers.add(_message(
            context,
            l10n.detailsSuggestionsProviderFailed(suggestionProviderName(provider)),
            retry: onRetry,
          ));
        }
      case AsyncData():
        slivers.add(_message(context, l10n.detailsSuggestionsNoRecommended));
      case AsyncError():
        slivers.add(_message(context, l10n.detailsSuggestionsRowFailed, retry: onRetry));
      default:
        slivers.add(_skeletons());
    }
    return LargeTitlePage(title: l10n.detailsSuggestionsRecommendations, slivers: slivers);
  }
}

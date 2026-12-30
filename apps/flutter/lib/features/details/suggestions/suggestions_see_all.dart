/// See all (board `i-iphone-sugg-seeall`): a full page opening on the row it was tapped from. From <source> is one
/// grid; Recommended is grouped: the titles several sites agree on, then each site's own.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/suggestions/suggestions_service.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/large_title_page.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../l10n/l10n.dart';
import '../../../sources/manga_source.dart';
import '../details_model.dart' show sourceDisplayName;
import 'suggestion_widgets.dart';
import 'suggestions_providers.dart';
import 'suggestions_section.dart' show recommendationCard, sourceSuggestionCard;

class SuggestionsSeeAllPage extends ConsumerStatefulWidget {
  const SuggestionsSeeAllPage({super.key, required this.series, required this.initial});

  final SuggestionsSeries series;
  final SuggestionRow initial;

  @override
  ConsumerState<SuggestionsSeeAllPage> createState() => _SuggestionsSeeAllPageState();
}

class _SuggestionsSeeAllPageState extends ConsumerState<SuggestionsSeeAllPage> {
  late SuggestionRow _row = widget.initial;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final series = widget.series;
    final source = ref.watch(sourceByIdProvider(series.sourceId));
    final library = ref.watch(suggestionsLibraryProvider(series.sourceId));
    final sourceName = source == null ? '' : sourceDisplayName(source);
    final l10n = context.l10n;

    Widget grid(List<Widget> cards) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(SuggestionMetrics.margin, 0, SuggestionMetrics.margin, Spacing.l),
      sliver: SliverToBoxAdapter(
        child: Wrap(spacing: SuggestionMetrics.gap, runSpacing: Spacing.m, children: cards),
      ),
    );
    Widget heading(String title, String subtitle) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(SuggestionMetrics.margin, Spacing.s, SuggestionMetrics.margin, Spacing.s),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: IosType.headline.copyWith(color: palette.onSurface)),
            Text(subtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
          ],
        ),
      ),
    );
    Widget message(String text, {VoidCallback? retry}) => SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
      sliver: SliverToBoxAdapter(
        child: Row(
          children: [
            Expanded(child: Text(text, style: IosType.footnote.copyWith(color: palette.secondaryText))),
            if (retry != null)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 30),
                onPressed: retry,
                child: Text(l10n.commonRetry, style: IosType.footnote.semibold.copyWith(color: palette.primary)),
              ),
          ],
        ),
      ),
    );

    final slivers = <Widget>[];
    if (_row == SuggestionRow.source && source != null) {
      final state = ref.watch(fromSourceProvider(series));
      final items = state.value ?? const <SourceSuggestionItem>[];
      slivers.add(switch (state) {
        AsyncData() when items.isNotEmpty => grid([
          for (final item in items)
            sourceSuggestionCard(context, ref, item, source, library.hasUrl(item.manga.url), width: SuggestionMetrics.gridCardWidth),
        ]),
        AsyncData() => message(l10n.detailsSuggestionsNothingOn(sourceName)),
        AsyncError() => message(l10n.detailsSuggestionsRowFailed, retry: () => ref.invalidate(fromSourceProvider(series))),
        _ => grid([for (var i = 0; i < SuggestionMetrics.skeletonCount; i++) const SuggestionSkeletonCard(width: SuggestionMetrics.gridCardWidth)]),
      });
    } else {
      final state = ref.watch(recommendedProvider(series));
      final result = state.value;
      Widget card(MergedRecommendation m) =>
          recommendationCard(context, ref, m, series, library.hasTitle(m.title), width: SuggestionMetrics.gridCardWidth);
      switch (state) {
        case AsyncData() when result != null && result.items.isNotEmpty:
          final agreed = [for (final m in result.items) if (m.providers.length > 1) m];
          if (agreed.isNotEmpty) {
            slivers
              ..add(heading(l10n.detailsSuggestionsBestMatches, l10n.detailsSuggestionsBestMatchesSubtitle))
              ..add(grid([for (final m in agreed) card(m)]));
          }
          for (final provider in SuggestionProvider.values) {
            final own = [for (final m in result.items) if (m.providers.contains(provider)) m];
            if (own.isEmpty) continue;
            slivers
              ..add(heading(
                suggestionProviderName(provider),
                switch (provider) {
                  SuggestionProvider.anilist => l10n.detailsSuggestionsByRating,
                  SuggestionProvider.mangaupdates => l10n.detailsSuggestionsCommunity,
                  SuggestionProvider.myanimelist => l10n.detailsSuggestionsByVotes,
                },
              ))
              ..add(grid([for (final m in own) card(m)]));
          }
          for (final provider in result.failed) {
            slivers.add(message(
              l10n.detailsSuggestionsProviderFailed(suggestionProviderName(provider)),
              retry: () => ref.invalidate(recommendedProvider(series)),
            ));
          }
        case AsyncData():
          slivers.add(message(l10n.detailsSuggestionsNoRecommended));
        case AsyncError():
          slivers.add(message(l10n.detailsSuggestionsRowFailed, retry: () => ref.invalidate(recommendedProvider(series))));
        default:
          slivers.add(grid([for (var i = 0; i < SuggestionMetrics.skeletonCount; i++) const SuggestionSkeletonCard(width: SuggestionMetrics.gridCardWidth)]));
      }
    }

    return LargeTitlePage(
      title: l10n.detailsSuggestions,
      slivers: [
        if (source != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.m),
            sliver: SliverToBoxAdapter(
              child: CupertinoSlidingSegmentedControl<SuggestionRow>(
                groupValue: _row,
                children: {
                  SuggestionRow.recommended: Text(l10n.detailsSuggestionsRecommended),
                  SuggestionRow.source: Text(l10n.detailsSuggestionsFromSource(sourceName)),
                },
                onValueChanged: (row) => setState(() => _row = row ?? _row),
              ),
            ),
          ),
        ...slivers,
      ],
    );
  }
}

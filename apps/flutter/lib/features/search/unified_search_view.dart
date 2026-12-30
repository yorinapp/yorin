import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridLayout, SliverGridRegularTileLayout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/states.dart';
import '../media_show/detail/media_detail_screen.dart' show pushMediaPath;
import 'global_search_model.dart';
import 'media_search_service.dart';
import 'search_hit.dart';
import 'search_logic.dart';
import 'search_preferences.dart';
import 'search_widgets.dart';
import 'unified_search_model.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import 'search_labels.dart';

/// One Popular row shown before a search (iOS `SearchPopularRows`): [SearchSection.movies], [SearchSection.shows] or
/// [SearchSection.anime]; null when it has nothing to show. Each row loads on its own, as on iOS.
final popularRowProvider = FutureProvider.autoDispose.family<PopularRow?, SearchSection>((ref, section) async {
  final rows = await ref.watch(mediaSearchServiceProvider).popular({section});
  return rows.firstOrNull;
});

/// A Popular row's header while its items load (iOS: the header with "Show all" over a `PosterRowSkeleton`); null
/// when the row can't show at all, so a video row without a catalog never flashes a skeleton.
final popularHeaderProvider = FutureProvider.autoDispose.family<PopularRow?, SearchSection>(
  (ref, section) => ref.watch(mediaSearchServiceProvider).popularHeader(section),
);

/// The Popular rows of [scope], in order: movies, TV shows, anime.
List<SearchSection> popularSections(SearchScope scope, List<SearchScope> modes) {
  final sections = scope.sections.difference(SearchScope.hiddenSections(modes));
  return [
    for (final section in const [SearchSection.movies, SearchSection.shows, SearchSection.anime])
      if (sections.contains(section)) section,
  ];
}

/// SwiftUI's default spacing between the children of the scroll view's implicit VStack (the capsules, the recent
/// searches, the popular rows or the results).
const _stackSpacing = 8.0;

/// Search split by type (iOS `UnifiedSearchView`): before a search the recent searches as chips, then the scope's
/// popular rows; after it "In your library", Movies, TV shows, Anime, Manga and Books, each a row of posters with
/// "Show all".
class UnifiedSearchView extends ConsumerWidget {
  const UnifiedSearchView({super.key, required this.searchKey, required this.onSearchAgain, this.header});

  final UnifiedSearchKey searchKey;
  SearchScope get scope => searchKey.scope;

  /// The scope capsules, the first thing in the scroll (iOS `SearchScopeChips(state:).padding(.top, 4)`).
  final Widget? header;

  /// A recent search was tapped: put it in the field and search it.
  final ValueChanged<String> onSearchAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(unifiedSearchProvider(searchKey));
    final preferences = ref.watch(searchPreferencesProvider);
    if (state.searched.isEmpty) {
      return ListView(
        padding: const EdgeInsets.only(top: 14, bottom: 24).plusBottomInset(context),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          // iOS stacks these in the scroll view's implicit VStack, whose default 8-point spacing comes on top of
          // each child's own top padding (the history's 12, the popular rows' 4 or 20).
          ?header,
          if (preferences.history.isNotEmpty) SizedBox(height: (header == null ? 0 : _stackSpacing) + 12),
          SearchHistoryChips(
            history: preferences.history,
            onSearch: onSearchAgain,
            onRemove: (q) => ref.read(searchPreferencesProvider.notifier).removeSearch(q),
            onClear: () => ref.read(searchPreferencesProvider.notifier).clearHistory(),
          ),
          SizedBox(
            height: (header == null && preferences.history.isEmpty ? 0 : _stackSpacing) +
                (preferences.history.isEmpty ? 4 : 20),
          ),
          SearchPopularRows(scope: scope),
        ],
      );
    }
    return _Results(searchKey: searchKey, state: state, header: header);
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.searchKey, required this.state, this.header});
  final UnifiedSearchKey searchKey;
  final UnifiedSearchState state;
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(unifiedSearchProvider(searchKey).notifier);
    final sections = notifier.sections;
    final global = ref.watch(globalSearchProvider(searchKey.mangaScope));
    final rows = state.rows(sections, mangaHitsOf(global));
    final loading = state.loading(sections, mangaLoading: global.rows.any((r) => r.isLoading));
    final slots = UnifiedSearch.slots(rows, loading);
    return ListView(
      padding: const EdgeInsets.only(top: 14, bottom: 12).plusBottomInset(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (header != null) ...[header!, const SizedBox(height: _stackSpacing + 12)],
        for (final slot in slots) ...[
          switch (slot) {
            RowSlot(:final row) => SearchResultRow(row: row, query: state.searched, loading: loading.contains(row.section)),
            LoadingSlot(:final section) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MediaSectionHeader(title: section.label(context.l10n), trailing: const CupertinoActivityIndicator(radius: 8)),
                  const SizedBox(height: 10),
                  const PosterRowSkeleton(),
                ],
              ),
          },
          const SizedBox(height: Spacing.xl),
        ],
        if (rows.isEmpty && loading.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyStateView(
              icon: CupertinoIcons.search,
              title: context.l10n.browseNoResultsFor(state.searched),
              message: context.l10n.browseCheckSpelling,
            ),
          ),
      ],
    );
  }
}

/// A section's row: its title with "Show all", then posters (iOS `UnifiedSearchRow`).
class SearchResultRow extends StatelessWidget {
  const SearchResultRow({super.key, required this.row, required this.query, this.loading = false});
  final SearchRow<SearchHit> row;
  final String query;

  /// Other sources of the section are still answering: a small spinner in the header.
  final bool loading;

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: 'search.section.${row.section.name}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MediaSectionHeader(
              title: row.section.label(context.l10n),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (loading) ...[const CupertinoActivityIndicator(radius: 8), const SizedBox(width: 8)],
                  ShowAllButton(
                    label: row.hasMore ? context.l10n.browseShowAll(row.items.length) : context.l10n.browseShowAllShort,
                    onPressed: () => Navigator.of(context).push(
                      YorinPageRoute<void>(
                        builder: (_) => SearchSeeAll(title: row.section.label(context.l10n), hits: row.items),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            PosterRow(hits: row.preview),
          ],
        ),
      );
}

/// A horizontal row of posters, 112 wide (search results) or [width] (the popular rows' 118, iOS
/// `DiscoverMetrics.posterWidth`).
class PosterRow extends StatelessWidget {
  const PosterRow({super.key, required this.hits, this.width = 112});
  final List<SearchHit> hits;
  final double width;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, hit) in hits.indexed) ...[
              if (i > 0) const SizedBox(width: Spacing.m),
              SizedBox(width: width, child: SearchPoster(hit: hit)),
            ],
          ],
        ),
      );
}

/// "Show all": the section's results as a grid (iOS `UnifiedSearchSeeAll`).
class SearchSeeAll extends StatelessWidget {
  const SearchSeeAll({super.key, required this.title, required this.hits});
  final String title;
  final List<SearchHit> hits;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      // An inline title on the themed background: the iOS 26 bar, no hairline.
      navigationBar: YorinNavigationBar(middle: Text(title)),
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(Spacing.l, Spacing.l, Spacing.l, MediaQuery.paddingOf(context).bottom + Spacing.l),
        gridDelegate: _PosterGridDelegate(textScaler: MediaQuery.textScalerOf(context)),
        itemCount: hits.length,
        itemBuilder: (context, i) => SearchPoster(hit: hits[i]),
      ),
    );
  }
}

/// An adaptive grid with covers at least 104 wide (iOS `GridItem(.adaptive(minimum: 104), spacing: 12)`, rows 16
/// apart); each cell is as tall as a 2:3 cover, two reserved title lines and a caption line.
class _PosterGridDelegate extends SliverGridDelegate {
  const _PosterGridDelegate({required this.textScaler});
  final TextScaler textScaler;

  static const _minWidth = 104.0;
  static const _spacing = 12.0;
  static const _rowSpacing = 16.0;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final available = constraints.crossAxisExtent;
    final columns = ((available + _spacing) / (_minWidth + _spacing)).floor().clamp(1, 1000);
    final width = (available - _spacing * (columns - 1)) / columns;
    // Cover, 6, two 16-point title lines, 6, a 13-point caption line.
    final height = width * 1.5 + 6 + textScaler.scale(32) + 6 + textScaler.scale(13) + 2;
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: height + _rowSpacing,
      crossAxisStride: width + _spacing,
      childMainAxisExtent: height,
      childCrossAxisExtent: width,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(_PosterGridDelegate old) => old.textScaler != textScaler;
}

/// Popular movies, TV shows and anime before a search; a row with nothing to show is left out.
class SearchPopularRows extends ConsumerWidget {
  const SearchPopularRows({super.key, required this.scope});

  /// iOS `DiscoverMetrics.posterWidth`: three covers fill an iPhone's width.
  static const popularPosterWidth = 118.0;

  final SearchScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = popularSections(scope, ref.watch(searchModesProvider));
    final children = <Widget>[];
    for (final section in sections) {
      final row = ref.watch(popularRowProvider(section));
      // A row that fails or comes back empty is left out. One still loading shows once its header is known (a video
      // row only when an add-on has a popular catalog of its type): the title and "Show all" over a skeleton.
      if (row.hasError || (row.hasValue && row.value == null)) continue;
      final loaded = row.value ?? ref.watch(popularHeaderProvider(section)).value;
      if (loaded == null) continue;
      if (children.isNotEmpty) children.add(const SizedBox(height: Spacing.xl));
      children.addAll([
        MediaSectionHeader(
          title: loaded.title,
          trailing: !loaded.hasShowAll
              ? null
              : ShowAllButton(
                  label: context.l10n.browseShowAllShort,
                  semanticLabel: context.l10n.browseShowAllNamed(loaded.title.toLowerCase()),
                  onPressed: () {
                    if (loaded.showAll case final open?) {
                      open(context);
                    } else {
                      if (!pushMediaPath(context, loaded.showAllLocation!, loaded.showAllExtra)) {
                        context.push(loaded.showAllLocation!, extra: loaded.showAllExtra);
                      }
                    }
                  },
                ),
        ),
        const SizedBox(height: 10),
        if (row.value == null)
          const PosterRowSkeleton()
        else
          PosterRow(hits: loaded.hits.take(20).toList(), width: popularPosterWidth),
      ]);
    }
    return Semantics(
      identifier: 'search.popular',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...children,
          if (children.isNotEmpty) const SizedBox(height: Spacing.l),
        ],
      ),
    );
  }
}

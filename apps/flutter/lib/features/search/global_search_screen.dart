import 'package:cupertino_ui/cupertino_ui.dart';
import '../../domain/resilience/resilience_rules.dart' show ListAction, listState;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/haptics.dart';
import '../../app/services/webview_service.dart';
import '../../data/db/providers.dart' show libraryProvider;
import '../../data/db/records.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/manga_grid_cell.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../sources/manga_source.dart';
import '../browse/browse_listing.dart';
import '../browse/browse_prefs.dart' show boolPrefProvider;
import '../browse/source_listing_screen.dart';
import '../settings/settings_keys.dart';
import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import '../sources/source_widgets.dart' show SourceIconView, sourceIconsProvider;
import '../sources/sources_catalog.dart' show uniqueCatalogProvider, installedExtensionsProvider;
import '../details/duplicate_manga.dart'
    show DuplicateAddAnyway, DuplicateCancel, DuplicateMigrated, DuplicateShow, showDuplicateSheet;
import 'global_search_model.dart';
import 'search_navigation.dart';
import 'search_logic.dart';
import 'search_preferences.dart';
import 'search_screen.dart' show GlassSearchField, SearchSuggestions;
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Opens the global search results page in the current tab, searching [query] at once.
void openGlobalSearch(BuildContext context, String query) {
  Navigator.of(context).push(
    YorinPageRoute<void>(
      builder: (_) => GlobalSearchScreen(initialQuery: query),
    ),
  );
}

/// "Has results", kept between visits (iOS `@AppStorage("global_search_only_results")`).
const globalSearchOnlyResultsKey = BoolKey('global_search_only_results', SettingKind.bool, false, synced: false);

/// The ids of sources whose extension is marked adult (the 18+ badge of iOS `SourceTitle`).
final nsfwSourceIdsProvider = Provider<Set<int>>((ref) {
  final catalog = {for (final e in ref.watch(uniqueCatalogProvider)) e.id: e};
  return {
    for (final ext in ref.watch(installedExtensionsProvider))
      if (catalog[ext.id]?.nsfw ?? false) ...ext.sourceIds,
  };
});

/// Asks before adding [manga] (on [source]) when a title with the same name is already in the library (iOS
/// `DuplicateCheck` with `DuplicateMangaDialog`): the "Already in library?" sheet lists the matches with Show entry
/// and Migrate, then Add anyway and Cancel. True to go on adding; Show entry opens the match's page. Off when
/// Settings › Library › "Warn about duplicates" is off.
Future<bool> confirmDuplicateAdd(
  BuildContext context,
  WidgetRef ref,
  List<MangaRecord> duplicates, {
  required MangaRecord manga,
  required MangaSource? source,
}) async {
  if (duplicates.isEmpty || !ref.read(boolSettingProvider(AppSettingKeys.warnDuplicatesOnAdd))) return true;
  final choice = await showDuplicateSheet(context, manga: manga, source: source, matches: duplicates);
  if (!context.mounted) return false;
  switch (choice) {
    case DuplicateAddAnyway():
      return true;
    case DuplicateShow(manga: final match):
      openMangaDetails(context, match.source, match.sourceManga);
      return false;
    case DuplicateCancel() || DuplicateMigrated():
      return false;
  }
}

/// J2K's global search results (iOS `GlobalSearchView`): one horizontal row per source, sources with results first,
/// each with its own loading, error or "no results" state. Chips switch between all enabled sources and pinned
/// ones, and can hide sources without results.
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key, required this.initialQuery});
  final String initialQuery;

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  /// Counts pages, so each one has its own search (iOS: `@State private var model = GlobalSearchModel()`). Two pages
  /// alive at once, say in the Search tab and in Browse, never share their rows.
  static int _pages = 0;
  late final String _scope = globalSearchPageScope(_pages++);
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );
  final _focus = FocusNode();

  GlobalSearchNotifier get _model =>
      ref.read(globalSearchProvider(_scope).notifier);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() {});
    });
    // The first search starts after the first frame, as providers are not modified while building (iOS `.task`:
    // a fresh model searches its own initial query, without recording it).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _search(widget.initialQuery, record: false);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search(String text, {bool record = true}) {
    final query = text.trim();
    if (query.isEmpty) return;
    if (record) {
      ref.read(searchPreferencesProvider.notifier).recordSearch(query);
    }
    _focus.unfocus();
    if (_controller.text != query) _controller.text = query;
    _model.search(query);
  }

  /// A long press adds or removes a result; adding checks for duplicates first (iOS `toggleFavorite`).
  Future<void> _toggleFavorite(SearchMangaItem item) async {
    if (item.favorite) {
      _model.toggleFavorite(item);
      return;
    }
    final added = await confirmDuplicateAdd(
      context,
      ref,
      _model.duplicatesOf(item),
      manga: item.record,
      source: ref.read(sourceByIdProvider(item.record.source)),
    );
    if (!mounted) return;
    // A migration from the sheet may have moved a title into the library.
    if (!added) return _model.refreshLibraryState();
    Haptics.play(HapticEvent.success);
    _model.toggleFavorite(item);
    _model.refreshLibraryState();
  }

  /// "Open in WebView" for a source's Cloudflare check; closing the browser searches that source again.
  Future<void> _openChallenge(int sourceId, WebPage page) async {
    await ref.read(webViewServiceProvider).open(page, watchClearance: true);
    if (mounted) _model.retry(sourceId);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(globalSearchProvider(_scope));
    // iOS reruns `.task` each time the page reappears (after a details page is popped) and re-reads which results are
    // in the library; following the library live keeps the badges and dimming right the same way.
    ref.listen(libraryProvider, (previous, next) {
      if (next.hasValue) _model.refreshLibraryState();
    });
    final preferences = ref.watch(searchPreferencesProvider);
    final onlyWithResults = ref.watch(boolPrefProvider(globalSearchOnlyResultsKey));
    final rows = visibleRows(state.rows, onlyWithResults: onlyWithResults);
    final total = state.rows.length;
    final finished = state.finishedCount;
    final suggestions = SearchHistory.suggestions(
      _controller.text,
      preferences.history,
    );
    final showSuggestions = _focus.hasFocus && suggestions.isNotEmpty;
    final active = _focus.hasFocus;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: Column(
          children: [
            SizedBox(height: MediaQuery.paddingOf(context).top),
            // iOS: an inline title over the page. While the field is active the bar's title row gives way and the
            // field moves up into it, as on the Search tab.
            ClipRect(
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                alignment: Alignment.bottomCenter,
                heightFactor: active ? 0 : 1,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 220),
                  opacity: active ? 0 : 1,
                  child: IgnorePointer(
                    ignoring: active,
                    child: YorinNavigationBar(middle: Text(context.l10n.browseGlobalSearchTitle)),
                  ),
                ),
              ),
            ),
            // `.searchable(placement: .navigationBarDrawer(displayMode: .always))`: the field stays under the bar.
            GlassSearchField(
              controller: _controller,
              focusNode: _focus,
              placeholder: context.l10n.browseSearch,
              onChanged: (_) => setState(() {}),
              onSubmitted: _search,
            ),
            Expanded(
              child: showSuggestions
                  ? SearchSuggestions(
                      suggestions: suggestions,
                      showClear: _controller.text.trim().isEmpty,
                      onPick: _search,
                      onRemove: ref
                          .read(searchPreferencesProvider.notifier)
                          .removeSearch,
                      onClear: ref
                          .read(searchPreferencesProvider.notifier)
                          .clearHistory,
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 16)
                          .plusBottomInset(context),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        _FilterChips(
                          onlyPinned: preferences.onlyPinned,
                          onlyWithResults: onlyWithResults,
                          total: total,
                          finished: finished,
                          setOnlyPinned: (value) async {
                            if (preferences.onlyPinned == value) return;
                            await ref
                                .read(searchPreferencesProvider.notifier)
                                .setOnlyPinned(value);
                            _model.search(state.query);
                          },
                          toggleOnlyWithResults: () => ref
                              .read(boolPrefProvider(globalSearchOnlyResultsKey).notifier)
                              .set(!onlyWithResults),
                        ),
                        const SizedBox(height: 20),
                        for (final row in rows) ...[
                          _SourceRow(
                            row: row,
                            query: state.query,
                            onToggleFavorite: _toggleFavorite,
                            onOpenChallenge: (page) => _openChallenge(row.id, page),
                            onRetry: () => _model.retry(row.id),
                          ),
                          const SizedBox(height: 20),
                        ],
                        if (state.rows.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 40),
                            child: EmptyStateView(
                              icon: CupertinoIcons.compass,
                              title: context.l10n.browseGlobalNoSources,
                              message: preferences.onlyPinned
                                  ? context.l10n.browseGlobalNoSourcesPinned
                                  : context.l10n.browseGlobalNoSourcesInstall,
                            ),
                          )
                        else if (rows.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 40),
                            child: EmptyStateView(
                              icon: CupertinoIcons.search,
                              title: context.l10n.browseNoResultsFor(state.query),
                              message: context.l10n.browseCheckSpelling,
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.onlyPinned,
    required this.onlyWithResults,
    required this.total,
    required this.finished,
    required this.setOnlyPinned,
    required this.toggleOnlyWithResults,
  });

  final bool onlyPinned;
  final bool onlyWithResults;
  final int total;
  final int finished;
  final ValueChanged<bool> setOnlyPinned;
  final VoidCallback toggleOnlyWithResults;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Row(
              children: [
                _Chip(
                  context.l10n.browseChipPinned,
                  CupertinoIcons.pin,
                  on: onlyPinned,
                  onTap: () => setOnlyPinned(true),
                ),
                const SizedBox(width: 8),
                _Chip(
                  context.l10n.browseChipAll,
                  CupertinoIcons.globe,
                  on: !onlyPinned,
                  onTap: () => setOnlyPinned(false),
                ),
                const SizedBox(width: 8),
                Container(width: 0.5, height: 20, color: palette.separator),
                const SizedBox(width: 8),
                _Chip(
                  context.l10n.browseChipHasResults,
                  CupertinoIcons.line_horizontal_3_decrease,
                  on: onlyWithResults,
                  onTap: toggleOnlyWithResults,
                ),
              ],
            ),
          ),
          if (total > 0 && finished < total)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 8, Spacing.l, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.browseSearchedProgress(finished, total),
                    style: IosType.caption.copyWith(
                      color: palette.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // A SwiftUI linear `ProgressView`: a 4 pt capsule, the tint over the system fill.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ColoredBox(
                              color: CupertinoColors.systemFill.resolveFrom(context),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: finished / total,
                            child: ColoredBox(color: palette.primary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.icon, {required this.on, required this.onTap});
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = on ? palette.onPrimary : palette.onSurface;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: ShapeDecoration(
            color: on
                ? palette.primary
                : palette.primary.withValues(alpha: 0.1),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: IosType.subheadline.semibold.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One source's row: a header that opens the source's own search, then its results (iOS `GlobalSearchRow`).
class _SourceRow extends ConsumerWidget {
  const _SourceRow({
    required this.row,
    required this.query,
    required this.onToggleFavorite,
    required this.onOpenChallenge,
    required this.onRetry,
  });

  final SourceSearchRow row;
  final String query;
  final void Function(SearchMangaItem) onToggleFavorite;
  final void Function(WebPage page) onOpenChallenge;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final source = row.source;
    final nsfw = ref.watch(nsfwSourceIdsProvider).contains(source.id);
    final count = switch (row.state) {
      SourceSearchResults(:final items) when items.isNotEmpty => items.length,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          hint: context.l10n.browseSearchesSource(source.name),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // A `NavigationLink` to the source's search, pushed in this tab.
            onTap: () => Navigator.of(context).push(
              YorinPageRoute<void>(
                builder: (_) => SourceListingScreen(sourceId: source.id, initial: Listing.search(query)),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              child: Row(
                children: [
                  SourceIconView(name: source.name, size: 28, data: ref.watch(sourceIconsProvider)[source.id]),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                source.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.headline.copyWith(color: palette.onSurface),
                              ),
                            ),
                            if (nsfw) ...[const SizedBox(width: 6), const NsfwBadge()],
                          ],
                        ),
                        const SizedBox(height: 1),
                        Text(
                          sourceLanguageLabel(source),
                          style: IosType.caption.copyWith(color: palette.secondaryText),
                        ),
                      ],
                    ),
                  ),
                  if (row.isLoading)
                    const CupertinoActivityIndicator(radius: 8)
                  else if (count != null)
                    Text(
                      '$count',
                      style: IosType.caption.semibold.copyWith(color: palette.primary),
                    ),
                  const SizedBox(width: 10),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 13,
                    color: palette.secondaryText.withValues(alpha: 0.6),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        switch (row.state) {
          SourceSearchLoading() => _Placeholders(),
          SourceSearchFailed(:final message, :final challenge) =>
            SearchFailure(message: message, challenge: challenge, onOpen: onOpenChallenge),
          SourceSearchResults(:final items) when items.isEmpty => Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Builder(builder: (context) {
              // An empty answer from a source with a site may be a block: Retry and Open in WebView.
              final site = sourceReferer(source);
              final shown = listState(page: 1, itemCount: 0, hasSite: site != null);
              final accent = palette.readableAccent(palette.background);
              Widget action(String label, VoidCallback onTap) => CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: Size.zero,
                    color: palette.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(100),
                    onPressed: onTap,
                    child: Text(label, style: IosType.footnote.copyWith(color: accent)),
                  );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shown.hintKey == null ? context.l10n.browseNoResults : context.l10n.coreSourceEmptyCheckInWebView,
                    style: IosType.footnote.copyWith(color: palette.secondaryText),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final a in shown.actions) ...[
                        switch (a) {
                          ListAction.retry => action(context.l10n.commonRetry, onRetry),
                          ListAction.openInWebView => action(
                              context.l10n.browseOpenInWebView,
                              () => onOpenChallenge(WebPage(site!)),
                            ),
                        },
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ],
              );
            }),
          ),
          SourceSearchResults(:final items) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, item) in items.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  SizedBox(
                    width: 104,
                    child: _ResultCell(
                      item: item,
                      source: source,
                      onToggleFavorite: () => onToggleFavorite(item),
                    ),
                  ),
                ],
              ],
            ),
          ),
        },
      ],
    );
  }
}

/// The "18+" capsule after an adult source's name (iOS `NSFWBadge(strong: true)`).
class NsfwBadge extends StatelessWidget {
  const NsfwBadge({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.browseAdultContent,
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: const ShapeDecoration(color: CupertinoColors.systemRed, shape: StadiumBorder()),
          child: Text('18+', style: IosType.caption2.bold.copyWith(color: CupertinoColors.white)),
        ),
      );
}

/// A source's search error; for a Cloudflare check, a button to pass it in the in-app browser (iOS `SearchFailure`).
class SearchFailure extends StatelessWidget {
  const SearchFailure({super.key, required this.message, this.challenge, required this.onOpen});
  final String message;
  final WebPage? challenge;
  final void Function(WebPage page) onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final page = challenge;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(CupertinoIcons.exclamationmark_triangle, size: 14, color: palette.secondaryText),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.footnote.copyWith(color: palette.secondaryText),
                ),
              ),
            ],
          ),
          if (page != null) ...[
            const SizedBox(height: 6),
            // `.buttonStyle(.bordered)`, `.controlSize(.small)`: the accent on a tinted capsule.
            Semantics(
              button: true,
              label: context.l10n.browseOpenInWebView,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => onOpen(page),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: ShapeDecoration(
                    color: palette.primary.withValues(alpha: 0.15),
                    shape: const StadiumBorder(),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.globe, size: 13, color: palette.primary),
                      const SizedBox(width: 4),
                      Text(context.l10n.browseOpenInWebView, style: IosType.footnote.copyWith(color: palette.primary)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ResultCell extends StatelessWidget {
  const _ResultCell({
    required this.item,
    required this.source,
    required this.onToggleFavorite,
  });
  final SearchMangaItem item;
  final MangaSource source;
  final VoidCallback onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final favorite = item.favorite;
    return Semantics(
      customSemanticsActions: {
        CustomSemanticsAction(
          label: favorite ? context.l10n.browseRemoveFromLibrary : context.l10n.browseAddToLibrary,
        ): onToggleFavorite,
      },
      child: YorinContextMenu(
        cornerRadius: 8,
        onTap: () => openMangaDetails(context, source.id, item.manga),
        entries: () => [
          YorinMenuAction(
            label: favorite ? context.l10n.browseRemoveFromLibrary : context.l10n.browseAddToLibrary,
            icon: favorite ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
            symbol: favorite ? 'heart.slash' : 'heart',
            onTap: onToggleFavorite,
          ),
        ],
        child: MangaGridCell(
          title: item.manga.title,
          coverUrl: item.manga.thumbnailUrl ?? item.record.thumbnailUrl,
          headers: source.headers,
          dimmed: favorite,
          inLibrary: favorite,
          onTap: () => openMangaDetails(context, source.id, item.manga),
        ),
      ),
    );
  }
}

class _Placeholders extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final fill = context.palette.primary.withValues(alpha: 0.08);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SizedBox(
                  width: 104,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: coverAspectRatio,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 70,
                        height: 10,
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

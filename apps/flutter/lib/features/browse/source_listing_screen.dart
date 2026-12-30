import 'dart:async';

import '../sources/source_group_rows.dart';
import '../../domain/resilience/resilience_rules.dart' show ListAction, listState;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/providers.dart';
import '../../data/settings/setting_keys.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/refresh_control.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../domain/manga.dart';
import '../../sources/runtime/http_models.dart' show HttpChallengeException;
import '../library/library_settings.dart' show librarySettingsProvider;
import '../search/search_logic.dart' show SearchHistory;
import '../search/search_preferences.dart' show searchPreferencesProvider;
import 'duplicate_sheet.dart';
import '../details/details_hooks.dart' show detailsPlatformProvider;
import '../account/widgets/account_widgets.dart' show isPadIdiom;
import '../sources/source_widgets.dart' show tertiaryLabel;
import '../../design/widgets/manga_grid_cell.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/states.dart';
import '../../sources/manga_source.dart';
import '../../sources/mihon/incognito.dart' show sourceIncognitoProvider;
import 'browse_listing.dart';
import 'browse_prefs.dart';
import 'filter_sheet.dart';
import 'swipe_actions.dart';
import 'source_settings_page.dart';
import 'local_import_sheet.dart' show pickLocalImport;
import '../../sources/local/local_source.dart' show LocalMangaSource;
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// A source's titles (iOS `BrowseSourceView`): a search field with the filter button, the cover grid loaded as you
/// scroll, pull to refresh, and a menu to switch between Popular and Latest.
class SourceListingScreen extends ConsumerStatefulWidget {
  const SourceListingScreen({
    super.key,
    required this.sourceId,
    this.initial = const Listing.popular(),
  });

  final int sourceId;
  final Listing initial;

  @override
  ConsumerState<SourceListingScreen> createState() =>
      _SourceListingScreenState();
}

class _SourceListingScreenState extends ConsumerState<SourceListingScreen> {
  late final _query = TextEditingController(text: widget.initial.query);

  /// The search field's focus: while it has it, recent searches show (iOS `.searchHistorySuggestions`).
  final _searchFocus = FocusNode();

  /// The search drawer's height; the page opens scrolled past it unless it opened on a search.
  static const _searchHeight = 60.0;
  late final _scroll = ScrollController(initialScrollOffset: widget.initial.query.isEmpty ? _searchHeight : 0);

  /// Whether the drawer still has to be tucked away: the first page arrives after the first layout, when there was
  /// nothing to scroll past yet.
  late bool _tuckSearch = widget.initial.query.isEmpty;

  /// Start the next page this many items before the end, as J2K's endless scroll does.
  static const _prefetchDistance = 6;

  BrowseListingNotifier get _notifier =>
      ref.read(browseListingProvider(widget.sourceId).notifier);

  /// The source's filters at their defaults, and the user's edits; empty when the source has none.
  List<Object?> _defaults = const [];
  List<Object?>? _edited;

  /// An Aidoku source's own listings ("Hot", "Completed"…), offered in the menu (iOS `model.listings`).
  List<SourceListingInfo> _listings = const [];

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      // The source opened last is on top of Browse, as iOS `lastUsedSource` does.
      // Native `BrowseSourceViewModel`: an incognito source is not remembered as the last used.
      if (!ref.read(sourceIncognitoProvider(widget.sourceId))) ref.read(sourcePrefsProvider).setLastUsed(widget.sourceId);
      _notifier.show(widget.initial);
      _loadFilters();
      _loadListings();
    });
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadFilters() async {
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    if (source is! FilterableSource) return;
    try {
      final filters = await source.filters();
      if (mounted) setState(() => _defaults = filters);
    } catch (_) {
      // A source without a readable filter list just has no filter button.
    }
  }

  /// iOS `BrowseSourceModel.loadListings`: only Aidoku sources have listings of their own.
  Future<void> _loadListings() async {
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    if (source is! ListingsSource) return;
    try {
      final listings = await source.listings();
      if (mounted) setState(() => _listings = listings);
    } catch (_) {
      // No listings: the menu offers Popular and Latest only.
    }
  }

  Future<void> _showFilters(FilterableSource source) async {
    // iOS binds the sheet to `model.filters`: edits and Reset stay even when it is swiped away without Filter.
    final result = await showFilterSheet(
      context,
      filters: _edited ?? _defaults,
      defaults: source.filters,
      onClose: (filters) {
        // Called while the sheet is torn down: keep it now, redraw after the frame.
        _edited = filters;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      },
    );
    if (result == null || !mounted) return;
    setState(() => _edited = result);
    _notifier.show(Listing.search(_query.text.trim(), filters: result));
  }

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _search(String text) {
    // iOS `preferences.recordSearch(query)` on submit.
    if (text.trim().isNotEmpty) ref.read(searchPreferencesProvider.notifier).recordSearch(text.trim());
    _searchFocus.unfocus();
    // iOS `model.show(query.isEmpty ? .popular : .search(query))`: an empty search is Popular, edited filters or not.
    final edited = _edited;
    if (text.trim().isEmpty) {
      _notifier.show(const Listing.popular());
    } else if (edited != null && filtersChanged(edited, _defaults)) {
      _notifier.show(Listing.search(text.trim(), filters: edited));
    } else {
      _notifier.show(Listing.search(text.trim()));
    }
  }

  void _loadMoreIfNeeded(int index, BrowseListingState state) {
    if (index < state.items.length - _prefetchDistance) return;
    if (state.loading || !state.hasNextPage || state.error != null) return;
    scheduleMicrotask(() {
      if (mounted) _notifier.loadNextPage();
    });
  }

  /// iOS `BrowseSourceView.toolbar`'s menu: Display (Grid or List), Popular and Latest, Open in WebView, Settings.
  List<YorinMenuEntry> _menuEntries(MangaSource source) {
    final list = ref.read(boolPrefProvider(SettingKeys.browseAsList));
    void setList(bool value) => ref.read(boolPrefProvider(SettingKeys.browseAsList).notifier).set(value);
    // iOS `model.show(.popular/.latest)`: only the listing changes; the search text and the filters stay.
    void show(Listing listing) => _notifier.show(listing);

    final site = sourceReferer(source);
    return [
      // SwiftUI's `Picker("Display")` inside a `Menu` is inline: Grid and List with a check, then a separator.
      YorinMenuAction(
        label: context.l10n.browseListingGrid,
        icon: CupertinoIcons.square_grid_2x2,
        symbol: 'square.grid.2x2',
        selected: !list,
        onTap: () => setList(false),
      ),
      YorinMenuAction(
        label: context.l10n.browseListingList,
        icon: CupertinoIcons.list_bullet,
        symbol: 'list.bullet',
        selected: list,
        onTap: () => setList(true),
      ),
      const YorinMenuDivider(),
      if (source.supportsLatest) ...[
        YorinMenuAction(
          label: context.l10n.browseListingPopular,
          icon: CupertinoIcons.flame,
          symbol: 'flame',
          onTap: () => show(const Listing.popular()),
        ),
        YorinMenuAction(
          label: context.l10n.browseLatest,
          icon: CupertinoIcons.clock,
          symbol: 'clock',
          onTap: () => show(const Listing.latest()),
        ),
      ],
      // iOS `Section("Listings")`: an Aidoku source's own listings.
      if (_listings.isNotEmpty) ...[
        YorinMenuHeader(context.l10n.browseListingListings),
        for (final listing in _listings)
          YorinMenuAction(
            label: listing.name,
            icon: CupertinoIcons.list_bullet,
            symbol: 'list.bullet',
            onTap: () => show(Listing.source(listing.id, listing.name)),
          ),
        const YorinMenuDivider(),
      ],
      // iOS: always offered when the source has a site (no platform gate).
      if (site != null)
        YorinMenuAction(
          label: context.l10n.browseOpenInWebView,
          icon: CupertinoIcons.globe,
          symbol: 'globe',
          onTap: () => _openWebView(site),
        ),
      // iOS shows Settings for a `ConfigurableSource`: every installed source (JS, extension runtimes, Aidoku and
      // Suwayomi).
      if (const {SourceKind.js, SourceKind.mihon, SourceKind.aidoku, SourceKind.suwayomi}.contains(source.kind))
        YorinMenuAction(
          label: context.l10n.browseSettings,
          icon: CupertinoIcons.gear,
          symbol: 'gearshape',
          onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => SourceSettingsPage(source: source))),
        ),
    ];
  }

  /// iOS `.localImporter`: the Files picker and the import sheet, then the listing again.
  Future<void> _import() => pickLocalImport(context, finished: (_) => _notifier.reload());

  /// iOS `webViewSheet(page:)`: the site in the in-app browser. Once it closes the cookies and User-Agent are handed
  /// over, so a listing that failed or came back empty loads again.
  Future<void> _openWebView(Uri url) async {
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    await ref.read(detailsPlatformProvider).openWebView(context, url, title: source?.name);
    if (!mounted) return;
    final state = ref.read(browseListingProvider(widget.sourceId));
    if (state.error != null || state.items.isEmpty) await _notifier.reload();
  }

  /// Long press on a title: Add to library or Remove from library (iOS `BrowseSourceView.link`'s context menu).
  /// Adding checks the library for the same title first, as the details page does.
  List<YorinMenuEntry> _itemEntries(SourceManga manga, bool favorite) => [
        YorinMenuAction(
          label: favorite ? context.l10n.browseRemoveFromLibrary : context.l10n.browseAddToLibrary,
          icon: favorite ? CupertinoIcons.heart_slash : CupertinoIcons.heart,
          onTap: () => _toggleFavorite(manga, favorite),
        ),
      ];

  /// The VoiceOver action of a title (iOS `.accessibilityAction(named:)`), the long press menu's one action.
  Map<CustomSemanticsAction, VoidCallback> _libraryAction(SourceManga manga, bool favorite) => {
        CustomSemanticsAction(label: favorite ? context.l10n.browseRemoveFromLibrary : context.l10n.browseAddToLibrary): () =>
            _toggleFavorite(manga, favorite),
      };

  Future<void> _toggleFavorite(SourceManga manga, bool favorite) async {
    final repository = ref.read(mangaRepositoryProvider);
    final record = repository.networkToLocal(manga, widget.sourceId);
    final id = record.id;
    if (id == null) return;
    void set() {
      repository.setFavorite(id, !favorite);
      // iOS `BrowseSourceModel.toggleFavorite`: a success haptic.
      Haptics.play(HapticEvent.success);
    }

    if (favorite) return set();
    await runDuplicateCheck(context, ref, record, set);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final source = ref.watch(sourceByIdProvider(widget.sourceId));
    final state = ref.watch(browseListingProvider(widget.sourceId));
    final asList = ref.watch(boolPrefProvider(SettingKeys.browseAsList));
    if (_tuckSearch && state.items.isNotEmpty) {
      _tuckSearch = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && _scroll.offset < _searchHeight) _scroll.jumpTo(_searchHeight);
      });
    }
    final inLibrary = {
      for (final m in ref.watch(libraryProvider).value ?? const [])
        if (m.manga.source == widget.sourceId) m.manga.url,
    };
    final filterable = source is FilterableSource && _defaults.isNotEmpty ? source : null;
    final gridSize = ref.watch(librarySettingsProvider.select((s) => s.gridSize));
    final history = ref.watch(searchPreferencesProvider.select((p) => p.history));
    final suggestions = _searchFocus.hasFocus ? SearchHistory.suggestions(_query.text, history) : const <String>[];
    final site = sourceReferer(source);
    final accent = palette.readableAccent(palette.background);
    // iOS `Source.displayName`: "Pepper&Carrot (FR)".
    // iOS `model.listingName ?? source.displayName`.
    final title = state.listing.kind == ListingKind.listing
        ? (state.listing.listingName ?? '')
        : source == null
        ? context.l10n.browseSourceFallbackTitle
        : '${source.name} (${source.lang.toUpperCase()})';
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      // iOS `.navigationBarTitleDisplayMode(.inline)`: the title centred.
      navigationBar: YorinNavigationBar(
        middle: SourceLanguageTitle(sourceId: widget.sourceId, kind: SourceTitleKind.manga, title: title),
        // iOS 26: the covers scroll under the bar, and its soft scroll-edge effect blurs and fades them there.
        scrollsUnder: true,
        trailing: source == null
            ? null
            : GlassToolbarGroup(
                children: [
                  // iOS: the local source's "Import from Files" (`square.and.arrow.down`) before Filter.
                  if (widget.sourceId == LocalMangaSource.sourceId)
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: _import,
                      child: SfSymbol(
                        'square.and.arrow.down',
                        size: 20,
                        color: accent,
                        fallback: CupertinoIcons.square_arrow_down,
                      ),
                    ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: filterable == null ? null : () => _showFilters(filterable),
                    child: Icon(
                      CupertinoIcons.line_horizontal_3_decrease_circle,
                      size: 22,
                      color: filterable == null ? tertiaryLabel(context) : accent,
                      semanticLabel: context.l10n.browseFilter,
                    ),
                  ),
                  Builder(
                    builder: (anchor) => CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                      onPressed: () => showYorinMenu(anchor, _menuEntries(source), alignEnd: true, iconTint: accent),
                      child: Icon(CupertinoIcons.ellipsis_circle, size: 22, color: accent, semanticLabel: context.l10n.browseMore),
                    ),
                  ),
                ],
              ),
      ),
      // The scaffold's top padding covers the status bar and the bar the page scrolls under.
      child: Builder(builder: (context) {
        final barTop = MediaQuery.paddingOf(context).top;
        return CustomScrollView(
        // The search field waits above the first row, as `.searchable`'s drawer does: pull down to reveal it.
        controller: _scroll,
        slivers: [
          // Pull to refresh starts the listing again from its first page, as iOS `.refreshable`; the spinner shows
          // in the gap under the bar.
          YorinRefreshControl(
            topInset: barTop,
            onRefresh: () {
              // iOS: a press haptic, then the first page again.
              Haptics.play(HapticEvent.press);
              return _notifier.reload();
            },
          ),
          SliverToBoxAdapter(child: SizedBox(height: barTop)),
          SliverToBoxAdapter(
            child: SizedBox(
              height: _searchHeight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                // The drawer's field folds away into the bar: it fades as it slides under it.
                child: ListenableBuilder(
                  listenable: _scroll,
                  builder: (context, child) {
                    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                    return Opacity(opacity: (1 - offset / _searchHeight).clamp(0.0, 1.0), child: child);
                  },
                  child: SearchFieldRow(
                    controller: _query,
                    focusNode: _searchFocus,
                    placeholder: source == null ? context.l10n.browseSearch : context.l10n.browseSearchSource(source.name).trim(),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _search,
                  ),
                ),
              ),
            ),
          ),
          if (suggestions.isNotEmpty || (_searchFocus.hasFocus && history.isNotEmpty && _query.text.trim().isEmpty))
            SliverToBoxAdapter(
              child: SearchSuggestionsList(
                suggestions: suggestions,
                showClear: _query.text.trim().isEmpty,
                onSearch: (query) {
                  _query.text = query;
                  _search(query);
                },
                onRemove: (query) => ref.read(searchPreferencesProvider.notifier).removeSearch(query),
                onClear: () => ref.read(searchPreferencesProvider.notifier).clearHistory(),
              ),
            )
          else if (asList)
            SliverList.builder(
              itemCount: state.items.length,
              itemBuilder: (context, index) {
                _loadMoreIfNeeded(index, state);
                final manga = state.items[index];
                final favorite = inLibrary.contains(manga.url);
                return YorinContextMenu(
                  entries: () => _itemEntries(manga, favorite),
                  onTap: () => context.push(Routes.manga(widget.sourceId), extra: manga),
                  // iOS `MangaListRow` with the In library badge (not dimmed).
                  child: Semantics(
                    button: true,
                    label: favorite ? context.l10n.browseTitleInLibrary(manga.title) : manga.title,
                    excludeSemantics: true,
                    customSemanticsActions: _libraryAction(manga, favorite),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: CoverImage(url: manga.thumbnailUrl, headers: source?.headers ?? const {}, radius: 6),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              manga.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                            ),
                          ),
                          if (favorite) const Padding(padding: EdgeInsets.all(5), child: InLibraryBadge()),
                        ],
                      ),
                    ),
                  ),
                );
              },
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              sliver: SliverGrid(
                // iOS `gridColumns(size: preferences.gridSize)`: 120-point covers scaled by the grid size and by
                // `AdaptiveLayout.coverScale` (1.3 on an iPad), 10 apart, rows 12 apart.
                gridDelegate: CoverGridDelegate(
                  minCoverWidth: 120 * gridSize.clamp(0.5, 3.0) * (isPadIdiom(context) ? 1.3 : 1),
                  runSpacing: 12,
                ),
                delegate: SliverChildBuilderDelegate(
                  childCount: state.items.length,
                  (context, index) {
                    _loadMoreIfNeeded(index, state);
                    final manga = state.items[index];
                    final favorite = inLibrary.contains(manga.url);
                    return YorinContextMenu(
                      cornerRadius: 8,
                      entries: () => _itemEntries(manga, favorite),
                      // iOS `.accessibilityAction(named: "Add to library" / "Remove from library")`.
                      child: Semantics(
                        container: true,
                        button: true,
                        label: favorite ? context.l10n.browseTitleInLibrary(manga.title) : manga.title,
                        excludeSemantics: true,
                        onTap: () => context.push(Routes.manga(widget.sourceId), extra: manga),
                        customSemanticsActions: _libraryAction(manga, favorite),
                        child: MangaGridCell(
                          title: manga.title,
                          coverUrl: manga.thumbnailUrl,
                          headers: source?.headers ?? const {},
                          dimmed: favorite,
                          inLibrary: favorite,
                          onTap: () => context.push(Routes.manga(widget.sourceId), extra: manga),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: _Footer(
              state: state,
              onRetry: _notifier.reload,
              onImport: widget.sourceId == LocalMangaSource.sourceId ? _import : null,
              // iOS: the challenge's page, else the site.
              onWebView: switch (state.error) {
                final HttpChallengeException challenge => () => _openWebView(challenge.url),
                _ when site != null => () => _openWebView(site),
                _ => null,
              },
            ),
          ),
          SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Spacing.xl)),
        ],
      );
      }),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.state, required this.onRetry, this.onWebView, this.onImport});
  final BrowseListingState state;
  final VoidCallback onRetry;

  /// The local source's Import from Files; its empty state offers it.
  final VoidCallback? onImport;

  /// Opens the challenge or the site in the in-app browser; null when there is neither.
  final VoidCallback? onWebView;

  static Widget _bordered(BuildContext context, String label, VoidCallback onPressed) {
    final palette = context.palette;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      minimumSize: Size.zero,
      color: palette.primary.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(100),
      onPressed: onPressed,
      child: Text(label, style: IosType.subheadline.copyWith(color: palette.readableAccent(palette.background))),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (state.loading) return const LoadingView();
    if (state.error case final error?) {
      // iOS: the message in footnote secondary, then Retry and Open in WebView as bordered buttons.
      final palette = context.palette;
      Widget bordered(String label, VoidCallback onPressed) => _bordered(context, label, onPressed);
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              describeError(error),
              textAlign: TextAlign.center,
              style: IosType.footnote.copyWith(color: palette.secondaryText),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                bordered(context.l10n.commonRetry, onRetry),
                if (onWebView != null) ...[const SizedBox(width: 8), bordered(context.l10n.browseOpenInWebView, onWebView!)],
              ],
            ),
          ],
        ),
      );
    }
    if (state.isEmptyResult && onImport != null) {
      // iOS `ContentUnavailableView("No local manga", systemImage: "folder")` with a prominent Import from Files.
      final palette = context.palette;
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        child: EmptyStateView(
          icon: CupertinoIcons.folder,
          title: context.l10n.browseNoLocalManga,
          message: context.l10n.browseNoLocalMangaMessage,
          actions: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              minimumSize: Size.zero,
              color: palette.primary,
              borderRadius: BorderRadius.circular(100),
              onPressed: onImport,
              child: Text(context.l10n.browseImportFromFiles, style: IosType.body.copyWith(color: palette.onPrimary)),
            ),
          ],
        ),
      );
    }
    if (state.isEmptyResult) {
      // An empty first page of a source with a site may be a block: Retry and Open in WebView (source resilience).
      final shown = listState(page: 1, itemCount: 0, hasSite: onWebView != null);
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        child: EmptyStateView(
          icon: CupertinoIcons.search,
          title: context.l10n.browseNoResults,
          message: shown.hintKey == null ? null : context.l10n.coreSourceEmptyCheckInWebView,
          actions: [
            for (final action in shown.actions)
              switch (action) {
                ListAction.retry => _bordered(context, context.l10n.commonRetry, onRetry),
                ListAction.openInWebView => _bordered(context, context.l10n.browseOpenInWebView, onWebView!),
              },
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// iOS `.searchHistorySuggestions`: "Recent searches" while the search field has focus, each with the clock icon;
/// a swipe or a long press removes one, and "Clear search history" shows under an empty field.
class SearchSuggestionsList extends StatelessWidget {
  const SearchSuggestionsList({
    super.key,
    required this.suggestions,
    required this.showClear,
    required this.onSearch,
    required this.onRemove,
    required this.onClear,
  });

  final List<String> suggestions;
  final bool showClear;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s, bottom: 6),
            child: Text(context.l10n.browseRecentSearches, style: IosType.subheadline.semibold.copyWith(color: palette.secondaryText)),
          ),
          // iOS: swipe (Remove) or long-press (Remove from history) to drop one.
          for (final query in suggestions)
            SwipeActionsRow(
              key: ValueKey(query),
              actions: [
                SwipeAction(
                  label: context.l10n.commonRemove,
                  icon: CupertinoIcons.trash,
                  color: CupertinoColors.destructiveRed,
                  onTap: () => onRemove(query),
                ),
              ],
              child: YorinContextMenu(
                entries: () => [
                  YorinMenuAction(
                    label: context.l10n.browseRemoveFromHistory,
                    icon: CupertinoIcons.trash,
                    destructive: true,
                    onTap: () => onRemove(query),
                  ),
                ],
                onTap: () => onSearch(query),
                child: ColoredBox(
                  color: palette.background,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        // iOS `Label(query, systemImage: "clock.arrow.circlepath")`.
                        SfSymbol(
                          'clock.arrow.circlepath',
                          size: 17,
                          color: palette.primary,
                          fallback: CupertinoIcons.arrow_counterclockwise,
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(query, style: IosType.body.copyWith(color: palette.onSurface))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (showClear && suggestions.isNotEmpty)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 10),
              alignment: Alignment.centerLeft,
              onPressed: onClear,
              child: Text(context.l10n.browseClearSearchHistory, style: IosType.body.copyWith(color: CupertinoColors.destructiveRed)),
            ),
        ],
      ),
    );
  }
}

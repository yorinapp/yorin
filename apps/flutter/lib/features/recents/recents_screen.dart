import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/haptics.dart';
import '../../data/downloads/download_providers.dart' show chapterDownloadQueueProvider;
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/glass.dart' show GlassGroup;
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../library/library_chrome.dart' show BarIconButton, GlassCapsule;
import '../../l10n/l10n.dart';
import '../library/library_modes.dart';
import '../library/search_drawer.dart' show LibrarySearchDrawerState;
import '../../app/shell_navigation.dart';
import '../library/title_aliases.dart' show TitleAliases, titleAliasesProvider;
import '../search/search_screen.dart' show GlassSearchField;
import '../search/search_widgets.dart' show ModeChip;
import '../../design/widgets/yorin_nav_bar.dart' show NavBarMetrics;
import 'capsule_segments.dart';
import 'library_update/library_update_views.dart';
import 'library_update/library_updater.dart';
import 'media_recents.dart';
import 'media_update_service.dart';
import 'novel_recents.dart';
import 'reading_stats_card.dart';
import 'recent_row.dart';
import 'recents_hooks.dart';
import 'recents_logic.dart';
import 'recents_model.dart';
import 'recents_options.dart';
import 'recents_options_sheet.dart';
import 'recently_added_row.dart';

/// J2K's Recents tab (iOS `RecentsView`): grouped new chapters / continue reading / new additions, all activity,
/// history and updates, with each manga's chapters folded under one row. Pulling down checks the library for new
/// chapters, as in J2K.
class RecentsScreen extends ConsumerStatefulWidget {
  const RecentsScreen({super.key});

  @override
  ConsumerState<RecentsScreen> createState() => _RecentsScreenState();
}

class _RecentsScreenState extends ConsumerState<RecentsScreen> {
  static const _searchHeight = 54.0;

  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  late final ScrollController _scroll = ScrollController(initialScrollOffset: _searchHeight);

  /// Media modes have their own list (no search field), so their own scroll position.
  final _mediaScroll = ScrollController();
  MediaRecentsPage _mediaPage = MediaRecentsPage.history;
  Timer? _debounce;

  /// The scroll offset at which the search drawer starts closing, from the last layout.
  double _drawerStart = 0;

  /// Rows whose folded chapters are flipped from the default (J2K's `expandedSectionsMap`).
  final _toggled = <String>{};

  /// The sections, worked out again only when what they come from changes (not on a chevron toggle, a download tick
  /// or a keystroke that the search has not caught up with yet).
  final _sections = RecentSectionsCache();
  late final LibraryUpdater _updater;

  @override
  void initState() {
    super.initState();
    _updater = ref.read(libraryUpdaterProvider);
    // "By week" follows the region's first weekday, as iOS `Calendar.current` does.
    RecentsLogic.weekStart =
        RecentsLogic.firstWeekdayForRegion(WidgetsBinding.instance.platformDispatcher.locale.countryCode);
    _updater.progress.addListener(_onProgress);
    // A search runs in the database once typing pauses; the first load starts at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(recentsProvider.notifier).load(query: '');
    });
  }

  /// Whether the tab is on screen: an inactive tab or a page over it (the reader) turns tickers off.
  bool? _visible;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    // After the frame: telling the model may reload it, and providers are not modified while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visible == visible) ref.read(recentsProvider.notifier).setVisible(visible);
    });
  }

  @override
  void dispose() {
    _updater.progress.removeListener(_onProgress);
    _debounce?.cancel();
    _query.dispose();
    _queryFocus.dispose();
    _scroll.dispose();
    _mediaScroll.dispose();
    super.dispose();
  }

  void _onProgress() {
    // The end of a run refreshes the list; changes the run writes along the way reload it through the database.
    if (_updater.progress.value == null && mounted) ref.read(recentsProvider.notifier).load();
  }

  void _onQueryChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) ref.read(recentsProvider.notifier).load(query: value);
    });
  }

  Future<void> _refresh() async {
    // J2K: pulling Recents down updates the library.
    Haptics.play(HapticEvent.press);
    if (!_updater.isRunning) _updater.start();
    await ref.read(recentsProvider.notifier).load();
  }

  void _toggle(RecentItem item) => setState(() {
    if (!_toggled.remove(item.id)) _toggled.add(item.id);
  });

  /// The page around a body: the toolbar row ([toolbar]) at the top, [body] below it.
  Widget _page(BuildContext context, Widget toolbar, Widget body) {
    final safeTop = MediaQuery.paddingOf(context).top;
    return CupertinoPageScaffold(
      backgroundColor: context.palette.background,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(Spacing.l, safeTop, Spacing.l, 0),
              // The toolbar's glass groups share one read of the backdrop.
              child: SizedBox(height: NavBarMetrics.button, child: GlassGroup(child: toolbar)),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  Widget _largeTitle(BuildContext context) => SliverToBoxAdapter(child: _largeTitleBox(context));

  Widget _largeTitleBox(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Spacing.l, 13, Spacing.l, 12),
    child: Semantics(
      header: true,
      child: Text(context.l10n.recentsTitle, style: IosType.largeTitle.copyWith(color: context.palette.onSurface)),
    ),
  );

  /// The large title with the search drawer below it. The sliver is the title plus the field's 54 points; while the
  /// first 54 points scroll off (the start offset), the title stays put and the drawer under it closes, as UIKit's
  /// `hidesSearchBarWhenScrolling` does. Past that the title scrolls away.
  Widget _titleWithSearchDrawer(BuildContext context) {
    // Built once per page build, outside the layout builder, which runs on every scroll frame: the same widgets
    // there are skipped, so the title and the field (a whole EditableText) do not rebuild while the list scrolls.
    final title = Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 13, Spacing.l, 12),
      child: Semantics(
        header: true,
        child: Text(context.l10n.recentsTitle, style: IosType.largeTitle.copyWith(color: context.palette.onSurface)),
      ),
    );
    final field = RecentsSearchDrawerSnap(
      start: () => _drawerStart,
      extent: _searchHeight,
      child: Padding(
        padding: const EdgeInsets.only(bottom: _searchHeight - 44),
        child: GlassSearchField(
          controller: _query,
          focusNode: _queryFocus,
          placeholder: context.l10n.recentsSearchPlaceholder,
          onChanged: _onQueryChanged,
        ),
      ),
    );
    return SliverLayoutBuilder(
        builder: (context, constraints) {
          // Where the drawer starts closing (after a refresh control that is showing).
          _drawerStart = constraints.precedingScrollExtent;
          final hidden = constraints.scrollOffset.clamp(0.0, _searchHeight);
          final open = _searchHeight - hidden;
          return SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: hidden),
                title,
                ClipRect(
                  child: SizedBox(
                    height: open,
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: _searchHeight,
                      maxHeight: _searchHeight,
                      child: Opacity(
                        opacity: (open / _searchHeight).clamp(0.0, 1.0),
                        child: field,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
  }

  /// iOS `MediaRecentsView`: the toolbar is only the mode chip; no search; History | Updates.
  Widget _mediaBody(BuildContext context, LibraryMode mode) {
    final slivers = mediaRecentsSlivers(
      context,
      ref,
      mode: mode,
      page: _mediaPage,
      onPage: (p) {
        // iOS asks `MediaUpcomingStore.upcoming` each time the Updates page opens (its hour-long cache makes that
        // cheap), so countdowns that have passed drop out.
        if (p == MediaRecentsPage.updates) ref.invalidate(mediaRecentsUpcomingProvider(mode));
        setState(() => _mediaPage = p);
      },
    );
    return _page(
      context,
      const Row(children: [ModeChip()]),
      CustomScrollView(
        controller: _mediaScroll,
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          CupertinoSliverRefreshControl(
            onRefresh: () async {
              // iOS: on Updates, pulling down checks the library for new episodes first (`MediaUpdateService`,
              // trigger `.manual`), then reloads.
              if (_mediaPage == MediaRecentsPage.updates) {
                await ref.read(mediaUpdateServiceProvider).refresh();
                if (!mounted) return;
              }
              ref.invalidate(mediaRecentsUpcomingProvider(mode));
              await ref.read(mediaRecentsHistoryProvider(mode).future);
            },
          ),
          _largeTitle(context),
          ...slivers,
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 78)),
        ],
      ),
    );
  }

  /// iOS `NovelRecentsView`: the toolbar is only the mode chip; History | Updates of the novels.
  Widget _novelBody(BuildContext context) =>
      _page(context, const Row(children: [ModeChip()]), NovelRecentsBody(largeTitle: _largeTitleBox(context)));

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(modeProvider).mode;
    // iOS rebuilds the tab for another mode (`.id(mode)`), so a media mode always opens on History.
    ref.listen(modeProvider.select((s) => s.mode), (previous, next) {
      if (previous != next) _mediaPage = MediaRecentsPage.history;
    });
    // The tablet sidebar's Updates row.
    ref.listen(recentsUpdatesRequestProvider, (previous, next) {
      if (previous == next) return;
      _setViewType(RecentsViewType.updates);
      if (mode.isMedia) setState(() => _mediaPage = MediaRecentsPage.updates);
    });
    if (mode == LibraryMode.novels) return _novelBody(context);
    if (mode.isMedia) return _mediaBody(context, mode);
    final palette = context.palette;
    final options = ref.watch(recentsOptionsProvider);
    // Changing "Collapse grouped chapters" puts every row back on the new default (iOS `toggled = []`).
    ref.listen(recentsOptionsProvider.select((o) => (o.collapseHistory, o.collapseUpdates)), (previous, next) {
      if (previous != next) setState(_toggled.clear);
    });
    final model = ref.watch(recentsProvider);
    final actions = ref.watch(recentsActionsProvider);
    // iOS: `arrow.down.circle.fill` while the download queue has something in it.
    final downloading = actions.openDownloads != null &&
        // Only whether the queue is empty: each progress tick would otherwise rebuild the whole tab.
        !ref.watch(chapterDownloadQueueProvider.select((q) => q.value?.isEmpty ?? true));
    final query = _query.text;
    final sections = _sections.of(model, ref.watch(titleAliasesProvider), options, query);
    final collapsedByDefault = options.collapsedByDefault;
    final notifier = ref.read(recentsProvider.notifier);
    final rowActions = RecentRowActions(
      setRead: (chapters, read) => notifier.setRead(chapters, read),
      removeFromHistory: notifier.removeFromHistory,
      removeAllHistory: notifier.removeAllHistory,
    );
    final style = RecentRowStyle.of(options);
    final hasMore = model.loaded && model.hasMore(options.viewType, query);
    final empty = model.loaded && sections.isEmpty && !hasMore;
    final card = palette.card(dark: context.isDark);
    final barAccent = palette.readableAccent(card);

    // The toolbar (iOS `.toolbar`): the mode chip with Downloads in one glass group, the library update menu and
    // Display options in the other.
    final toolbar = Row(
      children: [
        ModeChip(
          trailing: [
            BarIconButton(
              icon: downloading ? CupertinoIcons.arrow_down_circle_fill : CupertinoIcons.arrow_down_circle,
              label: context.l10n.libraryDownloads,
              onPressed: actions.openDownloads == null ? null : () => actions.openDownloads!(context),
            ),
          ],
        ),
        const Spacer(),
        GlassCapsule(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LibraryUpdateMenu(),
              const SizedBox(width: 14),
              Semantics(
                button: true,
                label: context.l10n.recentsDisplayOptions,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showRecentsOptionsSheet(
                    context,
                    startingTab: RecentsOptionsTab.forViewType(options.viewType),
                    clearHistory: notifier.clearHistory,
                  ),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(CupertinoIcons.slider_horizontal_3, size: 24, color: barAccent),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return _page(
      context,
      toolbar,
      Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollEndNotification && n.metrics.extentAfter < 600 && hasMore) {
                notifier.loadMore(options.viewType);
              }
              return false;
            },
            child: CustomScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              slivers: [
                CupertinoSliverRefreshControl(onRefresh: _refresh),
                ...readableSlivers(MediaQuery.sizeOf(context).width, [
                // iOS `.searchable(prompt: "Search recents")` in a large-title bar: the glass field sits in the bar's
                // drawer under the "Recents" title, tucked away until the list is pulled down.
                _titleWithSearchDrawer(context),
                // A header card that draws nothing (no Continue on, no recap ready) takes no space either.
                if (query.isEmpty)
                  for (final build in actions.header)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                        child: _GapBelowIfShown(gap: 8, child: Builder(builder: build)),
                      ),
                    ),
                // iOS `RecentlyAddedRow` between "Continue on" and the view picker: only when turned on in the options.
                if (query.isEmpty && options.showRecentlyAdded)
                  SliverToBoxAdapter(
                    child: RecentlyAddedRow(
                      mode: LibraryMode.manga,
                      entries: ref.watch(recentlyAddedProvider(LibraryMode.manga)).value ?? const [],
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Spacing.l, 11, Spacing.l, 15),
                    child: CapsuleSegments<RecentsViewType>(
                      values: RecentsViewType.values,
                      selected: options.viewType,
                      titleOf: (t) => t.title,
                      // The expanded rows stay (iOS keeps `toggled`; only "Collapse grouped chapters" resets it).
                      onChanged: (t) =>
                          ref.read(recentsOptionsProvider.notifier).update((o) => o.copyWith(viewType: t)),
                    ),
                  ),
                ),
                if (query.isEmpty && model.activity.hasHistory && actions.habitsHeader != null)
                  SliverToBoxAdapter(child: actions.habitsHeader!(context, options.showToday))
                else if (query.isEmpty && model.activity.hasHistory && options.showToday)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Spacing.l, 2, Spacing.l, 6),
                      child: TodayCard(
                        activity: model.activity,
                        onOpen: actions.openToday == null ? null : () => actions.openToday!(context),
                      ),
                    ),
                  ),
                if (query.isEmpty && model.activity.hasHistory && options.showReadingStats)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Spacing.l, 2, Spacing.l, 8),
                      child: ReadingStatsCard(
                        activity: model.activity,
                        onOpen: actions.openStats == null ? null : () => actions.openStats!(context),
                        onOpenRecaps: actions.openRecaps == null ? null : () => actions.openRecaps!(context),
                      ),
                    ),
                  ),
                if (query.isEmpty)
                  for (final build in actions.afterStats)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                        child: _GapBelowIfShown(gap: 8, child: Builder(builder: build)),
                      ),
                    ),
                const SliverToBoxAdapter(child: LibraryUpdateProgressBar()),
                for (final section in sections)
                  ..._section(section, rowActions, style, model, collapsedByDefault, options),
                // iOS: the ProgressView row's `.task(id: viewType-depth)` asks for the next page as soon as it
                // appears, so a short first page (Grouped folding many chapters into few rows) keeps loading
                // without a drag.
                if (hasMore)
                  // Only near the screen: a box adapter is built wherever it is, so a row built far below would page
                  // in the whole history one page after another, regrouping and rebuilding all of it each time.
                  SliverLayoutBuilder(
                    builder: (context, constraints) => SliverToBoxAdapter(
                      child: RecentsLoadMoreRow(
                        id: '${options.viewType.name}-${model.depth}',
                        near: constraints.remainingCacheExtent > 0,
                        onAppear: () => notifier.loadMore(options.viewType),
                      ),
                    ),
                  )
                else
                  SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 90)),
                // iOS `.searchable` in a large-title bar: the field stays tucked under the title until pulled
                // down. Keep the list at least a screen plus the field long, so the start offset that hides
                // it holds while rows are still loading or few.
                ]),
                const _MinimumScrollExtent(extra: _searchHeight),
              ],
            ),
          ),
          if (empty)
            IgnorePointer(
              child: Center(
                child: EmptyStateView(
                  icon: CupertinoIcons.clock,
                  title: options.viewType == RecentsViewType.updates ? context.l10n.recentsEmptyUpdates : context.l10n.recentsEmptyHistory,
                  message: context.l10n.recentsEmptyMessage,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _section(
    RecentSection section,
    RecentRowActions rowActions,
    RecentRowStyle style,
    RecentsState model,
    bool collapsedByDefault,
    RecentsOptions options,
  ) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    // iOS `.listStyle(.plain)`: a section's header sticks to the top while its rows scroll under it, until the next
    // section pushes it away. The group holds the header to its own section.
    return [
      SliverMainAxisGroup(
        slivers: [
          if (section.title case final title?) ...[
            const SliverToBoxAdapter(child: SizedBox(height: 31 - _pinnedHeaderTop)),
            PinnedHeaderSliver(
              child: ColoredBox(
                color: palette.background,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Spacing.l, _pinnedHeaderTop, Spacing.l, 4),
                  child: Semantics(
                    header: true,
                    child: Text(title, style: IosType.subheadline.semibold.copyWith(color: accent)),
                  ),
                ),
              ),
            ),
          ],
          ..._sectionBody(section, rowActions, style, model, collapsedByDefault, options, palette, accent),
        ],
      ),
    ];
  }

  /// The space above a section title inside its pinned header (the rest of the 31 above it scrolls away).
  static const _pinnedHeaderTop = 6.0;

  List<Widget> _sectionBody(
    RecentSection section,
    RecentRowActions rowActions,
    RecentRowStyle style,
    RecentsState model,
    bool collapsedByDefault,
    RecentsOptions options,
    Palette palette,
    Color accent,
  ) {
    return [
      SliverList.separated(
        itemCount: section.items.length,
        separatorBuilder: (context, _) => Padding(
          padding: const EdgeInsets.only(left: 76, right: Spacing.l),
          child: Container(height: 0.5, color: palette.separator),
        ),
        itemBuilder: (context, index) {
          final item = section.items[index];
          return RecentRow(
            key: ValueKey(item.id),
            item: item,
            expanded: _toggled.contains(item.id) == collapsedByDefault,
            style: style,
            tracked: model.trackedIds.contains(item.manga.id ?? -1),
            actions: rowActions,
            onToggle: () => _toggle(item),
          );
        },
      ),
      // J2K's footers under the grouped view's blocks: "View all updates", "View history".
      if (section.kind == RecentSectionKind.newChapters)
        _footer(context.l10n.recentsViewAllUpdates, accent, () => _setViewType(RecentsViewType.updates)),
      if (section.kind == RecentSectionKind.continueReading)
        _footer(context.l10n.recentsViewHistory, accent, () => _setViewType(RecentsViewType.history)),
    ];
  }

  void _setViewType(RecentsViewType type) =>
      ref.read(recentsOptionsProvider.notifier).update((o) => o.copyWith(viewType: type));

  /// A borderless button as wide as the list, its text at the trailing edge (iOS `.frame(maxWidth: .infinity,
  /// alignment: .trailing)`): the whole row takes the tap.
  Widget _footer(String title, Color accent, VoidCallback onTap) => SliverToBoxAdapter(
    child: Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 8, Spacing.l, 8),
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(title, style: IosType.subheadline.medium.copyWith(color: accent)),
          ),
        ),
      ),
    ),
  );
}

/// iOS `.searchable` in a large-title bar (UIKit's search drawer), around the field of [RecentsScreen]: a scroll that
/// ends with the drawer part way open snaps it fully open or closed, and once it has closed a tab re-tap or status bar
/// tap scrolls back to the large title with the drawer still closed ([ShellNavigation.scrollTopTargets]). The drawer
/// closes over the scroll offsets [start] to [start] + [extent]; its fading is drawn by the screen.
class RecentsSearchDrawerSnap extends StatefulWidget {
  const RecentsSearchDrawerSnap({super.key, required this.start, required this.extent, required this.child});

  final ValueGetter<double> start;
  final double extent;
  final Widget child;

  @override
  State<RecentsSearchDrawerSnap> createState() => RecentsSearchDrawerSnapState();
}

class RecentsSearchDrawerSnapState extends State<RecentsSearchDrawerSnap> {
  ScrollPosition? _position;

  /// Whether the drawer has closed and stays closed on a scroll to the top. The list opens with it closed.
  bool collapsed = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (identical(position, _position)) return;
    _detach();
    _position = position;
    if (position != null) {
      position.addListener(_onScroll);
      position.isScrollingNotifier.addListener(_onScrollingChanged);
      ShellNavigation.scrollTopTargets[position] = scrollTopTarget;
    }
  }

  void _detach() {
    final old = _position;
    if (old == null) return;
    old.removeListener(_onScroll);
    old.isScrollingNotifier.removeListener(_onScrollingChanged);
    if (ShellNavigation.scrollTopTargets[old] == scrollTopTarget) ShellNavigation.scrollTopTargets[old] = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  /// A re-tap's target: the large title with the drawer closed, once it has closed; else the list's start.
  double? scrollTopTarget() {
    final position = _position;
    if (!collapsed || position == null || !position.hasPixels) return null;
    return (widget.start() + widget.extent).clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  void _onScroll() {
    final position = _position;
    if (position == null) return;
    final start = widget.start();
    final pixels = position.pixels;
    if (pixels >= start + widget.extent - 0.5) {
      collapsed = true;
    } else if (pixels <= start + 0.5) {
      collapsed = false;
    }
  }

  /// When a scroll ends with the drawer part way open, it snaps to whichever side is nearer.
  void _onScrollingChanged() {
    final position = _position;
    if (position == null || position.isScrollingNotifier.value) return;
    final start = widget.start();
    final target = LibrarySearchDrawerState.snapTarget(position.pixels, start, start + widget.extent);
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_position, position) || !position.hasPixels || position.isScrollingNotifier.value) {
        return;
      }
      position.animateTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// [RecentsLogic.sections] of the last rows, aliases, options and query; the same inputs give the same list.
class RecentSectionsCache {
  RecentsState? _model;
  TitleAliases? _aliases;
  RecentsOptions? _options;
  String? _query;
  List<RecentSection> _sections = const [];

  /// How many times the sections were worked out (tests).
  int computations = 0;

  List<RecentSection> of(RecentsState model, TitleAliases aliases, RecentsOptions options, String query) {
    if (identical(model, _model) && identical(aliases, _aliases) && identical(options, _options) && query == _query) {
      return _sections;
    }
    _model = model;
    _aliases = aliases;
    _options = options;
    _query = query;
    computations++;
    return _sections = RecentsLogic.sections(
      type: options.viewType,
      input: model.inputWith(aliases),
      query: query,
      options: options.logic,
    );
  }
}

/// iOS `AdaptiveLayout.readableWidth`: the widest a plain list's rows get before the list gains side margins.
const readableContentWidth = 820.0;

/// iOS `.readableContentWidth()`: on a window wider than [readableContentWidth] (an iPad), [slivers] get side
/// margins that hold them to that width; narrower windows are unchanged.
List<Widget> readableSlivers(double width, List<Widget> slivers) {
  final margin = (width - readableContentWidth) / 2;
  if (margin <= 0) return slivers;
  return [
    for (final sliver in slivers)
      SliverPadding(padding: EdgeInsets.symmetric(horizontal: margin), sliver: sliver),
  ];
}

/// Pads [child] with [gap] below it, but only when the child has a height (a header card that is hidden takes no
/// space).
class _GapBelowIfShown extends SingleChildRenderObjectWidget {
  const _GapBelowIfShown({required this.gap, super.child});
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGapBelowIfShown(gap);

  @override
  void updateRenderObject(BuildContext context, _RenderGapBelowIfShown renderObject) => renderObject.gap = gap;
}

class _RenderGapBelowIfShown extends RenderProxyBox {
  _RenderGapBelowIfShown(this._gap);
  double _gap;
  set gap(double value) {
    if (value == _gap) return;
    _gap = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.copyWith(minHeight: 0), parentUsesSize: true);
    final h = child.size.height;
    size = constraints.constrain(Size(child.size.width, h > 0 ? h + _gap : 0));
  }
}

/// Empty space at the end of a scroll view so that its whole extent is at least the viewport plus [extra].
class _MinimumScrollExtent extends StatelessWidget {
  const _MinimumScrollExtent({required this.extra});
  final double extra;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final missing = constraints.viewportMainAxisExtent + extra - constraints.precedingScrollExtent;
      return SliverToBoxAdapter(child: SizedBox(height: missing > 0 ? missing : 0));
    },
  );
}

/// The end-of-list row while more rows can page in (iOS `ProgressView().task(id:)`): it calls [onAppear] once it is
/// [near] the viewport (in it or its cache extent) and again whenever [id] changes there, i.e. after each page lands.
class RecentsLoadMoreRow extends StatefulWidget {
  const RecentsLoadMoreRow({super.key, required this.id, required this.onAppear, this.near = true});

  final String id;
  final VoidCallback onAppear;
  final bool near;

  @override
  State<RecentsLoadMoreRow> createState() => _RecentsLoadMoreRowState();
}

class _RecentsLoadMoreRowState extends State<RecentsLoadMoreRow> {
  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(RecentsLoadMoreRow old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || (widget.near && !old.near)) _schedule();
  }

  /// After the frame, as providers are not modified while building.
  void _schedule() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.near) widget.onAppear();
      });

  @override
  Widget build(BuildContext context) => const LoadingView();
}

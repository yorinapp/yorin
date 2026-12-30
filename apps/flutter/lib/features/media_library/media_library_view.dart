/// The Anime and Movies & TV library (iOS `MediaLibraryView`): the servers strip, Continue watching, Source and shelf
/// chips, capsule category tabs over a poster grid. A long press starts multi-select with a bar on top (Categories,
/// Watched, Unwatched, Remove); the tune button opens Display. Replaces the minimal
/// `mediaLibrarySlivers` of `media_show/library`.
///
/// Library mounts it through `libraryModeSliversProvider` ([mediaLibrarySliversFor]) and
/// `libraryModeActionsProvider` ([mediaLibraryActionsFor]).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart' show NativeTabBarCover;

import '../../data/db/repositories/media_repository.dart' show MediaHistoryItem;
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/motion_slot.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../library/library_cells.dart' show CoverBadges, CoverBadgeData, ReadingProgressBar, SelectionMark;
import '../library/library_chrome.dart' show BarIconButton, BoldChevron;
import '../library/library_settings.dart' show LibraryLayout;
import '../library/anchored_menu.dart';
import '../library/library_screen.dart' show LibraryReveal, SliverReveal;
import '../../design/adaptive_layout.dart';
import '../account/widgets/account_widgets.dart' show isPadIdiom;
import '../../data/db/media_records.dart' show MediaKind;
import 'media_library_options.dart';
import '../library/library_headers.dart'
    show EmptyCategoryNote, LibraryCategoryTabs, LibraryUnavailableView, PinnedHeaderDelegate, categoryHeaderHeightOf, categoryTabsHeightOf;
import '../library/library_providers.dart' show neighborCategory, libraryQueryProvider;
import '../../design/widgets/yorin_nav_bar.dart' show NavBarMetrics;
import '../library/library_hooks.dart';
import '../library/library_modes.dart';
import '../library/title_aliases.dart' show TitleKind, titleAliasesProvider;
import '../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../media_show/detail/media_playback.dart';
import '../media_show/media_target.dart';
import '../media_show/media_widgets.dart';
import '../media_tracking/media_tracking_manager.dart' show MediaTrackBadge;
import '../media_tracking/media_track_toasts.dart' show MediaTrackToastStyle;
import '../media_tracking/media_tracking_providers.dart' show mediaTrackBadgesProvider, mediaTrackingManagerProvider;
import '../media_tracking/tracker_widgets.dart' show MediaTrackBadgeView;
import '../servers/library_servers.dart';
import '../servers/library_servers_ui.dart' show ServerLibraryGrid;
import '../servers/server_status.dart' show libraryServersProvider;
import '../settings/settings_providers.dart';
import '../library/library_pinning.dart';
import '../../domain/library_pins.dart';
import 'media_library_logic.dart';
import 'media_library_sheets.dart';
import 'media_library_state.dart';
import '../../l10n/l10n.dart';

/// "Browse sources": the shell switches to the Browse tab. The app overrides it; without one the empty state has no
/// button.
final mediaLibraryBrowseActionProvider = Provider<void Function(BuildContext context)?>((ref) => null);

/// "Update category" on a category header: refreshes those titles' episodes. The app overrides it; without one the
/// header offers no update.
final mediaCategoryUpdateProvider = Provider<void Function(WidgetRef ref, Set<int> mediaIds)?>((ref) => null);

/// Which way the shown category last changed and when (milliseconds since the epoch), for the push transition.
typedef MediaPageSwitch = ({bool forward, int at});

class MediaPageSwitchNotifier extends Notifier<MediaPageSwitch?> {
  MediaPageSwitchNotifier(this.mode);
  final LibraryMode mode;

  @override
  MediaPageSwitch? build() => null;

  void set(MediaPageSwitch value) => state = value;
}

final mediaPageSwitchProvider =
    NotifierProvider.family<MediaPageSwitchNotifier, MediaPageSwitch?, LibraryMode>(MediaPageSwitchNotifier.new);

/// The Tabs and Title only layouts, one category at a time (iOS Manga `page(_:)` and `select(_:ids:)`): a sideways drag
/// on the page, a pill or VoiceOver's next and previous switch category.
abstract final class MediaLibraryPaging {
  static final _headerKeys = <LibraryMode, GlobalKey>{};

  /// The pinned header of [mode]'s page; drags that start below it switch category.
  static GlobalKey headerKey(LibraryMode mode) => _headerKeys.putIfAbsent(mode, GlobalKey.new);

  /// Whether [mode] shows one category at a time, with another to switch to.
  static bool pages(WidgetRef ref, LibraryMode mode) {
    if (mode != LibraryMode.anime && mode != LibraryMode.moviesTV) return false;
    if (ref.watch(mediaLibraryDisplayProvider).categoryLayout == MediaCategoryLayout.sections) return false;
    final data = ref.watch(mediaLibraryDataProvider(mode));
    return data.items.isNotEmpty && data.tabs.length > 1;
  }

  /// Whether [global] is on the page content, below the pinned header.
  static bool onPage(LibraryMode mode, Offset global) {
    final box = headerKey(mode).currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    return global.dy > box.localToGlobal(Offset(0, box.size.height)).dy;
  }

  /// Shows category [id]: the selection haptic and a push from the side it lies on.
  static void select(WidgetRef ref, LibraryMode mode, int id) {
    final data = ref.read(mediaLibraryDataProvider(mode));
    final ids = [for (final t in data.tabs) t.id];
    final from = _tabFor(data, ref.read(mediaSelectedTabProvider(mode)))?.id;
    final fromIndex = from == null ? 0 : ids.indexOf(from).clamp(0, ids.length);
    HapticFeedback.selectionClick();
    if (id != from) {
      ref.read(mediaPageSwitchProvider(mode).notifier).set((forward: ids.indexOf(id) >= fromIndex, at: DateTime.now().millisecondsSinceEpoch));
    }
    ref.read(mediaSelectedTabProvider(mode).notifier).select(id);
  }

  /// The next (+1) or previous (-1) category, when there is one.
  static void step(WidgetRef ref, LibraryMode mode, int step) {
    final data = ref.read(mediaLibraryDataProvider(mode));
    final current = _tabFor(data, ref.read(mediaSelectedTabProvider(mode)));
    if (current == null) return;
    final ids = [for (final t in data.tabs) t.id];
    final next = neighborCategory(current.id, ids, step);
    if (next != null) select(ref, mode, next);
  }
}

/// A title of a newly shown category sliding in from the side (or fading in with Reduce Motion), while the switch
/// [from] is under way; titles built later (scrolled to) just show.
class _PageSlideIn extends StatefulWidget {
  const _PageSlideIn({super.key, required this.from, required this.child});
  final MediaPageSwitch? from;
  final Widget child;

  static const duration = Duration(milliseconds: 320);

  @override
  State<_PageSlideIn> createState() => _PageSlideInState();
}

class _PageSlideInState extends State<_PageSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: _PageSlideIn.duration, value: 1);

  @override
  void initState() {
    super.initState();
    final from = widget.from;
    if (from == null) return;
    final elapsed = DateTime.now().millisecondsSinceEpoch - from.at;
    if (elapsed < _PageSlideIn.duration.inMilliseconds) {
      _controller.forward(from: (elapsed / _PageSlideIn.duration.inMilliseconds).clamp(0.0, 1.0));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final direction = (widget.from?.forward ?? true) ? 1.0 : -1.0;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        if (_controller.value >= 1) return child!;
        final t = Curves.easeOutCubic.transform(_controller.value);
        return reduce ? Opacity(opacity: t, child: child) : Transform.translate(offset: Offset(direction * width * (1 - t), 0), child: child);
      },
    );
  }
}

/// The slivers of [mode]'s library; [header] goes above them (the servers strip). Register it as
/// `libraryModeSliversProvider`'s entry: `LibraryMode.anime: mediaLibrarySliversFor(LibraryMode.anime, header: [...])`.
LibraryModeSlivers mediaLibrarySliversFor(LibraryMode mode, {List<Widget> header = const []}) =>
    (context, ref) => [MediaLibrarySlivers(mode: mode, header: header)];

/// The trailing buttons of the library bar: Display, or Select all and Done while selecting.
/// None while the library is empty and nothing is selected, so the bar draws no empty glass pill (iOS shows nothing).
LibraryModeActions mediaLibraryActionsFor(LibraryMode mode) => (context, ref) =>
    ref.watch(mediaSelectionProvider) == null && ref.watch(mediaLibraryDataProvider(mode)).items.isEmpty
        ? const []
        : [MediaLibraryBarActions(mode: mode)];

class MediaLibraryBarActions extends ConsumerWidget {
  const MediaLibraryBarActions({super.key, required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(mediaSelectionProvider);
    final data = ref.watch(mediaLibraryDataProvider(mode));
    final palette = context.palette;
    final accent = palette.readableAccent(palette.card(dark: context.isDark));
    if (selection != null) {
      // iOS: one toolbar group, "Select all" and a semibold "Done".
      final ids = [for (final i in _visibleItems(ref, mode, data)) i.id];
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoButton(
            padding: const EdgeInsets.only(left: 14, right: 8),
            minimumSize: const Size(44, 44),
            onPressed: () {
              HapticFeedback.selectionClick();
              ref.read(mediaSelectionProvider.notifier).addAll(ids);
            },
            child: Text(context.l10n.mediaSelectAll, style: IosType.body.copyWith(color: accent)),
          ),
          CupertinoButton(
            padding: const EdgeInsets.only(left: 8, right: 14),
            minimumSize: const Size(44, 44),
            onPressed: ref.read(mediaSelectionProvider.notifier).end,
            child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: accent)),
          ),
        ],
      );
    }
    if (data.items.isEmpty) return const SizedBox.shrink();
    // The Manga library's options sheet: Filter, Sort, Display and Categories.
    return BarIconButton(
      icon: CupertinoIcons.slider_horizontal_3,
      label: context.l10n.mediaFilterSortDisplay,
      onPressed: () => showMediaLibraryOptions(context, mode: mode),
    );
  }
}

/// The titles of the tab that shows, after the Source filter and the shelf, in the Display sheet's sort.
List<MediaLibraryItem> _visibleItems(WidgetRef ref, LibraryMode mode, MediaLibraryData data) {
  if (ref.watch(mediaLibraryDisplayProvider).categoryLayout == MediaCategoryLayout.sections) {
    final seen = <int>{};
    return [
      for (final t in data.tabs)
        for (final i in _filtered(ref, mode, t.items))
          if (seen.add(i.id)) i,
    ];
  }
  final tab = _currentTab(ref, mode, data);
  if (tab == null) return const [];
  final (sort, reversed) = ref.watch(mediaLibraryDisplayProvider).sortOf(tab.id);
  return _pinnedFirst(sort.sorted(_aliased(ref, _filtered(ref, mode, tab.items)), reversed: reversed));
}

/// Pinned titles first, most recently pinned first, whatever the sort (`LibraryPins.pinnedFirst`).
List<MediaLibraryItem> _pinnedFirst(List<MediaLibraryItem> items) => LibraryPins.pinnedFirst(items, (i) => i.pinnedAt);

/// iOS `currentItems`: each title as "English titles" shows it (anime only; movies and TV keep theirs), before the
/// sort, so the Title sort and the posters read the same name.
List<MediaLibraryItem> _aliased(WidgetRef ref, List<MediaLibraryItem> items) {
  final aliases = ref.watch(titleAliasesProvider);
  return [for (final i in items) i.withTitle(aliases.display(i.title, kind: TitleKind.ofMedia(i.kind)))];
}

MediaLibraryTab? _currentTab(WidgetRef ref, LibraryMode mode, MediaLibraryData data) =>
    _tabFor(data, ref.watch(mediaSelectedTabProvider(mode)));

/// The tab with id [selected], else the first with titles, else the first.
MediaLibraryTab? _tabFor(MediaLibraryData data, int selected) {
  if (data.tabs.isEmpty) return null;
  for (final t in data.tabs) {
    if (t.id == selected) return t;
  }
  return data.tabs.firstWhere((t) => t.items.isNotEmpty, orElse: () => data.tabs.first);
}

List<MediaLibraryItem> _filtered(WidgetRef ref, LibraryMode mode, List<MediaLibraryItem> items) {
  final servers = ref.watch(libraryServersProvider);
  final shelf = mode == LibraryMode.moviesTV ? ref.watch(mediaShelfProvider) : MediaShelf.all;
  final options = _sourceOptions(ref, mode, servers, items);
  final filter = options.isEmpty ? LibrarySourceFilter.all : ref.watch(mediaSourceFilterProvider(mode));
  var shown = LibraryServers.filter([for (final i in items) if (shelf.includes(i.kind)) i], filter, servers, (i) => i.sourceId);
  // The tablet toolbar's "Search library" field.
  final query = ref.watch(libraryQueryProvider).trim().toLowerCase();
  if (query.isNotEmpty) shown = [for (final i in shown) if (i.title.toLowerCase().contains(query)) i];
  // The Filter tab and the filter bar (the Manga library's filters with media terms).
  final filters = ref.watch(mediaLibraryFiltersProvider(mode));
  if (filters.activeCount == 0) return shown;
  return filters.apply(
    shown,
    downloadedIds: ref.watch(mediaDownloadedIdsProvider),
    trackedIds: ref.watch(mediaTrackBadgesProvider).keys.toSet(),
  );
}

/// The Source chips: only with servers, and in Anime only with a Jellyfin or Emby server or once a title from a server
/// is in it.
List<({LibrarySourceFilter filter, String title})> _sourceOptions(
  WidgetRef ref,
  LibraryMode mode,
  List<LibraryServer> servers,
  List<MediaLibraryItem> items,
) {
  if (servers.isEmpty) return const [];
  final ids = {for (final s in servers) s.sourceId};
  final hasMediaServer = servers.any((s) => !s.kind.isShare);
  if (mode != LibraryMode.moviesTV && !hasMediaServer && !items.any((i) => ids.contains(i.sourceId))) return const [];
  return LibrarySourceFilter.options(servers);
}

class MediaLibrarySlivers extends ConsumerWidget {
  const MediaLibrarySlivers({super.key, required this.mode, this.header = const []});
  final LibraryMode mode;
  final List<Widget> header;

  /// iOS: the sections of the page sit in a `VStack(spacing: 22)` padded 12 above and below.
  static const sectionSpacing = 22.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(mediaStatusCategoriesProvider);
    final data = ref.watch(mediaLibraryDataProvider(mode));
    final selection = ref.watch(mediaSelectionProvider);
    final selecting = selection != null;
    final display = ref.watch(mediaLibraryDisplayProvider);
    final filters = ref.watch(mediaLibraryFiltersProvider(mode));
    final filtersOpen = ref.watch(mediaFilterBarOpenProvider(mode));
    final servers = ref.watch(libraryServersProvider);
    final hides = ref.watch(continueWatchingHidesProvider);
    final options = _sourceOptions(ref, mode, servers, data.items);
    final sourceFilter = options.isEmpty
        ? LibrarySourceFilter.all
        : ref.watch(mediaSourceFilterProvider(mode)).resolved(servers);
    final chipServer = selecting ? null : LibraryServers.libraryServer(sourceFilter, servers);
    final shelf = mode == LibraryMode.moviesTV ? ref.watch(mediaShelfProvider) : MediaShelf.all;
    final tab = _currentTab(ref, mode, data);
    final continueItems = hides.visible(data.continueWatching, mediaId: (h) => h.media.id ?? 0, lastWatched: (h) => h.history.lastSeen);

    // iOS `reload()`: `selection.formIntersection(model.items.map(\.id))`.
    if (data.loaded && selection != null) {
      final ids = {for (final i in data.items) i.id};
      if (!ids.containsAll(selection)) {
        final notifier = ref.read(mediaSelectionProvider.notifier);
        WidgetsBinding.instance.addPostFrameCallback((_) => notifier.prune(ids));
      }
    }

    // The page's sections, 22 points apart.
    final sections = <Widget>[];
    void section(Widget sliver) {
      if (sections.isNotEmpty) sections.add(const SliverToBoxAdapter(child: SizedBox(height: sectionSpacing)));
      sections.add(sliver);
    }

    // iOS: recommendations friends sent for this mode first; nothing (and no gap) when there are none.
    if (data.loaded && !selecting) {
      final friends = ref.watch(libraryTopRowsProvider).fromFriends?.call(context, ref, mode);
      if (friends != null) section(SliverToBoxAdapter(child: friends));
    }
    // iOS: the servers strip is an empty view without servers, so the VStack adds no 22-point gap for it.
    if (data.loaded && !selecting && header.isNotEmpty && servers.isNotEmpty) {
      section(SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: header)));
    }
    if (!data.loaded) {
      section(const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 60), child: LoadingView())));
    } else if (data.items.isEmpty && chipServer == null) {
      section(SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.only(top: 60), child: _EmptyState(mode: mode))));
    } else {
      if (continueItems.isNotEmpty && display.showsContinue && !selecting) {
        section(SliverToBoxAdapter(child: _ContinueRow(items: continueItems)));
      }
      if (options.isNotEmpty) {
        section(SliverToBoxAdapter(
          child: MediaCapsuleTabs(
            items: [for (final o in options) (o.filter.rawValue, o.title, null)],
            selected: sourceFilter.rawValue,
            onSelect: (raw) => ref.read(stringSettingProvider(MediaLibraryKeys.source(mode)).notifier).set(raw),
          ),
        ));
      }
      if (mode == LibraryMode.moviesTV) {
        section(SliverToBoxAdapter(
          child: MediaCapsuleTabs(
            items: [for (final s in MediaShelf.values) (s.name, s.title, null)],
            selected: shelf.name,
            onSelect: (name) => ref.read(mediaShelfProvider.notifier).select(MediaShelf.fromName(name)),
          ),
        ));
      }
      if (chipServer != null) {
        section(ServerLibraryGrid(
          server: chipServer,
          section: ServerLibraryBrowse.section(anime: mode == LibraryMode.anime, shelf: shelf.title),
          saved: {for (final i in data.items) if (i.sourceId == chipServer.sourceId) i.url},
        ));
      } else if (filters.activeCount > 0 && data.tabs.every((t) => _filtered(ref, mode, t.items).isEmpty)) {
        // iOS `LibraryView`: "No matches" when the filters leave nothing.
        section(SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: LibraryUnavailableView(
              icon: CupertinoIcons.line_horizontal_3_decrease_circle,
              title: context.l10n.mediaNoMatches,
              message: mode == LibraryMode.anime ? context.l10n.mediaNoAnimeMatchFilters : context.l10n.mediaNoShowsMatchFilters,
              actions: [
                CupertinoButton.filled(
                  borderRadius: BorderRadius.circular(100),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  minimumSize: const Size(0, 34),
                  onPressed: () => ref.read(mediaLibraryOptionsWriterProvider).setFilters(mode, const MediaLibraryFilters()),
                  child: Text(context.l10n.mediaClearFilters, style: IosType.subheadline.semibold.copyWith(color: context.palette.onPrimary)),
                ),
              ],
            ),
          ),
        ));
      } else {
        final ids = [for (final t in data.tabs) t.id];
        switch (display.categoryLayout) {
          // iOS Manga `page(_:)`: one category at a time under a header that pins with the bar (the glass pills
          // over it in Tabs), swiped sideways to the next or previous one.
          case MediaCategoryLayout.tabs || MediaCategoryLayout.titleOnly:
            if (tab != null) {
              final tabs = display.categoryLayout == MediaCategoryLayout.tabs;
              final items = _sortedItems(ref, mode, tab, display);
              final header = Column(
                key: MediaLibraryPaging.headerKey(mode),
                children: [
                  if (tabs)
                    LibraryCategoryTabs(
                      tabs: [for (final t in data.tabs) (id: t.id, name: t.name, count: _filtered(ref, mode, t.items).length)],
                      selected: tab.id,
                      showCounts: display.showsCounts,
                      onSelect: (id) => MediaLibraryPaging.select(ref, mode, id),
                    ),
                  _header(context, ref, tab, items.length, display, collapsible: false, pageIds: ids),
                ],
              );
              final height = categoryHeaderHeightOf(context) + (tabs ? categoryTabsHeightOf(context) : 0);
              section(SliverMainAxisGroup(slivers: [
                _headerSliver(context, height, header, display.stickyHeaders),
                _categoryBody(context, ref, tab, display, selection, servers, paged: true),
              ]));
            }
          case MediaCategoryLayout.sections:
            for (final t in data.tabs) {
              final items = _sortedItems(ref, mode, t, display);
              if (items.isEmpty && filters.activeCount > 0) continue;
              final collapsed = display.collapsed.contains(t.id);
              section(SliverMainAxisGroup(slivers: [
                _headerSliver(
                  context,
                  categoryHeaderHeightOf(context),
                  _header(context, ref, t, items.length, display, collapsible: true, collapsed: collapsed),
                  display.stickyHeaders,
                ),
                // iOS animates collapsing and expanding (`Motion.animate`): the section folds up under the header.
                SliverReveal(open: !collapsed, sliver: _categoryBody(context, ref, t, display, selection, servers, compactEmpty: true)),
              ]));
            }
        }
      }
    }
    return SliverMainAxisGroup(slivers: [
      // J2K's filter bar under the toolbar, folding open and closed.
      SliverToBoxAdapter(child: LibraryReveal(open: filtersOpen && !selecting && data.items.isNotEmpty, child: MediaFilterBar(mode: mode))),
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ...sections,
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
    ]);
  }

  /// A category's titles after the Source, shelf and filters, in its sort (its header's own, else the library's).
  List<MediaLibraryItem> _sortedItems(WidgetRef ref, LibraryMode mode, MediaLibraryTab tab, MediaLibraryDisplay display) {
    final (sort, reversed) = display.sortOf(tab.id);
    return _pinnedFirst(sort.sorted(_aliased(ref, _filtered(ref, mode, tab.items)), reversed: reversed));
  }

  /// A category header: the name, its count, its own sort and "Update category". [pageIds] makes it one of the
  /// one-at-a-time layouts' (VoiceOver pages through them).
  Widget _header(
    BuildContext context,
    WidgetRef ref,
    MediaLibraryTab tab,
    int count,
    MediaLibraryDisplay display, {
    required bool collapsible,
    bool collapsed = false,
    List<int>? pageIds,
  }) {
    final writer = ref.read(mediaLibraryOptionsWriterProvider);
    final (sort, reversed) = display.sortOf(tab.id);
    final update = ref.watch(mediaCategoryUpdateProvider);
    final titleIds = {for (final i in tab.items) ...(i.groupedIds.isEmpty ? [i.id] : i.groupedIds)};
    return MediaCategoryHeader(
      name: tab.name,
      count: count,
      showCount: display.showsCounts,
      collapsible: collapsible,
      collapsed: collapsed,
      sort: sort,
      ascending: sort.ascending(reversed: reversed),
      onToggle: () {
        HapticFeedback.selectionClick();
        writer.toggleCollapsed(tab.id);
      },
      onSetSort: (s) => writer.pickCategorySort(tab.id, s),
      onUpdate: update == null ? null : () => update(ref, titleIds),
      onPage: pageIds == null ? null : (step) => MediaLibraryPaging.step(ref, mode, step),
    );
  }

  /// A header that pins under the bar when [pinned] (iOS `libraryPinnedGlass`): on the page colour while it scrolls,
  /// one glass slab behind it and the bar once pinned.
  Widget _headerSliver(BuildContext context, double height, Widget child, bool pinned) {
    final background = context.palette.background;
    if (!pinned) return SliverToBoxAdapter(child: SizedBox(height: height, child: child));
    final barInset = MediaQuery.paddingOf(context).top + NavBarMetrics.height;
    return SliverPersistentHeader(
      pinned: true,
      delegate: PinnedHeaderDelegate(height: height, color: background, child: child, barInset: barInset),
    );
  }

  /// A category's titles in the chosen layout, or its empty note.
  Widget _categoryBody(
    BuildContext context,
    WidgetRef ref,
    MediaLibraryTab? tab,
    MediaLibraryDisplay display,
    Set<int>? selection,
    List<LibraryServer> servers, {
    bool compactEmpty = false,
    bool paged = false,
  }) {
    final items = tab == null ? const <MediaLibraryItem>[] : _sortedItems(ref, mode, tab, display);
    if (items.isEmpty) {
      // iOS `EmptyCategoryNote`: a card with a tray and "Nothing in this category".
      if (compactEmpty) return const SliverToBoxAdapter(child: EmptyCategoryNote());
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 20),
          child: LibraryUnavailableView(
            icon: _statusIcon(tab?.status),
            title: context.l10n.mediaNothingHereYet,
            message: context.l10n.mediaEmptyCategoryMessage,
          ),
        ),
      );
    }
    return _grid(context, ref, items, selection, servers, display, scope: tab?.id ?? -1, page: paged ? (tab: tab!.id, from: ref.watch(mediaPageSwitchProvider(mode))) : null);
  }

  /// iOS `gridColumns(size:)`: as many columns as fit at 120 points × the grid size (× 1.3 on an iPad) or wider, 10
  /// apart, rows 14 apart; or the list layout's rows.
  Widget _grid(
    BuildContext context,
    WidgetRef ref,
    List<MediaLibraryItem> items,
    Set<int>? selection,
    List<LibraryServer> servers,
    MediaLibraryDisplay display, {
    required int scope,
    ({int tab, MediaPageSwitch? from})? page,
  }) {
    final selecting = selection != null;
    // iOS `.animation(Motion.list, value: items.map(\.id))`: titles that stay slide to their new place when the
    // sort, a filter or a removal changes the order. Keys are per category ([scope]), so a page switch never moves.
    final order = MotionSlot.orderOf([scope, for (final i in items) i.id]);
    final indexOfId = {for (var i = 0; i < items.length; i++) items[i].id: i};
    int? findSlot(Key key) => key is ValueKey<(int, int)> && key.value.$1 == scope ? indexOfId[key.value.$2] : null;
    Widget moving(MediaLibraryItem item, Widget child) =>
        MotionSlot(key: ValueKey<(int, int)>((scope, item.id)), trigger: order, child: child);
    // iOS `app.mediaTracking.badges()`: the tracker status dot, top right.
    final trackBadges = display.trackerBadge ? ref.watch(mediaTrackBadgesProvider) : const <int, MediaTrackBadge>{};
    final downloaded = display.downloadBadge ? ref.watch(mediaDownloadedIdsProvider) : const <int>{};
    void onTap(MediaLibraryItem item) {
      if (selecting) {
        HapticFeedback.selectionClick();
        ref.read(mediaSelectionProvider.notifier).toggle(item.id);
      } else {
        pushTitle(
          context,
          MediaTarget(sourceId: item.sourceId, url: item.url, title: item.title, coverUrl: item.coverUrl, kind: item.kind),
        );
      }
    }

    // iOS: a long press starts selecting (or toggles while selecting); no context menu.
    void onLongPress(MediaLibraryItem item) {
      HapticFeedback.mediumImpact();
      final notifier = ref.read(mediaSelectionProvider.notifier);
      if (selecting) {
        // iOS `toggle` plays the selection tick after the press.
        HapticFeedback.selectionClick();
        notifier.toggle(item.id);
      } else {
        notifier.begin(item.id);
      }
    }

    CoverBadgeData badgesOf(MediaLibraryItem item) => CoverBadgeData(
      unread: item.newEpisodes,
      showUnread: display.newBadge,
      downloaded: (item.groupedIds.isEmpty ? [item.id] : item.groupedIds).any(downloaded.contains),
      pinned: item.pinnedAt > 0,
    );

    // Tabs and Title only: a new category's titles push in from the side the switch went to (iOS
    // `.transition(.push(from:))`; a fade with Reduce Motion).
    Widget paged(MediaLibraryItem item, Widget child) =>
        page == null ? child : _PageSlideIn(key: ValueKey('${page.tab}/${item.id}'), from: page.from, child: child);

    if (display.layout == LibraryLayout.list) {
      // iOS Manga's list: the rows in one rounded card, 16 from the sides and 8 above the next section, hairlines
      // inset 72.
      final palette = context.palette;
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.s),
        sliver: DecoratedSliver(
          decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: const BorderRadius.all(Radius.circular(16))),
          sliver: SliverList.separated(
            itemCount: items.length,
            findItemIndexCallback: findSlot,
            addRepaintBoundaries: false,
            separatorBuilder: (context, _) => Padding(
              padding: const EdgeInsets.only(left: 72),
              child: Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.06)),
            ),
            itemBuilder: (context, i) {
              final item = items[i];
              final row = _MediaListRow(
                key: ValueKey(item.id),
                item: item,
                badges: badgesOf(item),
                trackBadge: trackBadges[item.id],
                selected: selecting ? selection.contains(item.id) : null,
                onTap: () => onTap(item),
                onLongPress: () => onLongPress(item),
              );
              // The card's rounded ends clip the first and last rows' selection tint.
              final clipped = ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? const Radius.circular(16) : Radius.zero,
                  bottom: i == items.length - 1 ? const Radius.circular(16) : Radius.zero,
                ),
                child: row,
              );
              return moving(item, paged(item, clipped));
            },
          ),
        ),
      );
    }
    final layout = display.layout;
    final pad = isPadIdiom(context);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      sliver: SliverLayoutBuilder(builder: (context, constraints) {
        const spacing = 10.0;
        final width = constraints.crossAxisExtent;
        final minimum = (AdaptiveLayout.isPadRegular(context) ? AdaptiveLayout.posterWidth : 120 * (pad ? 1.3 : 1.0)) * display.gridSize.clamp(0.5, 3.0);
        final columns = ((width + spacing) / (minimum + spacing)).floor().clamp(1, 12);
        final tile = (width - spacing * (columns - 1)) / columns;
        final scaler = MediaQuery.textScalerOf(context);
        // The poster, two reserved 16-point caption lines and the caption2 subtitle, spaced to land where the iOS
        // VStack puts them; the compact and cover-only grids are the poster alone.
        final height = layout == LibraryLayout.comfortableGrid
            ? tile * 1.5 + 4.5 + scaler.scale(12) * (16 / 12) * 2 + 5.5 + scaler.scale(11) * 1.2
            : tile * 1.5;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: spacing,
            mainAxisSpacing: 14,
            mainAxisExtent: height,
          ),
          itemCount: items.length,
          findChildIndexCallback: findSlot,
          addRepaintBoundaries: false,
          itemBuilder: (context, i) {
            final item = items[i];
            return moving(item, paged(item, _Poster(
              key: ValueKey(item.id),
              item: item,
              layout: layout,
              badges: badgesOf(item),
              trackBadge: trackBadges[item.id],
              badge: LibraryServers.badge(item.sourceId, servers),
              selected: selecting ? selection.contains(item.id) : null,
              onTap: () => onTap(item),
              onLongPress: () => onLongPress(item),
            )));
          },
        );
      }),
    );
  }

  static IconData _statusIcon(MediaStatus? status) => switch (status) {
    MediaStatus.watching => CupertinoIcons.play_circle_fill,
    MediaStatus.planToWatch => CupertinoIcons.bookmark_fill,
    MediaStatus.completed => CupertinoIcons.checkmark_circle_fill,
    MediaStatus.onHold => CupertinoIcons.pause_circle_fill,
    MediaStatus.dropped => CupertinoIcons.xmark_circle_fill,
    null => CupertinoIcons.folder,
  };
}

/// A category header, as the Manga library's (iOS `LibraryCategoryHeader`): a collapse chevron (Sections), the name
/// and a count pill, and the category's own sort as a capsule menu that also offers updating the category; a long
/// press offers the same action. In Tabs and Title only it is not collapsible: no chevron, the count always shows,
/// and [onPage] gives VoiceOver "Next category" and "Previous category". [categoryHeaderHeightOf] tall.
class MediaCategoryHeader extends StatelessWidget {
  const MediaCategoryHeader({
    super.key,
    required this.name,
    required this.count,
    required this.showCount,
    required this.collapsible,
    required this.collapsed,
    required this.sort,
    required this.ascending,
    required this.onToggle,
    required this.onSetSort,
    this.onUpdate,
    this.onPage,
  });

  final String name;
  final int count;
  final bool showCount;
  final bool collapsible;
  final bool collapsed;
  final MediaLibrarySort sort;
  final bool ascending;
  final VoidCallback onToggle;
  final ValueChanged<MediaLibrarySort> onSetSort;

  /// "Update category": refreshes the category's titles; null hides it.
  final VoidCallback? onUpdate;

  /// The one-at-a-time layouts: +1 for the next category, -1 for the previous.
  final ValueChanged<int>? onPage;

  List<MenuEntry> _actions(BuildContext context) => [
        if (onUpdate != null)
          MenuAction(label: context.l10n.mediaUpdateCategory, icon: CupertinoIcons.arrow_clockwise, symbol: 'arrow.clockwise', onTap: onUpdate!),
      ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final card = palette.card(dark: dark);
    final accent = palette.readableAccent(card);
    final title = Row(
      children: [
        if (collapsible) ...[
          SizedBox(
            width: 16,
            child: AnimatedRotation(
              turns: collapsed ? -0.25 : 0,
              duration: const Duration(milliseconds: 200),
              child: Center(child: BoldChevron(color: palette.secondaryText, size: 12, strokeWidth: 2.4)),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
        if (showCount || !collapsible) ...[
          const SizedBox(width: 8),
          LiquidGlass(
            shadow: false,
            fill: Color.alphaBlend(palette.primary.withValues(alpha: 0.25), GlassTokens.fill(dark: dark)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              child: Text('$count', style: IosType.caption.bold.tabular.copyWith(color: palette.readableAccent(palette.background))),
            ),
          ),
        ],
      ],
    );
    final actions = _actions(context);
    final row = SizedBox(
      height: categoryHeaderHeightOf(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                button: collapsible,
                label: name,
                value: collapsible
                    ? context.l10n.mediaCategoryTitleCountState(count, collapsed ? context.l10n.mediaCollapsed : context.l10n.mediaExpanded)
                    : context.l10n.mediaCategoryTitleCount(count),
                hint: !collapsible ? null : (collapsed ? context.l10n.mediaExpandsCategory : context.l10n.mediaCollapsesCategory),
                excludeSemantics: true,
                customSemanticsActions: {
                  CustomSemanticsAction(label: context.l10n.mediaUpdateCategory): ?onUpdate,
                  if (onPage != null) ...{
                    CustomSemanticsAction(label: context.l10n.mediaNextCategory): () => onPage!(1),
                    CustomSemanticsAction(label: context.l10n.mediaPreviousCategory): () => onPage!(-1),
                  },
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: collapsible ? onToggle : null,
                  child: title,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Builder(
              builder: (anchor) => Semantics(
                button: true,
                label: context.l10n.mediaSortName(name),
                value: context.l10n.mediaSortValue(sort.label, ascending ? context.l10n.mediaAscending : context.l10n.mediaDescending),
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showAnchoredMenu(
                    anchor,
                    [
                      MenuHeader(context.l10n.mediaSortBy),
                      for (final option in MediaLibrarySort.values)
                        MenuAction(
                          label: option.label,
                          icon: option == sort ? (ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down) : null,
                          onTap: () => onSetSort(option),
                        ),
                      if (actions.isNotEmpty) ...[const MenuDivider(), ...actions],
                    ],
                    alignEnd: true,
                    width: 240,
                    iconTint: palette.primary,
                  ),
                  child: LiquidGlass(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(sort.label, style: IosType.caption.semibold.copyWith(color: accent)),
                          const SizedBox(width: 4),
                          Icon(ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down, size: 12, color: accent),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (actions.isEmpty) return row;
    // A long press on the header offers the category's actions (iOS `.contextMenu { categoryActions }`).
    return YorinContextMenu(cornerRadius: 0, iconTint: palette.primary, entries: () => _actions(context), child: row);
  }
}

/// iOS `MediaSectionHeader`: a secondary symbol and the title3-bold title.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, this.icon);
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Icon(icon, size: 18, color: palette.secondaryText),
            const SizedBox(width: 8),
            Text(title, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          ],
        ),
      ),
    );
  }
}

/// Continue watching: the header, 10 points, then the 260-point cards 14 apart.
class _ContinueRow extends StatelessWidget {
  const _ContinueRow({required this.items});
  final List<MediaHistoryItem> items;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SectionHeader(context.l10n.mediaContinueWatching, CupertinoIcons.play_circle),
      const SizedBox(height: 10),
      // iOS `.scrollTargetBehavior(.viewAligned)`: the row comes to rest on a card.
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: CardSnapScrollPhysics(itemExtent: ContinueWatchingCardMetrics.of(context) + 14),
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 14),
              _ContinueCard(item: items[i]),
            ],
          ],
        ),
      ),
    ],
  );
}

/// iOS `CapsuleTabs`: (id, title, count) capsules 8 apart, subheadline semibold, the chosen one on the theme colour's
/// capsule, which slides between tabs (`matchedGeometryEffect(id: "tab")` in `.snappy(0.25)`); the count follows at
/// 70%. The chosen capsule is scrolled into view only when the row first appears (`.task { proxy.scrollTo }`).
class MediaCapsuleTabs extends StatefulWidget {
  const MediaCapsuleTabs({super.key, required this.items, required this.selected, required this.onSelect});
  final List<(String, String, int?)> items;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  State<MediaCapsuleTabs> createState() => _MediaCapsuleTabsState();
}

class _MediaCapsuleTabsState extends State<MediaCapsuleTabs> {
  final _keys = <String, GlobalKey>{};
  final _row = GlobalKey();

  /// Where the chosen tab's capsule is, in the row; null until measured.
  Rect? _capsule;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _keys[widget.selected]?.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(target, alignment: 0.5);
    });
  }

  void _measure() {
    if (!mounted) return;
    final pill = _keys[widget.selected]?.currentContext?.findRenderObject();
    final row = _row.currentContext?.findRenderObject();
    if (pill is! RenderBox || row is! RenderBox || !pill.hasSize || !row.hasSize) {
      if (_capsule != null) setState(() => _capsule = null);
      return;
    }
    final rect = pill.localToGlobal(Offset.zero, ancestor: row) & pill.size;
    if (rect != _capsule) setState(() => _capsule = rect);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final capsule = _capsule;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Stack(
        key: _row,
        children: [
          if (capsule != null)
            AnimatedPositioned.fromRect(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              rect: capsule,
              child: DecoratedBox(decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.primary)),
            ),
          Row(
            children: [
              for (var i = 0; i < widget.items.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Builder(builder: (context) {
                  final (id, title, count) = widget.items[i];
                  final selected = id == widget.selected;
                  final color = selected ? palette.onPrimary : palette.onSurface;
                  final style = IosType.subheadline.semibold.copyWith(color: color);
                  return Semantics(
                    button: true,
                    selected: selected,
                    label: count == null ? title : '$title, $count',
                    excludeSemantics: true,
                    child: GestureDetector(
                      key: _keys.putIfAbsent(id, GlobalKey.new),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        widget.onSelect(id);
                      },
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          // The chosen tab sits on the sliding capsule (drawn here until it is measured).
                          color: selected
                              ? (capsule == null ? palette.primary : const Color(0x00000000))
                              : palette.onSurface.withValues(alpha: 0.07),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(title, style: style),
                              if (count != null && count > 0) ...[
                                const SizedBox(width: 5),
                                Opacity(opacity: 0.7, child: Text('$count', style: style.tabular)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// The empty library (iOS `MediaEmptyState`): what the mode is for and where to start.
class _EmptyState extends ConsumerWidget {
  const _EmptyState({required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browse = ref.watch(mediaLibraryBrowseActionProvider);
    final anime = mode == LibraryMode.anime;
    final palette = context.palette;
    // `ContentUnavailableView` with the mode's Library symbol.
    final symbol = anime ? 'play.rectangle.on.rectangle.fill' : 'film.stack.fill';
    final fallback = anime ? CupertinoIcons.play_rectangle_fill : CupertinoIcons.film_fill;
    return LibraryUnavailableView(
      icon: fallback,
      // iOS `MediaMode.libraryTabImage`: the stacked symbols.
      iconWidget: SfSymbol(symbol, size: 42, color: palette.secondaryText, fallback: fallback),
      title: anime ? context.l10n.mediaNoAnimeYet : context.l10n.mediaNoShowsYet,
      message: anime
          ? context.l10n.mediaEmptyAnimeMessage
          : context.l10n.mediaEmptyMoviesMessage,
      actions: [
        if (anime && browse != null)
          CupertinoButton.filled(
            borderRadius: BorderRadius.circular(100),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            minimumSize: const Size(0, 34),
            onPressed: () => browse(context),
            child: Text(context.l10n.mediaBrowseSources, style: IosType.subheadline.semibold.copyWith(color: palette.onPrimary)),
          ),
      ],
    );
  }
}

/// A Continue watching card with the X in its corner; a long press opens Details and Remove (iOS `.contextMenu`).
class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.item});
  final MediaHistoryItem item;

  void _details(BuildContext context) => pushTitle(
    context,
    MediaTarget(
      sourceId: item.media.sourceId,
      url: item.media.url,
      title: item.media.title,
      coverUrl: item.media.thumbnailUrl,
      kind: item.media.kind,
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return YorinContextMenu(
      cornerRadius: 10,
      onTap: () => MediaPlayback.resume(context, ref, item),
      entries: () => [
        YorinMenuAction(label: context.l10n.mediaTabDetails, icon: CupertinoIcons.info_circle, onTap: () => _details(context)),
        YorinMenuAction(
          label: context.l10n.mediaRemoveFromContinueWatching,
          icon: CupertinoIcons.xmark_circle,
          destructive: true,
          onTap: () => removeFromContinueWatching(ref, item),
        ),
      ],
      child: Stack(
        children: [
          AdaptiveLayout.isPadRegular(context)
              ? TabletContinueCard(item: item, width: ContinueWatchingCardMetrics.tabletWidth)
              : ContinueWatchingCard(item: item),
          Positioned(
            top: 0,
            right: 0,
            child: Semantics(
              button: true,
              label: context.l10n.mediaRemoveTitleFromContinueWatching(item.media.title),
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => removeFromContinueWatching(ref, item),
                // iOS `ContinueWatchingRemoveX`: a 26-point glass circle, 6 points in, an 11-point bold X.
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: LiquidGlass(
                      shape: const CircleBorder(),
                      shadow: false,
                      edge: false,
                      fill: const Color(0x59FFFFFF),
                      child: const Center(child: Icon(CupertinoIcons.xmark, size: 12, color: Color(0xFFFFFFFF))),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// iOS `MediaPosterCell`: the poster with the new-episode count (the cover badge), the seen progress, the server
/// badge and the selection tint; the title (two lines reserved) and "5/12 watched" under it.
/// SF Pro's tracking at 12 and 11 points (iOS applies it by size; the Cupertino theme's text style carries the
/// 17-point -0.41, which would squeeze the captions and keep two-line titles on one line).
const _captionTracking = 0.0;
const _caption2Tracking = 0.07;

/// Text that wraps as iOS does: when the last line would hold a single word, the word before it moves down too
/// ("Frieren: Beyond / Journey's End", not "Frieren: Beyond Journey's / End").
class _NoWidowText extends StatelessWidget {
  const _NoWidowText(this.text, {required this.maxLines, required this.style});
  final String text;
  final int maxLines;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    var shown = text;
    final width = constraints.maxWidth;
    if (width.isFinite) {
      final effective = DefaultTextStyle.of(context).style.merge(style);
      final scaler = MediaQuery.textScalerOf(context);
      TextPainter painter(String t) => TextPainter(
        text: TextSpan(text: t, style: effective),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: maxLines,
      )..layout(maxWidth: width);
      final full = painter(text);
      final lines = full.computeLineMetrics();
      if (lines.length > 1 && !full.didExceedMaxLines) {
        final lastStart = full.getPositionForOffset(Offset(0, lines.last.baseline)).offset;
        final last = text.substring(lastStart).trim();
        final head = text.substring(0, lastStart).trimRight();
        final cut = head.lastIndexOf(' ');
        if (!last.contains(' ') && cut > 0) {
          final candidate = '${head.substring(0, cut)}\n${head.substring(cut + 1)} $last';
          final moved = painter(candidate);
          if (!moved.didExceedMaxLines && moved.computeLineMetrics().length == lines.length) shown = candidate;
          moved.dispose();
        }
      }
      full.dispose();
    }
    return Text(shown, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: style);
  });
}

class _Poster extends StatelessWidget {
  const _Poster({
    super.key,
    required this.item,
    this.layout = LibraryLayout.comfortableGrid,
    this.badges = const CoverBadgeData(),
    this.trackBadge,
    required this.badge,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final MediaLibraryItem item;

  /// Comfortable (the title and progress under the poster, the native media look), compact (the title over the
  /// poster) or cover only.
  final LibraryLayout layout;

  /// The new-episodes count or dot and the download badge, top leading.
  final CoverBadgeData badges;

  /// The tracker status dot, when it's drawn (iOS `MediaTrackBadge.isShown`).
  final MediaTrackBadge? trackBadge;
  final LibraryServerKind? badge;

  /// Null while not selecting.
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  static const _radius = 8.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final subtitle = item.seasonBadge ?? (item.total > 0 ? context.l10n.mediaSeenOfTotalWatched(item.seen, item.total) : null);
    // iOS (`MediaPosterCell`): caption lines 16 pt apart; the gaps around them are tuned to the simulator capture.
    final titleStyle = IosType.caption.semibold.copyWith(color: palette.onSurface, height: 16 / 12, letterSpacing: _captionTracking);
    return Semantics(
      button: true,
      label: [
        item.title,
        if (item.newEpisodes > 0) context.l10n.mediaNewEpisodesCount(item.newEpisodes),
        if (item.progress > 0) context.l10n.mediaPercentWatched((item.progress * 100).round()),
        if (item.pinnedAt > 0) context.l10n.libraryPinned,
        if (badge != null) context.l10n.mediaFromName(badge!.title),
        ?subtitle,
        if (selected == true) context.l10n.mediaSelected,
      ].join(', '),
      excludeSemantics: true,
      // iOS `.accessibilityAction(named: selecting ? "Toggle selection" : "Select")`.
      customSemanticsActions: {CustomSemanticsAction(label: selected == null ? context.l10n.mediaSelect : context.l10n.mediaToggleSelection): onLongPress},
      // iOS `.onTapGesture` and `.onLongPressGesture`: no press effect.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _CoverFrame(
                radius: _radius,
                child: Stack(
                  children: [
                    LibraryMediaPoster(title: item.title, coverUrl: item.coverUrl, radius: _radius),
                    if (layout == LibraryLayout.compactGrid)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: ClipRRect(
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(_radius)),
                          child: Container(
                            padding: EdgeInsets.fromLTRB(7, 24, 7, item.progress > 0 ? 12 : 6),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x00000000), Color(0x8C000000), Color(0xCC000000)],
                                stops: [0, 0.5, 1],
                              ),
                            ),
                            child: Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.caption.semibold.copyWith(
                                color: const Color(0xFFFFFFFF),
                                shadows: const [Shadow(color: Color(0x80000000), blurRadius: 2, offset: Offset(0, 1))],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!badges.isEmpty) Positioned(top: 0, left: 0, child: CoverBadges(badges)),
                    if (trackBadge case final track? when track.isShown)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: MediaTrackBadgeView(tracker: track.tracker, status: track.status, failed: track.failed),
                      ),
                    if (badge != null)
                      Positioned(right: 6, bottom: item.progress > 0 ? 14 : 6, child: _ServerBadge(kind: badge!)),
                    if (item.progress > 0)
                      Positioned(
                        left: 6,
                        right: 6,
                        bottom: 6,
                        child: MediaProgressBar(value: item.progress, tint: palette.primary, height: 3),
                      ),
                    if (selected == true)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.primary.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(_radius),
                          ),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(color: palette.onPrimary, shape: BoxShape.circle),
                                child: Icon(CupertinoIcons.checkmark_circle_fill, size: 24, color: palette.primary),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (layout == LibraryLayout.comfortableGrid) ...[
              const SizedBox(height: 4.5),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(12) * (16 / 12) * 2,
                  child: _NoWidowText(item.title, maxLines: 2, style: titleStyle),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 5.5),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption2.copyWith(color: palette.secondaryText, height: 1.2, letterSpacing: _caption2Tracking),
                  ),
                ),
              ],
              ],
            ],
          ),
      ),
    );
  }
}

/// A title as a list-layout row, as the Manga library's (`LibraryListRow`): the poster, the title, what was watched
/// with a progress bar, and the badges on the trailing side.
class _MediaListRow extends StatelessWidget {
  const _MediaListRow({
    super.key,
    required this.item,
    required this.badges,
    this.trackBadge,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final MediaLibraryItem item;
  final CoverBadgeData badges;
  final MediaTrackBadge? trackBadge;

  /// Null while not selecting.
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.card(dark: context.isDark));
    final subtitle = item.seasonBadge ?? (item.kind == MediaKind.movie ? context.l10n.mediaMovie : null);
    return Semantics(
      button: true,
      selected: selected == true,
      label: [
        item.title,
        ?subtitle,
        if (item.total > 0) context.l10n.mediaEpisodesWatchedOf(item.seen, item.total),
        if (item.newEpisodes > 0) context.l10n.mediaNewEpisodesCount(item.newEpisodes),
        if (item.pinnedAt > 0) context.l10n.libraryPinned,
      ].join(', '),
      excludeSemantics: true,
      customSemanticsActions: {CustomSemanticsAction(label: selected == null ? context.l10n.mediaSelect : context.l10n.mediaToggleSelection): onLongPress},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: ColoredBox(
          color: selected == true ? palette.primary.withValues(alpha: 0.12) : const Color(0x00000000),
          child: Stack(
            alignment: AlignmentDirectional.centerEnd,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  children: [
                    SizedBox(width: 48, child: LibraryMediaPoster(title: item.title, coverUrl: item.coverUrl, radius: 6)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                          if (subtitle != null) ...[
                            const SizedBox(height: 3),
                            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                          ],
                          if (item.total > 0) ...[
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                SizedBox(
                                  width: 90,
                                  child: ReadingProgressBar(fraction: item.progress, fill: accent, track: palette.onSurface.withValues(alpha: 0.1)),
                                ),
                                const SizedBox(width: 8),
                                Text('${item.seen}/${item.total}', style: IosType.caption2.medium.tabular.copyWith(color: palette.secondaryText)),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (trackBadge case final track? when track.isShown) ...[
                      MediaTrackBadgeView(tracker: track.tracker, status: track.status, failed: track.failed),
                      const SizedBox(width: 6),
                    ],
                    if (!badges.isEmpty) CoverBadges(badges),
                  ],
                ),
              ),
              if (selected != null) Padding(padding: const EdgeInsetsDirectional.only(end: 14), child: SelectionMark(selected: selected!)),
            ],
          ),
        ),
      ),
    );
  }
}

/// iOS `LibraryServerBadge`: the server's symbol on a 20-point rounded square of its colour.
class _ServerBadge extends StatelessWidget {
  const _ServerBadge({required this.kind});
  final LibraryServerKind kind;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (kind) {
      LibraryServerKind.jellyfin => (CupertinoIcons.rectangle_stack_fill, CupertinoColors.systemIndigo),
      LibraryServerKind.emby => (CupertinoIcons.rectangle_stack_fill, CupertinoColors.systemGreen),
      LibraryServerKind.webdav => (CupertinoIcons.folder_fill, CupertinoColors.systemTeal),
      LibraryServerKind.smb => (CupertinoIcons.desktopcomputer, CupertinoColors.systemOrange),
    };
    final tint = CupertinoDynamicColor.resolve(color, context);
    return Semantics(
      label: context.l10n.mediaFromName(kind.title),
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(tint, const Color(0xFFFFFFFF), 0.12)!, tint],
          ),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0x59FFFFFF), width: 0.5),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: Icon(icon, size: 11, color: const Color(0xFFFFFFFF)),
      ),
    );
  }
}

/// The multi-select toolbar under the grid (iOS `MediaLibraryView.selectionBar`): Categories, Watched, Unwatched and
/// Remove on the page's surface with a hairline on top, over the home indicator; the tab bar hides meanwhile.
/// The Library shows it while [mediaSelectionProvider] is set in Anime or Movies & TV.
class MediaSelectionBar extends ConsumerWidget {
  const MediaSelectionBar({super.key, required this.mode});
  final LibraryMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final selection = ref.watch(mediaSelectionProvider) ?? const <int>{};
    final data = ref.watch(mediaLibraryDataProvider(mode));
    final actions = ref.read(mediaLibraryActionsProvider);
    final notifier = ref.read(mediaSelectionProvider.notifier);
    final red = CupertinoColors.systemRed.resolveFrom(context);
    final picked = [for (final i in data.items) if (selection.contains(i.id)) i];
    final allPinned = PinAction.allPinned([for (final i in picked) i.pinnedAt]);
    Widget button(String title, IconData icon, VoidCallback onTap, {bool destructive = false}) {
      final color = destructive ? red : palette.onSurface;
      return Expanded(
        child: Semantics(
          button: true,
          label: title,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 21, color: color),
                  const SizedBox(height: 4),
                  Text(title, style: IosType.caption2.medium.copyWith(color: color)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return NativeTabBarCover(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.onSurface.withValues(alpha: 0.1), width: 0.5)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Row(
              children: [
                button(allPinned ? context.l10n.libraryUnpin : context.l10n.browsePin, PinAction.icon(allPinned: allPinned), () {
                  actions.setPinned([for (final i in picked) ...i.pinIds], !allPinned);
                  HapticFeedback.successNotification();
                  notifier.end();
                }),
                button(context.l10n.mediaCategories, CupertinoIcons.folder, () {
                  showMediaCategoriesSheet(context, picked, section: mediaSectionOf(mode), onApplied: notifier.end);
                }),
                button(context.l10n.mediaWatched, CupertinoIcons.checkmark_circle, () {
                  actions.setAllSeen(selection, seen: true);
                  HapticFeedback.successNotification();
                  notifier.end();
                }),
                button(context.l10n.mediaUnwatched, CupertinoIcons.circle, () {
                  actions.setAllSeen(selection, seen: false);
                  HapticFeedback.successNotification();
                  notifier.end();
                }),
                // iOS removes at once (the progress stays), without asking.
                button(context.l10n.commonRemove, CupertinoIcons.trash, () {
                  actions.remove(selection);
                  HapticFeedback.successNotification();
                  notifier.end();
                }, destructive: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS `MediaPoster`: the cover, or, without one, a gradient picked from the title (`MediaPlaceholder`, with its faint
/// play glyph) and the title in bold white along the bottom.
class LibraryMediaPoster extends StatelessWidget {
  const LibraryMediaPoster({super.key, required this.title, required this.coverUrl, this.radius = 8});
  final String title;
  final String? coverUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = coverUrl;
    if (url != null && url.isNotEmpty) {
      return AspectRatio(
        aspectRatio: coverAspectRatio,
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: MediaImage(url: url, seed: title)),
      );
    }
    return AspectRatio(
      aspectRatio: coverAspectRatio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaTitlePlaceholder(seed: title),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: _NoWidowText(
                  title,
                  maxLines: 3,
                  style: IosType.caption.bold.copyWith(color: const Color(0xE6FFFFFF), letterSpacing: _captionTracking),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `MediaPlaceholder`: an FNV-1a hash of the title picks the hue (the same hue as on the iPhone), a gradient
/// from it at 55% saturation and brightness to the next hue darker, and a faint play glyph.
class MediaTitlePlaceholder extends StatelessWidget {
  const MediaTitlePlaceholder({super.key, required this.seed, this.icon = CupertinoIcons.play_fill});
  final String seed;
  final IconData? icon;

  /// The hue (0...1) iOS derives from [seed]: 64-bit FNV-1a, then `% 10007`.
  static double hueOf(String seed) {
    var mixed = BigInt.from(1469598103);
    final prime = BigInt.parse('1099511628211');
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final rune in seed.runes) {
      mixed = ((mixed ^ BigInt.from(rune)) * prime) & mask;
    }
    return (mixed % BigInt.from(10007)).toInt() / 10007;
  }

  @override
  Widget build(BuildContext context) {
    final hue = hueOf(seed);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSVColor.fromAHSV(1, hue * 360, 0.55, 0.55).toColor(),
            HSVColor.fromAHSV(1, ((hue + 0.08) % 1) * 360, 0.7, 0.3).toColor(),
          ],
        ),
      ),
      child: icon == null ? null : Center(child: Icon(icon, size: 22, color: const Color(0x59FFFFFF))),
    );
  }
}

/// iOS `coverFrame`: a hairline edge and a soft drop shadow, stronger in dark mode.
class _CoverFrame extends StatelessWidget {
  const _CoverFrame({required this.radius, required this.child});
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: shape,
        border: Border.all(color: context.palette.onSurface.withValues(alpha: dark ? 0.12 : 0.08), width: 0.5),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: dark ? 0.4 : 0.14), blurRadius: 8, offset: const Offset(0, 2))],
        ),
        child: child,
      ),
    );
  }
}

/// iOS `ContinueWatchingStore.remove`: the toggle haptic, the card hides, and the app's toast offers Undo.
void removeFromContinueWatching(WidgetRef ref, MediaHistoryItem item) {
  final id = item.media.id;
  if (id == null) return;
  HapticFeedback.lightImpact();
  final actions = ref.read(mediaLibraryActionsProvider);
  actions.hideContinue(item);
  ref.read(mediaTrackingManagerProvider)?.toasts.show(
    currentL10n().mediaRemovedFromContinueWatching(item.media.title),
    style: MediaTrackToastStyle.success,
    actionTitle: currentL10n().mediaUndo,
    action: () async => actions.undoHide(id),
  );
}

/// The Continue watching card's width (iOS `ContinueWatchingCard`, 260 points).
abstract final class ContinueWatchingCardMetrics {
  static const width = 260.0;

  /// The tablet's wide 16:9 card.
  static const tabletWidth = 300.0;

  static double of(BuildContext context) => AdaptiveLayout.isPadRegular(context) ? tabletWidth : width;
}

/// SwiftUI's `.scrollTargetBehavior(.viewAligned)` for a row of equal cards [itemExtent] apart (card plus spacing):
/// a fling or drag comes to rest with a card at the row's leading edge.
class CardSnapScrollPhysics extends ScrollPhysics {
  const CardSnapScrollPhysics({required this.itemExtent, super.parent});
  final double itemExtent;

  @override
  CardSnapScrollPhysics applyTo(ScrollPhysics? ancestor) => CardSnapScrollPhysics(itemExtent: itemExtent, parent: buildParent(ancestor));

  /// Where a scroll released at [pixels] comes to rest when it would coast to [projected]: the card nearest that,
  /// at least one card on in the direction of a fling ([velocity] beyond [tolerance]).
  static double target(double pixels, double projected, double velocity, double itemExtent, double min, double max, {double tolerance = 50}) {
    var page = (projected / itemExtent).roundToDouble();
    final from = pixels / itemExtent;
    if (velocity > tolerance && page <= from) page = from.floorToDouble() + 1;
    if (velocity < -tolerance && page >= from) page = from.ceilToDouble() - 1;
    return (page * itemExtent).clamp(min, max);
  }

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) || (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final coast = super.createBallisticSimulation(position, velocity);
    final projected = coast == null ? position.pixels : coast.x(10);
    final to = target(position.pixels, projected, velocity, itemExtent, position.minScrollExtent, position.maxScrollExtent, tolerance: tolerance.velocity);
    if ((to - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(spring, position.pixels, to, velocity, tolerance: tolerance);
  }

  @override
  bool get allowImplicitScrolling => false;
}

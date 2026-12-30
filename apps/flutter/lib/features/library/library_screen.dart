import 'dart:async';

import '../update_errors/update_errors_screen.dart' show UpdateErrorsBanner;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design/adaptive_layout.dart';
import '../../app/routes.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart' show CategoryRecord;
import '../details/details_sheets.dart' show showCategoryPicker;
import '../../data/db/repositories/manga_repository.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../data/db/repositories/track_repository.dart' show LibraryTrack;
import '../habits/habit_open.dart' show openChapter;
import '../habits/habit_plan.dart' show nextUnreadChapter;
import '../habits/personal_store.dart' show personalProvider;
import '../recents/recents_logic.dart' show visibleChapters;
import '../settings/library_sections.dart' show LibrarySection, librarySectionsProvider;
import '../../l10n/l10n.dart';
import 'library_shelves.dart';
import 'surprise_me.dart' show SurpriseMeScreen;
import '../media_library/media_library_state.dart'
    show mediaSelectionProvider, mediaLibraryFiltersProvider, mediaFilterBarOpenProvider, mediaLibraryDataProvider, mediaLibraryDisplayProvider;
import '../media_library/media_library_view.dart' show MediaLibraryPaging, MediaSelectionBar;
import '../sources/migration_screens.dart' show BatchMigrationScreen;
import 'anchored_menu.dart' show MenuAction, showAnchoredMenu;
import 'library_cells.dart';
import 'library_downloads.dart';
import 'library_chrome.dart';
import 'library_headers.dart';
import 'library_hooks.dart';
import 'library_logic.dart';
import 'library_modes.dart';
import 'library_options_sheet.dart';
import 'library_pinning.dart';
import 'library_providers.dart';
import 'library_settings.dart';
import 'library_update_menu.dart';
import 'search_drawer.dart';
import '../settings/smart_categories.dart' show SmartCategory, smartCategoryStoreProvider;
import '../settings/smart_categories_screen.dart' show SmartCategoryEditor;
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/glass.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart' show NativeTabBarCover;
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/motion_slot.dart';
import '../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../design/widgets/yorin_page_route.dart';

/// The Library tab (iOS `LibraryView`): the mode switch and a glass capsule of buttons over a search field, the
/// summary, Continue reading, and the categories as collapsible sections of covers, with filters, sorting,
/// display options, selection and batch actions. Other modes show their own body under the same bar.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.categoryId});

  /// Shows only this category, without the overview and tabs (a sidebar's category rows).
  final int? categoryId;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  bool _scrolled = false;

  /// Whether the Anime / Movies & TV large title has scrolled under the bar, so the bar shows it inline (iOS
  /// `.navigationTitle` with the large display mode).
  bool _titleInline = false;

  /// The toolbar row under the status bar (iOS 26: 44-point glass groups on a 54-point bar).
  static const _barHeight = NavBarMetrics.height;

  /// The tablet toolbar (title with subtitle, buttons and the search field) is taller than the phone's bar.
  static const _tabletBarHeight = 84.0;
  double _barHeightOf(BuildContext context) => AdaptiveLayout.isPadRegular(context) ? _tabletBarHeight : _barHeight;

  @override
  void initState() {
    super.initState();
    _pageSlide.addStatusListener((status) {
      if (status == AnimationStatus.completed && _leavingGroup != null && mounted) setState(() => _leavingGroup = null);
    });
    _scroll.addListener(() {
      final now = _scroll.hasClients && _scroll.offset > 4;
      if (now != _scrolled) setState(() => _scrolled = now);
      final inline = _scroll.hasClients && _scroll.offset > 44;
      if (inline != _titleInline) setState(() => _titleInline = inline);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_appeared && widget.categoryId == null) {
      _appeared = true;
      // iOS `.task { Social.features?.libraryDidAppear(navigate:) }`.
      final appear = ref.read(libraryDidAppearProvider);
      if (appear != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? appear(context) : null);
    }
  }

  bool _appeared = false;

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _pageSlide.dispose();
    super.dispose();
  }

  void _open(LibraryManga item) {
    context.push(Routes.manga(item.manga.source), extra: item.manga.sourceManga);
  }

  void _tap(LibraryManga item, bool selecting) {
    if (selecting) {
      // iOS: no haptic on a selection toggle.
      ref.read(librarySelectionProvider.notifier).toggle(item.id);
    } else {
      _open(item);
    }
  }

  /// A cover's context menu (iOS `LibraryView.contextMenu`): Select, Update, the binge queue, Remove.
  List<YorinMenuEntry> _itemMenu(LibraryManga item) {
    final hooks = ref.read(libraryHooksProvider);
    return [
      YorinMenuAction(
        label: PinAction.title(context.l10n, allPinned: item.pinnedAt > 0),
        icon: PinAction.icon(allPinned: item.pinnedAt > 0),
        symbol: PinAction.symbol(allPinned: item.pinnedAt > 0),
        onTap: () => _setPinned([item.id], item.pinnedAt <= 0),
      ),
      YorinMenuAction(label: context.l10n.detailsSelect, icon: CupertinoIcons.check_mark_circled, symbol: 'checkmark.circle', onTap: () => ref.read(librarySelectionProvider.notifier).begin(item.id)),
      YorinMenuAction(label: context.l10n.libraryUpdate, icon: CupertinoIcons.arrow_clockwise, symbol: 'arrow.clockwise', onTap: () => hooks.updateManga?.call(item)),
      bingeQueueMenuAction(ref, item.manga, context.l10n),
      YorinMenuAction(
        label: context.l10n.detailsRemoveFromLibrary,
        icon: CupertinoIcons.heart_slash,
        symbol: 'heart.slash',
        destructive: true,
        onTap: () => _removeFromLibrary([item.id]),
      ),
    ];
  }

  /// iOS `setPinned`: a success haptic, then the series are pinned (or unpinned) at the sync clock's time.
  void _setPinned(Iterable<int> ids, bool pinned) {
    HapticFeedback.successNotification();
    ref.read(libraryActionsProvider).setPinned(ids, pinned);
  }

  /// iOS `removeFromLibrary`: a success haptic, then the series leave the library.
  void _removeFromLibrary(Iterable<int> ids) {
    HapticFeedback.successNotification();
    ref.read(libraryActionsProvider).remove(ids);
  }

  /// Which way the last category switch went, for the page's slide (iOS `pageForward`).
  bool _pageForward = true;
  late final _pageSlide = AnimationController(vsync: this, duration: const Duration(milliseconds: 320), value: 1);

  /// The groups shown last build, so a selected category that disappears hands over to its neighbour.
  List<int> _lastGroupIds = const [];

  /// The pinned page header's box, so only a drag on the page below it switches category.
  final _pageHeaderKey = GlobalKey();
  Offset? _dragStart;
  Offset? _dragLast;

  /// The page sliding out while the chosen one slides in (iOS `.transition(.push(from:))` moves both).
  LibraryGroup? _leavingGroup;

  void _selectCategory(int id, List<int> ids) {
    final from = selectedCategory(ref.read(singleCategoryProvider), ids);
    _leavingGroup = from == null || from == id ? null : ref.read(libraryGroupsProvider).where((g) => g.id == from).firstOrNull;
    final fromIndex = from == null ? 0 : ids.indexOf(from);
    _pageForward = ids.indexOf(id) >= fromIndex;
    HapticFeedback.selectionClick();
    ref.read(singleCategoryProvider.notifier).select(id);
    if (id != from) _pageSlide.forward(from: 0);
  }

  /// A selected category that disappears (hidden, deleted, Default covered by smart categories) hands over to its
  /// neighbour (iOS `.onChange(of: groupIDs)`). Returns the selected category for this build.
  int? _handOver(List<int> ids) {
    final previous = _lastGroupIds;
    _lastGroupIds = ids;
    final chosen = ref.read(singleCategoryProvider);
    final selected = selectedCategory(chosen, ids, previous: previous);
    if (chosen != null && selected != chosen && !ids.contains(chosen)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(singleCategoryProvider) == chosen) ref.read(singleCategoryProvider.notifier).select(selected);
      });
    }
    return selected;
  }

  int? _selectedTab;

  /// iOS `page(_:)`'s drag: on the page content only, at least 60 points sideways and mostly sideways.
  void _pageDragEnd(List<int> ids) {
    final step = _pageDragStep();
    if (step == null) return;
    final current = selectedCategory(ref.read(singleCategoryProvider), ids);
    if (current == null) return;
    final next = neighborCategory(current, ids, step);
    if (next != null) _selectCategory(next, ids);
  }

  /// The finished drag as a step to the next (+1) or previous (-1) category, or null when it was too short or not
  /// sideways enough.
  int? _pageDragStep() {
    final start = _dragStart;
    final last = _dragLast;
    _dragStart = null;
    _dragLast = null;
    if (start == null || last == null) return null;
    final dx = last.dx - start.dx;
    final dy = last.dy - start.dy;
    if (dx.abs() <= 60 || dx.abs() <= dy.abs() * 1.5) return null;
    return dx < 0 ? 1 : -1;
  }

  /// Whether [global] is on the page content, below the (pinned) category header.
  bool _onPage(Offset global) {
    final box = _pageHeaderKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    return global.dy > bottom;
  }

  Future<void> _refresh() async {
    HapticFeedback.mediumImpact();
    await ref.read(libraryHooksProvider).updateLibrary?.call();
  }

  /// iOS `CategoryPicker(confirmTitle: "Move")`: the categories with check marks and "New category"; Move sets the
  /// selected series' categories (none = Default).
  Future<void> _move(Set<int> ids) async {
    final repo = ref.read(categoryRepositoryProvider);
    final categories = ref.read(categoriesProvider).value ?? const <CategoryRecord>[];
    final chosen = await showCategoryPicker(
      context,
      categories: categories,
      chosen: const {},
      confirm: context.l10n.libraryMove,
      // A name already in use (ignoring case, as J2K) checks that category instead.
      create: (name) =>
          categories.where((c) => c.name.toLowerCase() == name.trim().toLowerCase()).firstOrNull ?? repo.create(name.trim()),
    );
    if (chosen == null || !mounted) return;
    ref.read(libraryActionsProvider).move(ids, chosen.toList());
    ref.read(librarySelectionProvider.notifier).end();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    // The search resets with the mode (iOS rebuilds the Library per mode); the field follows.
    ref.listen(libraryQueryProvider, (_, next) {
      if (_search.text != next) _search.text = next;
    });
    final modeState = ref.watch(modeProvider);
    final mode = modeState.mode;
    final settings = ref.watch(librarySettingsProvider);
    final safeTop = MediaQuery.paddingOf(context).top;
    final selection = ref.watch(librarySelectionProvider);
    final progress = ref.watch(libraryUpdateProgressProvider);
    final isManga = mode == LibraryMode.manga;
    final pad = AdaptiveLayout.isPadRegular(context);
    // Anime and Movies & TV select with their own bottom toolbar and "N selected" as the title (iOS).
    final mediaSelection = mode == LibraryMode.anime || mode == LibraryMode.moviesTV ? ref.watch(mediaSelectionProvider) : null;

    // iOS `hidingCategories: categoryID == nil`: a category opened from the sidebar shows even when hidden.
    final groups = ref.watch(widget.categoryId == null ? libraryGroupsProvider : libraryGroupsUnhiddenProvider);
    final paged = isManga && widget.categoryId == null && settings.categoryLayout != CategoryLayout.sections && groups.length > 1;
    final ids = [for (final g in groups) g.id];
    _selectedTab = _handOver(ids);
    final canRefresh = isManga ? null : ref.watch(libraryModeCanRefreshProvider)[mode];
    final modeRefresh = isManga || (canRefresh != null && !canRefresh(ref)) ? null : ref.watch(libraryModeRefreshProvider)[mode];

    final slivers = <Widget>[
      if (isManga) CupertinoSliverRefreshControl(onRefresh: _refresh),
      // iOS `.refreshable` on the media and Books libraries.
      if (modeRefresh != null) CupertinoSliverRefreshControl(onRefresh: () => modeRefresh(ref)),
      if (!isManga && !pad)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.xs, Spacing.l, Spacing.s),
            child: Text(
              mediaSelection != null ? context.l10n.detailsSelectedCount(mediaSelection.length) : mode.libraryTitleIn(context.l10n),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosType.largeTitle.copyWith(color: palette.onSurface),
            ),
          ),
        ),
      ...(isManga ? _mangaSlivers(groups, paged, ids) : _modeSlivers(mode)),
      // iOS: 16 points under the last row, above the tab bar (or the selection toolbar, or the update banner).
      SliverPadding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 16 + (selection.active && isManga ? 60 : 0) + (mediaSelection != null ? 64 : 0) + (progress != null && isManga ? 90 : 0),
        ),
      ),
    ];

    // The list starts under the bar, so category headers pin below it; it does not clip, so the content still
    // scrolls on under the bar's buttons and the scroll-edge effect, as on iOS.
    Widget scroll = CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      clipBehavior: Clip.none,
      slivers: slivers,
    );
    if (!isManga && MediaLibraryPaging.pages(ref, mode)) {
      // Anime and Movies & TV mirror Manga's paging in Tabs and Title only.
      scroll = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (d) {
          _dragStart = MediaLibraryPaging.onPage(mode, d.globalPosition) ? d.globalPosition : null;
          _dragLast = _dragStart;
        },
        onHorizontalDragUpdate: (d) {
          if (_dragStart != null) _dragLast = d.globalPosition;
        },
        onHorizontalDragEnd: (_) {
          final step = _pageDragStep();
          if (step != null) MediaLibraryPaging.step(ref, mode, step);
        },
        onHorizontalDragCancel: () => _dragStart = null,
        child: scroll,
      );
    } else if (paged) {
      // iOS: a drag on the page content (below the category header) switches category.
      scroll = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (d) {
          _dragStart = _onPage(d.globalPosition) ? d.globalPosition : null;
          _dragLast = _dragStart;
        },
        onHorizontalDragUpdate: (d) {
          if (_dragStart != null) _dragLast = d.globalPosition;
        },
        onHorizontalDragEnd: (_) => _pageDragEnd(ids),
        onHorizontalDragCancel: () => _dragStart = null,
        child: scroll,
      );
    }

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: Stack(
        children: [
          Positioned.fill(top: safeTop + _barHeightOf(context), child: scroll),
          Positioned(top: 0, left: 0, right: 0, child: _topBar(context, safeTop, isManga, selection)),
          if (selection.active && isManga) Positioned(left: 0, right: 0, bottom: 0, child: _selectionBar(context, selection)),
          if (mediaSelection != null) Positioned(left: 0, right: 0, bottom: 0, child: MediaSelectionBar(mode: mode)),
          // iOS `safeAreaInset(.bottom)` with 6 points under it (and its own 6): 12 points above the tab bar, or above
          // the bottom toolbar while selecting.
          if (progress != null && isManga)
            Positioned(
              left: 0,
              right: 0,
              bottom: 6 + (selection.active ? _selectionBarTop(context) : MediaQuery.paddingOf(context).bottom),
              child: LibraryUpdateBanner(progress: progress, onCancel: ref.read(libraryHooksProvider).cancelUpdate),
            ),
          // The "N couldn't update · View" banner after an update with failures (iOS `updateErrorsBanner`).
          if (progress == null && !selection.active && mediaSelection == null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 6 + MediaQuery.paddingOf(context).bottom,
              child: const UpdateErrorsBanner(),
            ),
          if (!isManga && mediaSelection == null)
            if (ref.watch(libraryModeBottomProvider)[mode] case final bottom?)
              Positioned(left: 0, right: 0, bottom: 8 + MediaQuery.paddingOf(context).bottom, child: bottom(context)),
        ],
      ),
    );
  }

  // MARK: Bar

  /// A toolbar group on glass, as iOS 26 groups the bar's items: buttons 13 points apart, 2 points from the glass
  /// edge (a lone button is a 44-point circle); a leading [lead] (the mode chip) brings its own padding.
  /// Measured from `design-reference/ios/library-manga`.
  Widget _glassGroup({Widget? lead, List<Widget> buttons = const []}) {
    final count = buttons.length + (lead == null ? 0 : 1);
    final children = <Widget>[?lead];
    for (final b in buttons) {
      if (children.isNotEmpty) children.add(const SizedBox(width: 13));
      children.add(b);
    }
    final pad = count > 1 ? 2.0 : 0.0;
    return GlassCapsule(
      padding: EdgeInsets.only(left: lead == null ? pad : 0, right: buttons.isEmpty ? 0 : pad),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  /// A text button on its own glass capsule (iOS 26 "Done", "Select all").
  Widget _glassText(String label, VoidCallback onPressed, {bool bold = false}) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: GlassCapsule(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Center(
            child: Text(label, style: (bold ? IosType.body.semibold : IosType.body).copyWith(color: palette.readableAccent(palette.card(dark: context.isDark)))),
          ),
        ),
      ),
    );
  }

  /// A text button inside a glass group (iOS 26 "Done" beside the mode chip): measured from
  /// `design-reference/ios-sim/lib-select-light`, 10 points before the title and 9 after it.
  Widget _barText(String label, VoidCallback onPressed) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 9, 0),
          child: Center(
            child: Text(label, style: IosType.body.copyWith(color: palette.readableAccent(palette.card(dark: context.isDark)))),
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context, double safeTop, bool isManga, LibrarySelection selection) {
    final palette = context.palette;
    final modeState = ref.watch(modeProvider);
    final settings = ref.watch(librarySettingsProvider);
    final hooks = ref.watch(libraryHooksProvider);
    final active = settings.filters.activeCount;
    final filtersOpen = ref.watch(libraryFilterBarOpenProvider);
    final ids = {for (final i in ref.watch(libraryProvider).value ?? const <LibraryManga>[]) i.id};
    if (AdaptiveLayout.isPadRegular(context) && !(selection.active && isManga)) return _tabletBar(context, safeTop, isManga);
    Widget content;
    if (selection.active && isManga) {
      // iOS: "Done" leading after the mode chip in one glass group, "Select all" / "Deselect all" trailing; no
      // title.
      // iOS `selection == all`: every library series, and nothing else.
      final all = ids.isNotEmpty && selection.ids.length == ids.length && selection.ids.containsAll(ids);
      final chip = modeState.switchable;
      content = Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (chip)
            // Scales down rather than overflowing on a narrow screen or with large text.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _glassGroup(lead: const ModeChip(), buttons: [_barText(context.l10n.commonDone, ref.read(librarySelectionProvider.notifier).end)]),
              ),
            )
          else
            _glassText(context.l10n.commonDone, ref.read(librarySelectionProvider.notifier).end),
          const SizedBox(width: 8),
          if (defaultTargetPlatform == TargetPlatform.android)
            // Android also has "Select inverse" next to "Select all".
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    _glassText(context.l10n.librarySelectInverse, () => ref.read(librarySelectionProvider.notifier).invert(ids)),
                    _glassText(all ? context.l10n.libraryDeselectAll : context.l10n.librarySelectAll, () => ref.read(librarySelectionProvider.notifier).setAll(all ? {} : ids)),
                  ],
                ),
              ),
            )
          else
            _glassText(all ? context.l10n.libraryDeselectAll : context.l10n.librarySelectAll, () => ref.read(librarySelectionProvider.notifier).setAll(all ? {} : ids)),
        ],
      );
    } else {
      final modeActions = ref.watch(libraryModeActionsProvider)[modeState.mode];
      final chip = modeState.switchable;
      final openDownloads = hooks.openDownloads;
      // Anime and Movies & TV have the Manga library's filter bar too, with its toggle in the same place.
      final mode = modeState.mode;
      // iOS media shows its bar buttons only once the library has titles.
      final mediaFilters = (mode == LibraryMode.anime || mode == LibraryMode.moviesTV) &&
          ref.watch(mediaSelectionProvider) == null &&
          ref.watch(mediaLibraryDataProvider(mode)).items.isNotEmpty;
      final mediaActive = mediaFilters ? ref.watch(mediaLibraryFiltersProvider(mode)).activeCount : 0;
      final mediaOpen = mediaFilters && ref.watch(mediaFilterBarOpenProvider(mode));
      content = Row(
        children: [
          if (chip || isManga || mediaFilters)
            _glassGroup(
              lead: chip ? const ModeChip() : null,
              buttons: [
                if (isManga)
                  BarIconButton(
                    icon: active > 0 || filtersOpen ? CupertinoIcons.line_horizontal_3_decrease_circle_fill : CupertinoIcons.line_horizontal_3_decrease_circle,
                    label: filtersOpen ? context.l10n.libraryHideFilters : context.l10n.libraryShowFilters,
                    badge: active,
                    onPressed: ref.read(libraryFilterBarOpenProvider.notifier).toggle,
                  )
                else if (mediaFilters)
                  BarIconButton(
                    icon: mediaActive > 0 || mediaOpen ? CupertinoIcons.line_horizontal_3_decrease_circle_fill : CupertinoIcons.line_horizontal_3_decrease_circle,
                    label: mediaOpen ? context.l10n.libraryHideFilters : context.l10n.libraryShowFilters,
                    badge: mediaActive,
                    onPressed: ref.read(mediaFilterBarOpenProvider(mode).notifier).toggle,
                  ),
              ],
            ),
          const Spacer(),
          if (isManga)
            _glassGroup(buttons: [
              ...?ref.watch(libraryBarButtonsProvider)?.call(context, ref),
              // iOS: a pulsing Downloads button only while chapters are queued.
              if (openDownloads != null) _PulsingDownloadsButton(onPressed: openDownloads),
              const LibraryUpdateMenuButton(),
              BarIconButton(icon: CupertinoIcons.slider_horizontal_3, label: context.l10n.libraryOptionsButton, onPressed: () => showLibraryOptions(context)),
            ])
          else if (modeActions != null)
            Builder(builder: (context) {
              final buttons = modeActions(context, ref);
              return buttons.isEmpty ? const SizedBox.shrink() : _glassGroup(buttons: buttons);
            }),
        ],
      );
    }
    // Anime and Movies & TV: the large title moves into the bar, centred, once it has scrolled away.
    final mediaSelection = !isManga ? ref.watch(mediaSelectionProvider) : null;
    final inlineTitle = !isManga && !selection.active
        ? (mediaSelection != null ? context.l10n.detailsSelectedCount(mediaSelection.length) : modeState.mode.libraryTitleIn(context.l10n))
        : null;
    final barRow = Padding(
      padding: EdgeInsets.fromLTRB(Spacing.l, safeTop, Spacing.l, NavBarMetrics.height - NavBarMetrics.button),
      child: SizedBox(
        height: NavBarMetrics.button,
        child: inlineTitle == null
            ? content
            : Stack(alignment: Alignment.center, children: [
                IgnorePointer(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: _titleInline ? 1 : 0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 110),
                      child: Text(
                        inlineTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.headline.copyWith(color: palette.onSurface),
                      ),
                    ),
                  ),
                ),
                content,
              ]),
      ),
    );
    // The bar's glass pieces sit side by side over the same backdrop: one shared read of it ([GlassGroup]).
    final bar = GlassGroup(child: barRow);
    // iOS `backedTopBar(sticks:)`: with category headers that stick (the default) the manga library returns the view
    // unchanged, so nothing at all is drawn behind the bar: it stays clear over the covers, and a pinned header's
    // glass slab rises behind the bar and the header as one piece (the only glass there). With "Scroll away" the bar
    // gets the hard scroll-edge effect. Anime, Movies & TV and Books set no style, so they keep the soft default.
    // The maintainer wants Anime and Movies & TV to mirror Manga here, with their own "Category header" setting.
    final media = modeState.mode == LibraryMode.anime || modeState.mode == LibraryMode.moviesTV;
    final sticks = isManga ? settings.stickyHeaders : media && ref.watch(mediaLibraryDisplayProvider).stickyHeaders;
    final hard = (isManga || media) && !sticks;
    final clear = (isManga || media) && sticks;
    if (clear) return bar;
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: hard
              ? LibraryScrollEdge(visible: _scrolled, height: safeTop + _barHeight, color: palette.background)
              : ScrollEdgeEffect(visible: _scrolled, height: safeTop + _barHeight, color: palette.background),
        ),
        bar,
      ],
    );
  }

  /// The tablet toolbar (the approved redesign): the title with its subtitle on the left; filter, sort, refresh and the
  /// search field on the right, on the page's own background.
  Widget _tabletBar(BuildContext context, double safeTop, bool isManga) {
    final palette = context.palette;
    final l10n = context.l10n;
    final modeState = ref.watch(modeProvider);
    final mode = modeState.mode;
    final settings = ref.watch(librarySettingsProvider);
    final mediaSelection = !isManga ? ref.watch(mediaSelectionProvider) : null;
    final count = isManga
        ? (ref.watch(libraryProvider).value ?? const <LibraryManga>[]).length
        : mode.isMedia
            ? ref.watch(mediaLibraryDataProvider(mode)).items.length
            : null;
    final subtitle = [mode.label(l10n), if (count != null) l10n.mediaTitleCount(count)].join(' · ');
    final active = isManga
        ? settings.filters.activeCount
        : mode.isMedia
            ? ref.watch(mediaLibraryFiltersProvider(mode)).activeCount
            : 0;
    final filtersOpen = isManga ? ref.watch(libraryFilterBarOpenProvider) : mode.isMedia && ref.watch(mediaFilterBarOpenProvider(mode));
    final canRefresh = isManga ? null : ref.watch(libraryModeCanRefreshProvider)[mode];
    final modeRefresh = isManga || (canRefresh != null && !canRefresh(ref)) ? null : ref.watch(libraryModeRefreshProvider)[mode];
    final modeActions = isManga ? null : ref.watch(libraryModeActionsProvider)[mode];

    Widget circle(Widget child) => DecoratedBox(
          decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
          child: child,
        );
    final buttons = <Widget>[
      if (isManga || mode.isMedia)
        circle(BarIconButton(
          icon: active > 0 || filtersOpen ? CupertinoIcons.line_horizontal_3_decrease_circle_fill : CupertinoIcons.line_horizontal_3_decrease,
          label: filtersOpen ? l10n.libraryHideFilters : l10n.libraryShowFilters,
          badge: active,
          size: 20,
          onPressed: isManga ? ref.read(libraryFilterBarOpenProvider.notifier).toggle : ref.read(mediaFilterBarOpenProvider(mode).notifier).toggle,
        )),
      if (isManga)
        circle(BarIconButton(icon: CupertinoIcons.arrow_up_arrow_down, label: l10n.libraryOptionsButton, size: 20, onPressed: () => showLibraryOptions(context))),
      if (isManga || modeRefresh != null)
        circle(BarIconButton(
          icon: CupertinoIcons.arrow_2_circlepath,
          label: l10n.libraryUpdateLibrary,
          size: 20,
          onPressed: isManga ? _refresh : () => modeRefresh!(ref),
        )),
      if (modeActions != null) ...[for (final b in modeActions(context, ref)) circle(b)],
    ];
    return Container(
      height: safeTop + _tabletBarHeight,
      color: palette.background,
      padding: EdgeInsets.fromLTRB(Spacing.xl, safeTop + 6, Spacing.xl, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mediaSelection != null ? l10n.detailsSelectedCount(mediaSelection.length) : (isManga || mode == LibraryMode.novels ? l10n.libraryTitle : mode.libraryTitleIn(l10n)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.largeTitle.copyWith(color: palette.onSurface, height: 1.1),
                ),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          for (final b in buttons) ...[b, const SizedBox(width: 8)],
          SizedBox(
            width: 260,
            height: 40,
            child: CupertinoSearchTextField(
              controller: _search,
              placeholder: l10n.librarySearchPlaceholder,
              autocorrect: false,
              style: IosType.body.copyWith(color: palette.onSurface),
              placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
              itemColor: palette.onSurface,
              decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(20)),
              onChanged: ref.read(libraryQueryProvider.notifier).set,
              onSubmitted: ref.read(libraryQueryProvider.notifier).set,
            ),
          ),
        ],
      ),
    );
  }

  /// How far the selection toolbar's top sits above the screen's bottom (its 48-point capsule over the inset).
  static double _selectionBarTop(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return (bottom > 0 ? bottom - 6 : 8) + 48;
  }

  Widget _selectionBar(BuildContext context, LibrarySelection selection) {
    final actions = ref.read(libraryActionsProvider);
    final empty = selection.ids.isEmpty;
    final hasCategories = (ref.watch(categoriesProvider).value ?? const []).isNotEmpty;
    final allPinned = PinAction.allPinned([
      for (final item in ref.watch(libraryProvider).value ?? const <LibraryManga>[])
        if (selection.ids.contains(item.id)) item.pinnedAt,
    ]);
    final accent = context.palette.readableAccent(context.palette.card(dark: context.isDark));
    // iOS: the bottom toolbar (Move, Mark read, Mark unread, Remove as symbols on one glass capsule, centred where
    // the tab bar was) while the tab bar is hidden. Every symbol takes the bar's tint, Remove too (a toolbar
    // button's destructive role does not colour it). Measured from `design-reference/ios-sim/lib-select-light`:
    // a 48-point capsule, 44-point buttons 6 apart, 3 from its ends, its centre 52 points above the screen's bottom.
    Widget button(IconData icon, String label, VoidCallback? onTap) => Semantics(
          button: true,
          enabled: onTap != null,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 48,
              child: Icon(icon, size: 24, color: accent.withValues(alpha: onTap == null ? 0.35 : 1)),
            ),
          ),
        );
    final bottom = MediaQuery.paddingOf(context).bottom;
    final androidActions = defaultTargetPlatform == TargetPlatform.android;
    // Native offers Download only when no selected series is the local source.
    final canDownload = (ref.watch(libraryProvider).value ?? const <LibraryManga>[])
        .where((item) => selection.ids.contains(item.id))
        .every((item) => item.manga.source != 0);
    return NativeTabBarCover(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom > 0 ? bottom - 6 : 8),
        child: Center(
          child: SizedBox(
            height: 48,
            child: LiquidGlass(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    button(CupertinoIcons.folder, context.l10n.libraryMove, empty || !hasCategories ? null : () => _move(selection.ids)),
                    button(PinAction.icon(allPinned: allPinned), PinAction.title(context.l10n, allPinned: allPinned), empty ? null : () {
                      _setPinned(selection.ids, !allPinned);
                      ref.read(librarySelectionProvider.notifier).end();
                    }),
                    // iOS `markSelection(read:)`: the toggle haptic; marking read also updates the trackers.
                    button(CupertinoIcons.eye, context.l10n.libraryMarkRead, empty ? null : () {
                      HapticFeedback.lightImpact();
                      actions.setRead(selection.ids, true);
                      ref.read(librarySelectionProvider.notifier).end();
                    }),
                    button(CupertinoIcons.eye_slash, context.l10n.libraryMarkUnread, empty ? null : () {
                      HapticFeedback.lightImpact();
                      actions.setRead(selection.ids, false);
                      ref.read(librarySelectionProvider.notifier).end();
                    }),
                    // Android's bottom bar also downloads and migrates the selection (`LibraryBottomActionMenu`).
                    if (androidActions && canDownload)
                      Builder(
                        builder: (anchor) => button(
                          CupertinoIcons.arrow_down_circle,
                          context.l10n.detailsDownload,
                          empty ? null : () => _downloadMenu(anchor, selection.ids),
                        ),
                      ),
                    if (androidActions)
                      button(CupertinoIcons.arrow_right_arrow_left, context.l10n.browseMigrate, empty ? null : () => _migrate(selection.ids)),
                    button(CupertinoIcons.heart_slash, context.l10n.commonRemove, empty ? null : () {
                      _removeFromLibrary(selection.ids);
                      ref.read(librarySelectionProvider.notifier).end();
                    }),
                  ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Android's Download menu of the selection: the next 1, 5, 10 or 25 unread chapters, all unread, or bookmarked.
  void _downloadMenu(BuildContext anchor, Set<int> ids) {
    final l10n = context.l10n;
    void run(LibraryDownloadAction action) {
      HapticFeedback.selectionClick();
      unawaited(downloadLibrarySelection(ProviderScope.containerOf(context, listen: false), ids, action));
      ref.read(librarySelectionProvider.notifier).end();
    }

    showAnchoredMenu(anchor, [
      for (final action in const [
        LibraryDownloadAction.next1,
        LibraryDownloadAction.next5,
        LibraryDownloadAction.next10,
        LibraryDownloadAction.next25,
      ])
        MenuAction(label: l10n.detailsDownloadNextChapters(action.amount!), onTap: () => run(action)),
      MenuAction(label: l10n.detailsDownloadUnread, onTap: () => run(LibraryDownloadAction.unread)),
      MenuAction(label: l10n.libraryDownloadBookmarked, onTap: () => run(LibraryDownloadAction.bookmarked)),
    ]);
  }

  /// Android's Migrate: the selected series go to batch migration (`MigrationConfigScreen(selection)`).
  void _migrate(Set<int> ids) {
    final records = [
      for (final item in ref.read(libraryProvider).value ?? const <LibraryManga>[])
        if (ids.contains(item.id)) item.manga,
    ];
    ref.read(librarySelectionProvider.notifier).end();
    if (records.isEmpty) return;
    Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => BatchMigrationScreen(series: records)));
  }

  // MARK: Other modes

  List<Widget> _modeSlivers(LibraryMode mode) {
    final builder = ref.watch(libraryModeSliversProvider)[mode];
    if (builder != null) return builder(context, ref);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 60),
          child: EmptyStateView(
            icon: modeIcon(mode),
            title: context.l10n.libraryModeUnavailableTitle(mode.label(context.l10n)),
            message: context.l10n.libraryModeUnavailableMessage(mode.label(context.l10n)),
          ),
        ),
      ),
    ];
  }

  // MARK: Manga

  List<Widget> _mangaSlivers(List<LibraryGroup> groups, bool paged, List<int> groupIds) {
    final palette = context.palette;
    final settings = ref.watch(librarySettingsProvider);
    final items = ref.watch(libraryProvider).value ?? const <LibraryManga>[];
    final loaded = ref.watch(libraryProvider).hasValue;
    final query = ref.watch(libraryQueryProvider);
    final selection = ref.watch(librarySelectionProvider);
    final filtersOpen = ref.watch(libraryFilterBarOpenProvider);
    final categoryId = widget.categoryId;
    final narrowed = query.trim().isNotEmpty || settings.filters.activeCount > 0;
    final layout = settings.categoryLayout;
    ref.watch(singleCategoryProvider);
    final selectedTab = _selectedTab;
    final ctx = ref.watch(libraryContextProvider);

    final List<LibraryGroup> shown;
    if (categoryId != null) {
      shown = [for (final g in groups) if (g.id == categoryId) g];
    } else if (settings.showAllCategories) {
      // While searching or filtering, categories without matches step aside.
      shown = [for (final g in groups) if (!narrowed || g.items.isNotEmpty) g];
    } else {
      shown = [for (final g in groups) if (g.id == selectedTab) g];
    }

    final slivers = <Widget>[];
    if (categoryId == null && !AdaptiveLayout.isPadRegular(context)) {
      slivers.add(SliverToBoxAdapter(
        child: LibrarySearchDrawer(
          child: Padding(
          // The iOS 26 search field under the toolbar (`.searchable`): 44 points, 14 to the label-coloured
          // magnifier, the placeholder 40 from the edge.
          padding: const EdgeInsets.fromLTRB(Spacing.l, 1, Spacing.l, Spacing.xs),
          child: SizedBox(
            height: 44,
            child: ScrollQuiet(child: CupertinoSearchTextField(
              controller: _search,
              placeholder: context.l10n.librarySearchPlaceholder,
              autocorrect: false,
              style: IosType.body.copyWith(color: palette.onSurface),
              placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
              itemColor: palette.onSurface,
              prefixInsets: const EdgeInsetsDirectional.fromSTEB(12, 0, 0, 2),
              padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 10, 0),
              decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(22)),
              onChanged: ref.read(libraryQueryProvider.notifier).set,
              onSubmitted: ref.read(libraryQueryProvider.notifier).set,
            )),
          ),
        ),
        ),
      ));
    }
    // iOS: the filter bar moves in from the top and fades (`.transition(.move(edge: .top).combined(with: .opacity))`).
    slivers.add(SliverToBoxAdapter(
      child: LibraryReveal(
        open: filtersOpen && !selection.active,
        child: LibraryFilterBar(
          filters: settings.filters,
          seriesTypes: ref.watch(librarySeriesTypesProvider),
          hasTracking: ref.watch(libraryHasTrackingProvider),
          order: settings.filterOrder,
          stalledEnabled: settings.stalledDays > 0,
          onChanged: ref.read(librarySettingsProvider.notifier).setFilters,
        ),
      ),
    ));
    // iOS `LibraryView`: friends' recommendations, the habits header, then the overview, while not searching or
    // selecting (filters only narrow the overview to its summary).
    if (categoryId == null && loaded && query.isEmpty && !selection.active) {
      final top = ref.watch(libraryTopRowsProvider);
      final rows = <Widget>[
        if (top.fromFriends?.call(context, ref, LibraryMode.manga) case final row?) Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: row),
        // iOS `HabitsHeader().padding(.top, 4)` is always in the scroll view's stack, 4 points tall even when it
        // draws nothing (the daily goal off), and the stack adds 3 more before the overview: the summary sits at
        // y 168 on the simulator.
        if (items.isNotEmpty) ConstrainedBox(constraints: const BoxConstraints(minHeight: 4), child: top.habits?.call(context, ref) ?? const SizedBox.shrink()),
        if (items.isNotEmpty) const SizedBox(height: 3),
        if (items.isNotEmpty) ..._overview(items, ctx, narrowed: narrowed),
      ];
      if (rows.isNotEmpty) {
        slivers.add(SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows)));
      }
    }

    final pins = settings.stickyHeaders;
    if (paged && shown.isNotEmpty) {
      final group = shown.first;
      final tabs = layout == CategoryLayout.tabs;
      final headerChild = Column(
        key: _pageHeaderKey,
        children: [
          if (tabs)
            LibraryCategoryTabs.groups(
              groups: groups,
              selected: selectedTab,
              showCounts: settings.itemCounts,
              onSelect: (id) => _selectCategory(id, groupIds),
            ),
          _header(group, collapsed: false, collapsible: false, settings: settings, pageIds: groupIds),
        ],
      );
      final height = categoryHeaderHeightOf(context) + (tabs ? categoryTabsHeightOf(context) : 0);
      slivers.add(SliverMainAxisGroup(slivers: [
        _headerSliver(height, headerChild, pins),
        ..._body(group, settings, ctx, selection, narrowed, items.isNotEmpty, page: true),
      ]));
    } else {
      for (final group in shown) {
        final collapsed = categoryId == null && settings.showAllCategories && settings.collapsed.contains('${group.id}');
        final showHeader = categoryId == null && settings.showAllCategories && (groups.length > 1 || group.id != 0);
        slivers.add(SliverMainAxisGroup(slivers: [
          if (showHeader) _headerSliver(categoryHeaderHeightOf(context), _header(group, collapsed: collapsed, collapsible: true, settings: settings), pins),
          // iOS animates collapsing and expanding (`Motion.animate`): the section's covers fold up under the header.
          SliverReveal(
            open: !collapsed,
            sliver: SliverMainAxisGroup(slivers: _body(group, settings, ctx, selection, narrowed, items.isNotEmpty)),
          ),
        ]));
      }
    }
    slivers.add(SliverToBoxAdapter(child: _emptyState(loaded, items.isEmpty, narrowed, groups, query)));
    return slivers;
  }

  Widget _headerSliver(double height, Widget child, bool pinned) {
    final background = context.palette.background;
    if (pinned) {
      final barInset = MediaQuery.paddingOf(context).top + _barHeightOf(context);
      return SliverPersistentHeader(pinned: true, delegate: PinnedHeaderDelegate(height: height, color: background, child: child, barInset: barInset));
    }
    return SliverToBoxAdapter(child: SizedBox(height: height, child: child));
  }

  /// iOS `SmartCategoryEditor` as a sheet, from a category header's "Edit smart category" / "New smart category".
  void _editSmart(SmartCategory? category) => showPageSheet<void>(context, (_) => SmartCategoryEditor(category: category));

  Widget _header(LibraryGroup group, {required bool collapsed, required bool collapsible, required LibrarySettings settings, List<int>? pageIds}) {
    final smart = group.id < 0 ? ref.read(smartCategoryStoreProvider).where((c) => c.groupId == group.id).firstOrNull : null;
    return LibraryCategoryHeader(
      category: group.category,
      count: group.items.length,
      showCount: settings.itemCounts,
      collapsed: collapsed,
      collapsible: collapsible,
      sort: LibraryLogic.sortModeOf(group.category, fallback: settings.sortMode, defaultCode: settings.defaultSort),
      onToggle: () {
        HapticFeedback.selectionClick();
        ref.read(librarySettingsProvider.notifier).toggleCollapsed(group.id);
      },
      onSetSort: (sort) => ref.read(libraryActionsProvider).setCategorySort(group.category, sort),
      onUpdate: () => ref.read(libraryHooksProvider).updateCategory?.call(group.id),
      onEditSmart: smart == null ? null : () => _editSmart(smart),
      onNewSmart: () => _editSmart(null),
      onPage: pageIds == null
          ? null
          : (step) {
              final next = neighborCategory(group.id, pageIds, step);
              if (next != null) _selectCategory(next, pageIds);
            },
    );
  }

  /// iOS `LibraryOverview`: the sections the user picked, in their order (Settings › Library › Library sections),
  /// 10 points apart, then the Friends build's cards row. While [narrowed] (filtering) only the summary shows. It
  /// shows when a section is on or the build has a cards row.
  List<Widget> _overview(List<LibraryManga> items, LibraryContext ctx, {required bool narrowed}) {
    final sections = ref.watch(librarySectionsProvider);
    final top = ref.watch(libraryTopRowsProvider);
    final cards = top.cardsRow?.call(context, ref, narrowed: narrowed);
    final visible = sections.visible;
    if (visible.isEmpty && cards == null) return const [];
    final palette = context.palette;
    String titleOf(LibraryManga item) => ctx.titles[item.id] ?? item.manga.title;
    final upNext = ref.watch(libraryUpNextProvider);
    final queue = ref.watch(personalProvider.select((p) => p.queue));
    final children = <Widget>[];
    for (final section in visible) {
      switch (section) {
        case LibrarySection.league:
          if (!narrowed) children.addAll([?top.league?.call(context, ref)]);
        case LibrarySection.summary:
          children.add(Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: Text(LibraryLogic.summary(items, l10n: context.l10n), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          ));
        case LibrarySection.continueReading:
          // Series already in up next stay there, so no cover shows twice.
          final inUpNext = visible.contains(LibrarySection.upNext) && !narrowed ? {for (final e in upNext) e.id} : const <int>{};
          final reading = narrowed ? const <LibraryManga>[] : LibraryLogic.reading([for (final i in items) if (!inUpNext.contains(i.id)) i]);
          if (reading.isNotEmpty) {
            children.addAll([
              LibraryRowHeader(title: context.l10n.libraryContinueReading),
              LibraryCardScroller(items: reading, titleOf: titleOf, onOpen: _open, queueMenu: false),
            ]);
          }
        case LibrarySection.upNext:
          if (!narrowed) children.addAll(UpNextRow.children(context, ref, entries: upNext, titleOf: titleOf, onOpen: _open));
        case LibrarySection.queue:
          if (!narrowed) {
            children.addAll(BingeQueueRow.children(context, queued: queuedLibraryItems(queue, items), titleOf: titleOf, onOpen: _open));
          }
        case LibrarySection.caughtUp || LibrarySection.newChapters || LibrarySection.untouched || LibrarySection.almostFinished:
          if (!narrowed) {
            children.addAll(SmartShelfRow.children(
              shelf: SmartShelf.of(section)!,
              items: items,
              titleOf: titleOf,
              onOpen: _open,
              l10n: context.l10n,
            ));
          }
      }
    }
    if (cards != null) children.add(cards);
    return [
      Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: children),
      ),
    ];
  }

  // iOS `badges(_:)`: the same badges while selecting.
  CoverBadgeData _badges(LibraryManga item, LibrarySettings settings, LibraryContext ctx, Map<int, List<LibraryTrack>> tracks) {
    final days = ctx.stalledDays;
    final status = settings.statusBadges
        ? TrackStatusBadge.summary([for (final t in tracks[item.id] ?? const <LibraryTrack>[]) (t.syncId, t.status)])
        : null;
    return CoverBadgeData(
      unread: item.unread,
      showUnread: settings.unreadBadge,
      downloaded: settings.downloadBadge && ctx.downloadedIds.contains(item.id),
      local: item.manga.source == localSourceId,
      status: status != null && status.isShownOnCovers ? status : null,
      stalled: days != null && LibraryLogic.isStalled(item, days: days, now: ctx.now),
      pinned: item.pinnedAt > 0,
      // Android's language badge; the local source already shows its folder.
      language: defaultTargetPlatform == TargetPlatform.android &&
              settings.languageBadge &&
              item.manga.source != localSourceId &&
              (ctx.sourceLanguages[item.manga.source] ?? '').isNotEmpty
          ? ctx.sourceLanguages[item.manga.source]
          : null,
    );
  }

  /// Android's continue-reading button: shown on series with unread chapters while it is switched on.
  VoidCallback? _continueButton(LibraryManga item, LibrarySettings settings) {
    if (defaultTargetPlatform != TargetPlatform.android || !settings.continueButton || item.unread <= 0) return null;
    return () => _continueReading(item);
  }

  /// Opens the series' next unread chapter in the reader (its details page when there is none).
  void _continueReading(LibraryManga item) {
    final chapters = ref.read(chapterRepositoryProvider).chaptersOf(item.id);
    final next = nextUnreadChapter(visibleChapters(chapters, item.manga));
    if (next?.id == null) return _open(item);
    openChapter(context, ref, item.manga, next!.id!);
  }

  List<Widget> _body(
    LibraryGroup group,
    LibrarySettings settings,
    LibraryContext ctx,
    LibrarySelection selection,
    bool narrowed,
    bool libraryHasItems, {
    bool page = false,
  }) {
    if (group.items.isEmpty) {
      return [if (!narrowed && libraryHasItems) const SliverToBoxAdapter(child: EmptyCategoryNote())];
    }
    final palette = context.palette;
    final selecting = selection.active;
    final tracks = ref.watch(libraryTracksByIdProvider);
    // iOS: a new page pushes in from the side the switch went to while the old one leaves by the other
    // (`.push(from:)`; a fade with Reduce Motion). Both pages share the layout, so each slot holds the leaving
    // page's series at that place and the arriving one's.
    final leaving = page && _pageSlide.isAnimating && _leavingGroup != null && _leavingGroup!.id != group.id ? _leavingGroup : null;
    final count = leaving == null ? group.items.length : (group.items.length > leaving.items.length ? group.items.length : leaving.items.length);
    // iOS `.motionAnimation(value: shown.map { $0.items.map(\.id) })`: series that stay slide to their new place
    // when the sort, a filter or a removal changes the order. Keys are per category, so a page switch never moves.
    final order = MotionSlot.orderOf([group.id, for (final m in group.items) m.id]);
    final indexOfId = {for (var i = 0; i < group.items.length; i++) group.items[i].id: i};
    Key slotKey(int i) => i < group.items.length ? ValueKey('${group.id}/${group.items[i].id}') : ValueKey('${group.id}/leaving/$i');
    int? findSlot(Key key) {
      if (key is! ValueKey<String>) return null;
      final parts = key.value.split('/');
      if (parts.length != 2 || parts[0] != '${group.id}') return null;
      return indexOfId[int.tryParse(parts[1])];
    }

    Widget moving(int i, Widget child) => MotionSlot(key: slotKey(i), trigger: order, child: child);
    Widget slot(int i, Widget Function(LibraryManga item, int i, int count) build) {
      final incoming = i < group.items.length ? build(group.items[i], i, group.items.length) : null;
      if (!page) return incoming!;
      final outgoing = leaving != null && i < leaving.items.length ? build(leaving.items[i], i, leaving.items.length) : null;
      final reduce = MediaQuery.disableAnimationsOf(context);
      final width = MediaQuery.sizeOf(context).width;
      final direction = _pageForward ? 1.0 : -1.0;
      return AnimatedBuilder(
        animation: _pageSlide,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_pageSlide.value);
          Widget place(Widget child, double offset, double opacity, String side) => KeyedSubtree(
                key: ValueKey(side),
                child: reduce ? Opacity(opacity: opacity, child: child) : Transform.translate(offset: Offset(offset, 0), child: child),
              );
          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (outgoing != null) IgnorePointer(child: place(outgoing, -direction * width * t, 1 - t, 'out')),
              if (incoming != null) place(incoming, direction * width * (1 - t), t, 'in') else const SizedBox.shrink(key: ValueKey('in')),
            ],
          );
        },
      );
    }

    if (settings.layout == LibraryLayout.list) {
      final card = palette.card(dark: context.isDark);
      const radius = Radius.circular(16);
      return [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.s),
          sliver: DecoratedSliver(
            decoration: BoxDecoration(color: card, borderRadius: const BorderRadius.all(radius)),
            sliver: SliverList.separated(
              itemCount: count,
              findItemIndexCallback: findSlot,
              addRepaintBoundaries: false,
              separatorBuilder: (context, _) => Padding(
                padding: const EdgeInsets.only(left: 72),
                child: Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.06)),
              ),
              itemBuilder: (context, i) => moving(i, slot(i, (item, i, length) => ClipRRect(
                  key: ValueKey(item.id),
                  borderRadius: BorderRadius.vertical(top: i == 0 ? radius : Radius.zero, bottom: i == length - 1 ? radius : Radius.zero),
                  child: YorinContextMenu(
                    enabled: !selecting,
                    cornerRadius: 0,
                    iconTint: context.palette.primary,
                    entries: () => _itemMenu(item),
                    child: _cellActions(item, LibraryListRow(
                      item: item,
                      title: ctx.titles[item.id] ?? item.manga.title,
                      sourceName: ctx.sourceNames[item.manga.source],
                      // iOS: list rows drop their badges while selecting.
                      badges: selecting ? const CoverBadgeData() : _badges(item, settings, ctx, tracks),
                      selecting: selecting,
                      selected: selection.ids.contains(item.id),
                      onTap: () => _tap(item, selecting),
                      onContinue: _continueButton(item, settings),
                    )),
                  ),
                ))),
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, 2, Spacing.l, 12),
        sliver: SliverGrid.builder(
          gridDelegate: LibraryGridDelegate(
            // iOS `gridColumns`: the minimum width grows by `AdaptiveLayout.coverScale` (1.3) on an iPad.
            minCoverWidth: AdaptiveLayout.isPadRegular(context)
                ? AdaptiveLayout.posterWidth * settings.gridSize.clamp(0.5, 3.0)
                : 108 * settings.gridSize.clamp(0.5, 3.0) * AdaptiveLayout.coverScale(context),
            captionHeight: settings.layout == LibraryLayout.comfortableGrid ? LibraryGridDelegate.comfortableCaptionOf(context) : 0,
          ),
          itemCount: count,
          findChildIndexCallback: findSlot,
          addRepaintBoundaries: false,
          // A long press lifts the cover and its title out of the page with the menu beside it, as SwiftUI's
          // `.contextMenu` on the cell.
          itemBuilder: (context, i) => moving(i, slot(i, (item, i, length) => YorinContextMenu(
              key: ValueKey(item.id),
              enabled: !selecting,
              cornerRadius: 8,
              iconTint: context.palette.primary,
              entries: () => _itemMenu(item),
              child: _cellActions(item, LibraryGridCell(
                item: item,
                title: ctx.titles[item.id] ?? item.manga.title,
                layout: settings.layout,
                badges: _badges(item, settings, ctx, tracks),
                selecting: selecting,
                selected: selection.ids.contains(item.id),
                onTap: () => _tap(item, selecting),
                onContinue: _continueButton(item, settings),
              )),
            ))),
        ),
      ),
    ];
  }

  /// iOS `.accessibilityAction(named: "Update")` and `"Remove from library"` on a cover or row, merged into the
  /// cell's own node.
  Widget _cellActions(LibraryManga item, Widget cell) => MergeSemantics(
        child: Semantics(
          customSemanticsActions: {
            CustomSemanticsAction(label: context.l10n.libraryUpdate): () => ref.read(libraryHooksProvider).updateManga?.call(item),
            CustomSemanticsAction(label: context.l10n.detailsRemoveFromLibrary): () => _removeFromLibrary([item.id]),
          },
          child: cell,
        ),
      );

  Widget _emptyState(bool loaded, bool libraryEmpty, bool narrowed, List<LibraryGroup> groups, String query) {
    if (loaded && libraryEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        // iOS: `foregroundStyle(readableAccent, .primary)` on the label: the title in the readable accent, the
        // outlined `books.vertical` in primary text.
        child: LibraryUnavailableView(
          icon: CupertinoIcons.book,
          iconWidget: BooksVerticalOutlineIcon(color: context.palette.onSurface),
          titleColor: context.palette.readableAccent(context.palette.background),
          title: context.l10n.libraryEmptyTitle,
          message: context.l10n.libraryEmptyMessage,
        ),
      );
    }
    if (loaded && narrowed && groups.every((g) => g.items.isEmpty)) {
      if (query.trim().isEmpty) {
        return Padding(
          padding: const EdgeInsets.only(top: 40),
          child: LibraryUnavailableView(
            icon: CupertinoIcons.line_horizontal_3_decrease_circle,
            title: context.l10n.libraryNoMatches,
            message: context.l10n.libraryNoMatchesMessage,
            // iOS `.borderedProminent`: a filled capsule in the theme colour.
            actions: [
              CupertinoButton.filled(
                borderRadius: BorderRadius.circular(100),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                minimumSize: const Size(0, 34),
                onPressed: ref.read(librarySettingsProvider.notifier).clearFilters,
                child: Text(context.l10n.libraryClearFilters, style: IosType.subheadline.semibold.copyWith(color: context.palette.onPrimary)),
              ),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: LibraryUnavailableView(
          icon: CupertinoIcons.search,
          title: context.l10n.libraryNoResults(query),
          message: context.l10n.libraryNoResultsMessage,
          // iOS `.bordered`: a tinted capsule in the theme colour.
          actions: [
            CupertinoButton(
              color: context.palette.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(100),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              minimumSize: const Size(0, 34),
              onPressed: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const SurpriseMeScreen())),
              child: Text(context.l10n.librarySurpriseMe, style: IosType.subheadline.semibold.copyWith(color: context.palette.readableAccent(context.palette.background))),
            ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// Shown while the library updates: a card with the progress, the series being checked, and cancel.
class LibraryUpdateBanner extends StatelessWidget {
  const LibraryUpdateBanner({super.key, required this.progress, this.onCancel});
  final LibraryUpdateProgress progress;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final card = palette.card(dark: dark);
    final accent = palette.readableAccent(card);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
      padding: const EdgeInsets.all(Spacing.m),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: dark ? 0.4 : 0.15), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: palette.primary, shape: BoxShape.circle),
                // iOS `.symbolEffect(.pulse)`: the symbol fades in and out while the update runs.
                child: LibraryPulse(child: Icon(CupertinoIcons.arrow_2_circlepath, size: 13, color: palette.onPrimary)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.libraryUpdating, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    Text(
                      progress.current.isEmpty ? context.l10n.libraryUpdateProgress(progress.done, progress.total) : progress.current,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
              Text('${progress.done}/${progress.total}', style: IosType.caption.semibold.tabular.copyWith(color: palette.secondaryText)),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: context.l10n.libraryCancelUpdate,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: onCancel,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), shape: BoxShape.circle),
                    child: Icon(CupertinoIcons.xmark, size: 11, color: palette.secondaryText),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ReadingProgressBar(fraction: progress.done / (progress.total < 1 ? 1 : progress.total), fill: accent, track: palette.onSurface.withValues(alpha: 0.1)),
        ],
      ),
    );
  }
}

/// iOS `Image(systemName: "arrow.down.circle.fill").symbolEffect(.pulse)`: the Downloads button fades in and out
/// while chapters are queued.
class _PulsingDownloadsButton extends StatefulWidget {
  const _PulsingDownloadsButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  State<_PulsingDownloadsButton> createState() => _PulsingDownloadsButtonState();
}

class _PulsingDownloadsButtonState extends State<_PulsingDownloadsButton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween<double>(begin: 1, end: 0.35).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
        child: BarIconButton(icon: CupertinoIcons.arrow_down_circle_fill, label: context.l10n.libraryDownloads, onPressed: widget.onPressed),
      );
}

/// SF Symbols' `.symbolEffect(.pulse)`: [child] fades to 35% and back, once a second, unless animations are off.
class LibraryPulse extends StatefulWidget {
  const LibraryPulse({super.key, required this.child});
  final Widget child;

  @override
  State<LibraryPulse> createState() => _LibraryPulseState();
}

class _LibraryPulseState extends State<LibraryPulse> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  late final _opacity = Tween<double>(begin: 1, end: 0.35).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _opacity, child: widget.child);
}

/// SwiftUI's `.transition(.move(edge: .top).combined(with: .opacity))` for a row in a scroll view: [child] slides
/// down from its top edge and fades in as it opens, and back as it closes; closed, it takes no space.
class LibraryReveal extends StatelessWidget {
  const LibraryReveal({super.key, required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => ClipRect(
          child: SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.bottomCenter,
            child: FadeTransition(opacity: animation, child: child),
          ),
        ),
        child: open ? KeyedSubtree(key: const ValueKey('open'), child: child) : const SizedBox(key: ValueKey('closed'), width: double.infinity),
      );
}

/// A sliver that folds open and closed: [sliver] keeps its layout while only the top part of it, a growing or
/// shrinking share of its length, shows (SwiftUI's animated insertion of a section's rows). Closed, it builds nothing.
class SliverReveal extends StatefulWidget {
  const SliverReveal({super.key, required this.open, required this.sliver, this.duration = const Duration(milliseconds: 300)});
  final bool open;
  final Widget sliver;
  final Duration duration;

  @override
  State<SliverReveal> createState() => _SliverRevealState();
}

class _SliverRevealState extends State<SliverReveal> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: widget.duration, value: widget.open ? 1 : 0);

  @override
  void didUpdateWidget(SliverReveal old) {
    super.didUpdateWidget(old);
    if (old.open == widget.open) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.open ? 1 : 0;
    } else {
      widget.open ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = Curves.easeInOutCubic.transform(_controller.value);
          if (t <= 0) return const SliverToBoxAdapter(child: SizedBox.shrink());
          if (t >= 1) return child!;
          return _SliverRevealFactor(factor: t, sliver: child!);
        },
        child: widget.sliver,
      );
}

class _SliverRevealFactor extends SingleChildRenderObjectWidget {
  const _SliverRevealFactor({required this.factor, required Widget sliver}) : super(child: sliver);
  final double factor;

  @override
  RenderSliverRevealFactor createRenderObject(BuildContext context) => RenderSliverRevealFactor(factor);

  @override
  void updateRenderObject(BuildContext context, RenderSliverRevealFactor renderObject) => renderObject.factor = factor;
}

/// Lays its child out in full and reports only [factor] of its scroll extent, clipping the rest.
class RenderSliverRevealFactor extends RenderProxySliver {
  RenderSliverRevealFactor(this._factor);

  double _factor;
  set factor(double value) {
    if (value == _factor) return;
    _factor = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints, parentUsesSize: true);
    final g = child.geometry!;
    if (g.scrollOffsetCorrection != null) {
      geometry = SliverGeometry(scrollOffsetCorrection: g.scrollOffsetCorrection);
      return;
    }
    final extent = g.scrollExtent * _factor;
    final visible = (extent - constraints.scrollOffset).clamp(0.0, constraints.remainingPaintExtent);
    final paint = g.paintExtent < visible ? g.paintExtent : visible;
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintExtent: paint,
      layoutExtent: (g.layoutExtent < paint ? g.layoutExtent : paint),
      maxPaintExtent: g.maxPaintExtent * _factor,
      hitTestExtent: paint,
      hasVisualOverflow: true,
      cacheExtent: paint,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final g = geometry!;
    if (g.paintExtent <= 0) return;
    final rect = switch (constraints.axis) {
      Axis.vertical => Rect.fromLTWH(0, 0, constraints.crossAxisExtent, g.paintExtent),
      Axis.horizontal => Rect.fromLTWH(0, 0, g.paintExtent, constraints.crossAxisExtent),
    };
    _clip.layer = context.pushClipRect(needsCompositing, offset, rect, super.paint, oldLayer: _clip.layer);
  }

  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}

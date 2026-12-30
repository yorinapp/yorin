/// Category headers, the category tabs, the filter bar and the small notes of the Library (iOS
/// `LibraryCategoryHeader`, `LibraryCategoryTabs`, `LibraryFilterBar`, `EmptyCategoryNote`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../data/db/records.dart';
import '../../design/theme.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/motion_slot.dart';
import 'library_chrome.dart' show BoldChevron;
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../l10n/l10n.dart';
import 'anchored_menu.dart';
import 'library_filter_groups.dart';
import 'library_logic.dart';

/// Height of a [LibraryCategoryHeader].
/// iOS: 14 above, the 26-point sort capsule, 8 below (`design-reference/ios/library-manga`).
const categoryHeaderHeight = 50.0;

/// Height of the [LibraryCategoryTabs] row.
const categoryTabsHeight = 48.0;

/// [categoryHeaderHeight] at the text size in use: iOS sizes the header from its content (14 above, the title3 name
/// or the caption sort capsule, 8 below), so it grows with Dynamic Type.
double categoryHeaderHeightOf(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final content = [28.0, scaler.scale(20) * 1.3, scaler.scale(12) * 1.2 + 12].reduce((a, b) => a > b ? a : b);
  return 14 + content + 8;
}

/// [categoryTabsHeight] at the text size in use (subheadline pills on 6-point margins).
double categoryTabsHeightOf(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return categoryTabsHeight + ((scaler.scale(15) - 15) * 1.3).clamp(0.0, double.infinity);
}

/// J2K's category header: a collapse chevron, the name and a count pill, and the category's own sort as a capsule
/// menu that also offers updating the category.
class LibraryCategoryHeader extends StatelessWidget {
  const LibraryCategoryHeader({
    super.key,
    required this.category,
    required this.count,
    required this.showCount,
    required this.collapsed,
    required this.sort,
    required this.onToggle,
    required this.onSetSort,
    required this.onUpdate,
    this.collapsible = true,
    this.onEditSmart,
    this.onNewSmart,
    this.onPage,
  });

  /// The one-at-a-time layouts: VoiceOver's "Next category" (+1) and "Previous category" (-1).
  final ValueChanged<int>? onPage;

  final CategoryRecord category;
  final int count;
  final bool showCount;
  final bool collapsed;

  /// Off in the one-category-at-a-time layouts: no chevron, and the count always shows.
  final bool collapsible;
  final SortMode sort;
  final VoidCallback onToggle;
  final ValueChanged<LibrarySort> onSetSort;
  final VoidCallback onUpdate;

  /// Set when the category is a smart one: "Edit smart category" replaces "Update category".
  final VoidCallback? onEditSmart;

  /// "New smart category".
  final VoidCallback? onNewSmart;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    // A long press on the header offers the category's actions (iOS `.contextMenu { categoryActions }`).
    return YorinContextMenu(
      cornerRadius: 0,
      iconTint: palette.primary,
      entries: () => categoryActions(context.l10n, onUpdate: onUpdate, onEditSmart: onEditSmart, onNewSmart: onNewSmart),
      child: SizedBox(
      height: categoryHeaderHeightOf(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                button: collapsible,
                label: LibraryLogic.categoryName(category, l10n: context.l10n),
                value: collapsible
                    ? (collapsed ? context.l10n.libraryCategorySeriesCollapsed(count) : context.l10n.libraryCategorySeriesExpanded(count))
                    : context.l10n.libraryCategorySeries(count),
                hint: !collapsible ? null : (collapsed ? context.l10n.libraryCategoryExpandHint : context.l10n.libraryCategoryCollapseHint),
                excludeSemantics: true,
                // iOS `.accessibilityAction(named: "Update category" / "Edit smart category")`, and the one-at-a-time
                // layouts' paging.
                customSemanticsActions: {
                  if (onEditSmart != null)
                    CustomSemanticsAction(label: context.l10n.libraryEditSmartCategory): onEditSmart!
                  else
                    CustomSemanticsAction(label: context.l10n.libraryUpdateCategory): onUpdate,
                  if (onPage != null) ...{
                    CustomSemanticsAction(label: context.l10n.libraryNextCategory): () => onPage!(1),
                    CustomSemanticsAction(label: context.l10n.libraryPreviousCategory): () => onPage!(-1),
                  },
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: collapsible ? onToggle : null,
                  child: Row(
                    children: [
                      if (collapsible) ...[
                        // `chevron.down` at 13 points bold in a 16-point frame.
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
                      Flexible(
                        child: Text(
                          LibraryLogic.categoryName(category, l10n: context.l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                      ),
                      if (showCount || !collapsible) ...[
                        const SizedBox(width: 8),
                        // Glass tinted with the theme colour at 25%.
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
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _SortChip(
              category: category,
              sort: sort,
              onSetSort: onSetSort,
              actions: () => categoryActions(context.l10n, onUpdate: onUpdate, onEditSmart: onEditSmart, onNewSmart: onNewSmart),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

/// A category's actions (iOS `categoryActions`): "Edit smart category" for a smart one, else "Update category";
/// then "New smart category".
List<MenuEntry> categoryActions(
  L10n l10n, {
  required VoidCallback onUpdate,
  VoidCallback? onEditSmart,
  VoidCallback? onNewSmart,
}) =>
    [
      if (onEditSmart != null)
        MenuAction(label: l10n.libraryEditSmartCategory, icon: CupertinoIcons.sparkles, symbol: 'sparkles', onTap: onEditSmart)
      else
        MenuAction(label: l10n.libraryUpdateCategory, icon: CupertinoIcons.arrow_clockwise, symbol: 'arrow.clockwise', onTap: onUpdate),
      if (onNewSmart != null) MenuAction(label: l10n.libraryNewSmartCategory, icon: CupertinoIcons.plus, symbol: 'plus', onTap: onNewSmart),
    ];

class _SortChip extends StatelessWidget {
  const _SortChip({required this.category, required this.sort, required this.onSetSort, required this.actions});
  final CategoryRecord category;
  final SortMode sort;
  final ValueChanged<LibrarySort> onSetSort;
  final List<MenuEntry> Function() actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final card = palette.card(dark: dark);
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: context.l10n.librarySortCategory(LibraryLogic.categoryName(category, l10n: context.l10n)),
        value: sort.ascending
            ? context.l10n.librarySortAscending(sort.sort.label(context.l10n))
            : context.l10n.librarySortDescending(sort.sort.label(context.l10n)),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // iOS's sort `Menu` plays no haptic.
          onTap: () {
            showAnchoredMenu(
              anchor,
              [
                MenuHeader(context.l10n.detailsSortByHeader),
                for (final option in LibrarySort.selectable)
                  MenuAction(
                    label: option.label(context.l10n),
                    icon: option == sort.sort ? (sort.ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down) : null,
                    onTap: () => onSetSort(option),
                  ),
                const MenuDivider(),
                ...actions(),
              ],
              alignEnd: true,
              width: 240,
              iconTint: palette.primary,
            );
          },
          // Interactive glass, as `.liquidGlass(in: Capsule(), interactive: true)`.
          child: LiquidGlass(
            child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(sort.sort.title, style: IosType.caption.semibold.copyWith(color: palette.readableAccent(card))),
                const SizedBox(width: 4),
                Icon(sort.ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down, size: 12, color: palette.readableAccent(card)),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// A category pill of [LibraryCategoryTabs].
typedef CategoryTab = ({int id, String name, int count});

/// One category at a time (J2K's "show all categories" off): a row of capsules, the chosen one filled with the
/// theme colour and sliding between tabs (iOS `matchedGeometryEffect`); the others are glass (iOS `TabGlass` in a
/// `LibraryGlassGroup`).
class LibraryCategoryTabs extends StatefulWidget {
  const LibraryCategoryTabs({super.key, required this.tabs, required this.selected, required this.showCounts, required this.onSelect});

  /// The Manga library's groups as tabs.
  LibraryCategoryTabs.groups({
    super.key,
    required List<LibraryGroup> groups,
    required this.selected,
    required this.showCounts,
    required this.onSelect,
  }) : tabs = [for (final g in groups) (id: g.id, name: LibraryLogic.categoryName(g.category), count: g.items.length)];

  /// Each category's id, name and count (Anime and Movies & TV use it too).
  final List<CategoryTab> tabs;
  final int? selected;
  final bool showCounts;

  /// Plays the haptic and switches (iOS `select`).
  final ValueChanged<int> onSelect;

  @override
  State<LibraryCategoryTabs> createState() => _LibraryCategoryTabsState();
}

class _LibraryCategoryTabsState extends State<LibraryCategoryTabs> {
  final _keys = <int, GlobalKey>{};
  final _rowKey = GlobalKey();

  /// Where the chosen capsule is, in the row; null until measured.
  Rect? _active;

  @override
  void didUpdateWidget(LibraryCategoryTabs old) {
    super.didUpdateWidget(old);
    final id = widget.selected;
    if (id != null && id != old.selected) {
      // A swipe on the series below can pick a pill that is out of view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _keys[id]?.currentContext;
        if (context != null && context.mounted) {
          Scrollable.ensureVisible(context, alignment: 0.5, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });
    }
  }

  /// Measures the chosen pill after layout, so the capsule behind it can slide there.
  void _measure() {
    if (!mounted) return;
    final pill = _keys[widget.selected]?.currentContext?.findRenderObject();
    final row = _rowKey.currentContext?.findRenderObject();
    Rect? rect;
    if (pill is RenderBox && row is RenderBox && pill.attached && row.attached && pill.hasSize) {
      rect = pill.localToGlobal(Offset.zero, ancestor: row) & pill.size;
    }
    if (rect != _active) setState(() => _active = rect);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final active = _active;
    return SizedBox(
      height: categoryTabsHeightOf(context),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Stack(
          children: [
            if (active != null)
              AnimatedPositioned(
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
                curve: Curves.easeInOutCubic,
                left: active.left,
                top: active.top,
                width: active.width,
                height: active.height,
                child: DecoratedBox(decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder())),
              ),
            // iOS `LibraryGlassGroup` (a `GlassEffectContainer`, spacing 8): the glass pills read one backdrop.
            BackdropGroup(
              child: Row(
              key: _rowKey,
              children: [
                for (final (i, tab) in widget.tabs.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _pill(context, tab),
                ],
              ],
            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill(BuildContext context, CategoryTab group) {
    final palette = context.palette;
    final active = group.id == widget.selected;
    final key = _keys.putIfAbsent(group.id, GlobalKey.new);
    final color = active ? palette.onPrimary : palette.onSurface;
    final label = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(group.name, style: IosType.subheadline.semibold.copyWith(color: color)),
          if (widget.showCounts) ...[
            const SizedBox(width: 6),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Text(
                '${group.count}',
                key: ValueKey(group.count),
                style: IosType.caption.semibold.tabular.copyWith(color: color.withValues(alpha: 0.75)),
              ),
            ),
          ],
        ],
      ),
    );
    return Semantics(
      key: key,
      button: true,
      selected: active,
      excludeSemantics: true,
      label: group.name,
      child: PressableScale(
        onPressed: () => widget.onSelect(group.id),
        // The chosen pill sits on the sliding capsule (drawn inline until it is measured); the others are glass.
        child: active
            ? (_active == null
                ? DecoratedBox(decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()), child: label)
                : label)
            : LiquidGlass(grouped: true, child: label),
      ),
    );
  }
}

/// J2K's library filter bar: a horizontal row of tag groups, each a pill of options; tapping one includes it (the
/// first option) or excludes it (the second) and hides the rest. Active groups first, then Clear.
class LibraryFilterBar extends StatelessWidget {
  const LibraryFilterBar({
    super.key,
    required this.filters,
    required this.seriesTypes,
    required this.hasTracking,
    required this.order,
    required this.stalledEnabled,
    required this.onChanged,
  });

  final LibraryFilters filters;
  final List<SeriesType> seriesTypes;
  final bool hasTracking;
  final String order;

  /// Whether the stalled quick filter is offered (Settings > Library).
  final bool stalledEnabled;
  final ValueChanged<LibraryFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final groups = filterGroups(filters, seriesTypes: seriesTypes, hasTracking: hasTracking, order: order, l10n: context.l10n);
    Widget pill(FilterGroup g, ValueChanged<int?> onSelect) => FilterTagGroup(key: ValueKey(g.key), group: g, onSelect: onSelect);
    return FilterBarRow(
      background: palette.background,
      pills: [
        if (filters.stalled) ('s', pill(FilterGroup('s', [context.l10n.libraryStalled], 0), (_) => onChanged(filters.copyWith(stalled: false)))),
        for (final g in groups) (g.key, pill(g, (i) => onChanged(applyFilterGroup(g.key, i, filters, seriesTypes)))),
        if (!filters.stalled && stalledEnabled)
          ('s', pill(FilterGroup('s', [context.l10n.libraryStalled], null), (_) => onChanged(filters.copyWith(stalled: true)))),
      ],
      // iOS `.animation(.snappy(duration: 0.2), value: groups)` and `value: filters.stalled`.
      trigger: Object.hashAll([filters.stalled, for (final g in groups) (g.key, g.selected)]),
      clearAccent: filters.activeCount > 0 ? palette.readableAccent(palette.background) : null,
      onClear: () => onChanged(const LibraryFilters()),
    );
  }
}

/// The filter bar's row (iOS `LibraryFilterBar`'s HStack): the pills 8 apart, then Clear. When [trigger] changes the
/// pills slide to their new places and Clear fades and scales in or out (`.snappy(duration: 0.2)`,
/// `.transition(.opacity.combined(with: .scale(scale: 0.9)))`). Shared by the Manga, Anime and Movies & TV bars.
class FilterBarRow extends StatelessWidget {
  const FilterBarRow({
    super.key,
    required this.background,
    required this.pills,
    required this.trigger,
    required this.clearAccent,
    required this.onClear,
  });

  final Color background;

  /// Each pill with its identity, in the order shown.
  final List<(Object, Widget)> pills;
  final Object trigger;

  /// The Clear button's colour; null hides it (no filter on).
  final Color? clearAccent;
  final VoidCallback onClear;

  static const animation = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    final accent = clearAccent;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Container(
      color: background,
      height: 52,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            for (final (key, pill) in pills)
              MotionSlot(
                key: ValueKey(key),
                trigger: trigger,
                duration: animation,
                repaintBoundary: false,
                child: Padding(padding: const EdgeInsets.only(right: 8), child: pill),
              ),
            AnimatedSwitcher(
              duration: reduce ? Duration.zero : animation,
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(animation), child: child),
              ),
              child: accent == null
                  ? const SizedBox.shrink(key: ValueKey('none'))
                  : Semantics(
                      key: const ValueKey('clear'),
                      button: true,
                      label: context.l10n.libraryClearFilters,
                      excludeSemantics: true,
                      child: PressableScale(
                        onPressed: onClear,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // iOS `Image(systemName: "xmark").font(.system(size: 11, weight: .bold))`.
                              SfSymbol('xmark', size: 11, weight: FontWeight.w700, color: accent, fallback: CupertinoIcons.xmark),
                              const SizedBox(width: 4),
                              Text(context.l10n.libraryClear, style: IosType.subheadline.semibold.copyWith(color: accent)),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pill of options separated by thin rules on the card colour; once one is chosen only it shows, filled with the
/// theme colour and with a mark to turn it off.
class FilterTagGroup extends StatelessWidget {
  const FilterTagGroup({super.key, required this.group, required this.onSelect});
  final FilterGroup group;
  final ValueChanged<int?> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final chosen = group.selected;
    // iOS animates the group's change (`.snappy(duration: 0.2)`): the other options fold away.
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: ShapeDecoration(
        color: chosen == null ? card : palette.primary,
        shape: StadiumBorder(side: BorderSide(color: palette.onSurface.withValues(alpha: chosen == null ? 0.08 : 0), width: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < group.options.length; i++)
            if (chosen == null || chosen == i) ...[
              if (i > 0 && chosen == null) Container(width: 1, height: 16, color: palette.onSurface.withValues(alpha: 0.12)),
              Semantics(
                button: true,
                selected: chosen == i,
                label: group.options[i],
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // iOS: no haptic on a filter pill.
                  onTap: () => onSelect(chosen == i ? null : i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          group.options[i],
                          style: (chosen == i ? IosType.subheadline.semibold : IosType.subheadline.medium).copyWith(color: chosen == i ? palette.onPrimary : palette.onSurface),
                        ),
                        if (chosen == i) ...[
                          const SizedBox(width: 5),
                          // iOS `.font(.system(size: 9, weight: .heavy))`.
                          SfSymbol('xmark', size: 9, weight: FontWeight.w800, color: palette.onPrimary, fallback: CupertinoIcons.xmark),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
        ],
      ),
      ),
    );
  }
}

/// An empty category's placeholder, inside the list so the header keeps its place.
class EmptyCategoryNote extends StatelessWidget {
  const EmptyCategoryNote({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(CupertinoIcons.tray, size: 15, color: palette.secondaryText),
          const SizedBox(width: 6),
          Text(context.l10n.libraryCategoryEmpty, style: IosType.footnote.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// The pinned header's glass slab (iOS `LibraryPinnedGlass.slab`: `Color.clear.liquidGlass(in:)` in an
/// `UnevenRoundedRectangle` with 22-point bottom corners). One glass piece from the top of the screen through the
/// bar to the header's bottom, with its rim and a defined bottom edge, so the toolbar row and the category row read
/// as a single bar.
class _Slab extends StatelessWidget {
  const _Slab({super.key});

  static const shape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)));

  @override
  Widget build(BuildContext context) => const LiquidGlass(shape: shape, child: SizedBox.expand());
}

/// A fixed-height header that pins under the bar while its section scrolls (iOS `libraryPinnedGlass`): on the page
/// colour while it scrolls with the content; once pinned, one glass slab with 22-point bottom corners rises behind
/// it and the bar above it ([barInset] tall: the status bar and the toolbar row), so the two read as one bar.
/// The scroll view must not clip, so the slab can reach above it.
class PinnedHeaderDelegate extends SliverPersistentHeaderDelegate {
  PinnedHeaderDelegate({required this.height, required this.color, required this.child, this.barInset = 0, this.glass = true});
  final double height;
  final Color color;
  final Widget child;

  /// How far the slab reaches above the header when pinned.
  final double barInset;

  /// Off: a plain solid header (the media library's).
  final bool glass;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final pinned = glass && (shrinkOffset > 0 || overlapsContent);
    if (!glass) return ColoredBox(color: color, child: child);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: pinned ? -barInset : 0,
          bottom: 0,
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              child: pinned
                  ? const _Slab(key: ValueKey('slab'))
                  : ColoredBox(key: const ValueKey('solid'), color: color, child: const SizedBox.expand()),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }

  @override
  bool shouldRebuild(PinnedHeaderDelegate old) =>
      old.height != height || old.color != color || old.child != child || old.barInset != barInset || old.glass != glass;
}

/// SwiftUI's `ContentUnavailableView` on an iPhone: the symbol (secondary, or [iconColor]), a title3-bold title,
/// the description in body, then the actions.
class LibraryUnavailableView extends StatelessWidget {
  const LibraryUnavailableView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.iconColor,
    this.iconWidget,
    this.titleColor,
    this.actions = const [],
    this.iconGap = 27,
    this.messageGap = 4,
  });
  final IconData icon;

  /// Space between the symbol and the title, and between the title and the description. The defaults are the
  /// Library's; the download pages' views sit tighter (`design-reference/ios-sim/set-download-manager`).
  final double iconGap;
  final double messageGap;
  final String title;
  final String? message;
  final Color? iconColor;

  /// Drawn in place of [icon], for SF Symbols CupertinoIcons lacks.
  final Widget? iconWidget;

  /// The title's colour, primary text when null.
  final Color? titleColor;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      // Measured from `design-reference/ios/library-moviestv`: the view's own 20 points on top, a 42-point symbol,
      // 27 to the title, the description larger than body (19.5 points on 24.7-point lines).
      padding: const EdgeInsets.fromLTRB(32, 20, 32, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          iconWidget ?? Icon(icon, size: 42, color: iconColor ?? palette.secondaryText),
          SizedBox(height: iconGap),
          Text(title, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: titleColor ?? palette.onSurface)),
          if (message != null) ...[
            SizedBox(height: messageGap),
            Text(message!, textAlign: TextAlign.center, style: TextStyle(fontSize: 19.5, height: 1.27, color: palette.secondaryText)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
          ],
        ],
      ),
    );
  }
}

/// SF Symbols' `books.vertical` (outlined), which CupertinoIcons lacks: two upright books either side of a shorter
/// one with two bands, and a fourth leaning on them. Traced from `design-reference/ios-sim/library-empty-light`,
/// where the 42-point symbol is about 47 points wide.
class BooksVerticalOutlineIcon extends StatelessWidget {
  const BooksVerticalOutlineIcon({super.key, this.height = 42, required this.color});
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(height * _BooksOutlinePainter.width / _BooksOutlinePainter.height, height),
        painter: _BooksOutlinePainter(color),
      );
}

class _BooksOutlinePainter extends CustomPainter {
  _BooksOutlinePainter(this.color);
  final Color color;

  // The tracing's units: the symbol's box and its stroke.
  static const double width = 288;
  static const double height = 255;
  static const double _stroke = 20;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.height / height);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeJoin = StrokeJoin.round;
    const round = Radius.circular(18);
    // The short book in the middle, between its neighbours' walls, with its two bands.
    canvas.drawRRect(RRect.fromLTRBR(56, 80, 148, 245, const Radius.circular(4)), paint);
    final band = Paint()
      ..color = color
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(82, 112), const Offset(122, 112), band);
    canvas.drawLine(const Offset(82, 213), const Offset(122, 213), band);
    // The left one and the tall one on the right.
    canvas.drawRRect(RRect.fromLTRBR(10, 42, 56, 245, round), paint);
    canvas.drawRRect(RRect.fromLTRBR(148, 10, 203, 245, round), paint);
    // The fourth, its top leaning left onto the third.
    canvas.translate(248, 140);
    canvas.rotate(-0.095);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 40, height: 212), round), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BooksOutlinePainter old) => old.color != color;
}

/// SF Symbols' `book.closed` (outlined) at any height, which CupertinoIcons lacks (its `book` is open): a rounded
/// cover, the spine down its left, the page block along its foot. The drawing's units are 19 by 23 points.
class ClosedBookIcon extends StatelessWidget {
  const ClosedBookIcon({super.key, this.height = 42, required this.color});
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(height * 19 / 23, height), painter: _ClosedBookPainter(color));
}

class _ClosedBookPainter extends CustomPainter {
  const _ClosedBookPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.height / 23);
    const stroke = 1.7;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final r = (Offset.zero & const Size(19, 23)).deflate(stroke / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)), paint);
    final spine = r.left + 4.2;
    final pages = r.bottom - 4.2;
    canvas.drawLine(Offset(spine, r.top), Offset(spine, pages - 2.5), paint);
    canvas.drawPath(
      Path()
        ..moveTo(r.right, pages)
        ..lineTo(spine + 2.5, pages)
        ..quadraticBezierTo(spine, pages, spine, pages + 2.1)
        ..quadraticBezierTo(spine, r.bottom, spine + 2.5, r.bottom),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(spine, pages - 2.5)
        ..quadraticBezierTo(spine, pages, spine + 2.5, pages),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ClosedBookPainter old) => old.color != color;
}

/// J2K's library sheet: Filter, Sort, Display and Categories (iOS `LibraryOptionsSheet`, `CategoriesEditor`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../../domain/library_pins.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../l10n/l10n.dart';
import 'anchored_menu.dart';
import 'library_logic.dart';
import 'library_providers.dart';
import 'library_settings.dart';
import 'library_slider.dart';
import '../../design/widgets/bottom_inset.dart';
import '../recents/library_update/library_updater.dart' show excludedCategoriesKey, includedCategoriesKey;
import '../recents/row_swipe_actions.dart';
import '../settings/library_sections.dart' show LibrarySectionsScreen, librarySectionsProvider;
import '../settings/widgets/settings_controls.dart' show SegmentedCapsule;
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';

/// Opens the sheet. iOS dims the page by a fifth (`design-reference/ios-sim/lib-display-sheet-*`); a tap or a drag
/// that starts on the dimmed page closes it, as a drag down from its top does.
Future<void> showLibraryOptions(BuildContext context) => showLibraryOptionsSheet(context, const LibraryOptionsSheet());

/// Presents a Library options sheet ([LibraryOptionsSheet], or the Anime and Movies & TV one) the way iOS presents
/// `.sheet { ... }.presentationDetents([.medium, .large])`.
Future<void> showLibraryOptionsSheet(BuildContext context, Widget sheet) => showCupertinoModalPopup<void>(
      context: context,
      barrierColor: const Color(0x33000000),
      builder: (context) => sheet,
    );

/// The sheet's segments: Filter, Sort, Display and Categories (iOS `LibraryOptionsSheet.Tab`).
enum LibraryOptionsTab {
  filter,
  sort,
  display,
  categories;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        filter => l10n.libraryOptionsTabFilter,
        sort => l10n.libraryOptionsTabSort,
        display => l10n.libraryOptionsTabDisplay,
        categories => l10n.libraryOptionsTabCategories,
      };
}

/// The sheet's measurements, from `design-reference/ios-sim/lib-display-sheet-light` (points, from the sheet's top).
abstract final class _SheetMetrics {
  /// The medium detent: 448 of the iPhone's 874 points.
  static const heightFraction = 0.513;
  static const grabberTop = 5.0;

  /// The inline title's centre, and where the list starts under it.
  static const titleCenter = 35.0;
  static const header = 67.0;

  /// From the list's top to the segmented control's row, and from that row to the first group.
  static const firstGap = 35.0;
  static const segmentRow = 52.0;
  static const sectionGap = 37.0;

  /// Form rows in the sheet: 50 points, a 26-point card 16 in from the sheet's sides.
  static const row = 50.0;
  static const margin = 16.0;
  static const radius = 26.0;
}

/// J2K's library sheet for Manga (iOS `LibraryOptionsSheet`).
class LibraryOptionsSheet extends StatelessWidget {
  const LibraryOptionsSheet({super.key});

  @override
  Widget build(BuildContext context) => LibraryOptionsFrame(
        tabBuilder: (context, tab, push) => switch (tab) {
          LibraryOptionsTab.filter => const _FilterTab(),
          LibraryOptionsTab.sort => const _SortTab(),
          LibraryOptionsTab.display => _DisplayTab(onOpenSections: () => push(const LibrarySectionsScreen())),
          LibraryOptionsTab.categories => const CategoriesEditor(),
        },
      );
}

/// The sheet itself (iOS: a `NavigationStack` with a `Form`, an inline "Library" title, the segmented control as the
/// form's first row, `.presentationDetents([.medium, .large])`). [tabBuilder] fills the chosen segment; its `push`
/// shows a page inside the sheet.
class LibraryOptionsFrame extends StatefulWidget {
  const LibraryOptionsFrame({super.key, required this.tabBuilder});
  final Widget Function(BuildContext context, LibraryOptionsTab tab, void Function(Widget page) push) tabBuilder;

  @override
  State<LibraryOptionsFrame> createState() => _LibraryOptionsFrameState();
}

class _LibraryOptionsFrameState extends State<LibraryOptionsFrame> {
  LibraryOptionsTab _tab = LibraryOptionsTab.filter;
  double _drag = 0;
  bool _closing = false;

  /// iOS `.presentationDetents([.medium, .large])`: at the large detent the sheet reaches the status bar.
  bool _large = false;
  final _navigator = GlobalKey<NavigatorState>();
  final _list = ScrollController();

  @override
  void dispose() {
    _list.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop();
  }

  /// A drag up from the medium detent goes large; a drag down goes back to medium, or closes the sheet.
  void _dragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_drag < -60 || velocity < -700) {
      setState(() {
        _large = true;
        _drag = 0;
      });
    } else if (_drag > 90 || velocity > 700) {
      if (_large) {
        setState(() {
          _large = false;
          _drag = 0;
        });
      } else {
        _close();
      }
    } else {
      setState(() => _drag = 0);
    }
  }

  /// The system sheet's scroll hand-off: at the medium detent, scrolling the form up first grows the sheet to large
  /// (the form stays at its top meanwhile); at the large detent, pulling down past the form's top shrinks it back.
  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      final delta = n.scrollDelta ?? 0;
      if (!_large && delta > 0) {
        setState(() => _large = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_list.hasClients) _list.jumpTo(_list.position.minScrollExtent);
        });
      }
    } else if (n is OverscrollNotification && n.dragDetails != null && _large && n.overscroll < -6) {
      setState(() => _large = false);
    }
    return false;
  }

  /// Pushes [page] inside the sheet (iOS: the sheet is a `NavigationStack`); the detent stays as it is.
  void _push(Widget page) => _navigator.currentState?.push(YorinPageRoute<void>(builder: (_) => page));

  Widget _root(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final screen = MediaQuery.sizeOf(context);
    return ColoredBox(
      color: palette.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The grabber and the title take the drag that moves the sheet between its detents.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(-screen.height, screen.height)),
            onVerticalDragEnd: _dragEnd,
            child: SizedBox(
              height: _SheetMetrics.header,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                    top: _SheetMetrics.grabberTop,
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: ShapeDecoration(
                        color: dark ? const Color(0xFF616166) : const Color(0xFFB7B7BA),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                  Positioned(
                    top: _SheetMetrics.titleCenter - 11,
                    height: 22,
                    child: Center(
                      child: Semantics(
                        header: true,
                        child: Text(context.l10n.libraryTitle, style: IosType.headline.copyWith(color: palette.onSurface)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListView(
                controller: _list,
                physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                padding: const EdgeInsets.only(top: _SheetMetrics.firstGap, bottom: Spacing.xl).plusBottomInset(context),
                children: [
                  SizedBox(
                    height: _SheetMetrics.segmentRow,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _SheetMetrics.margin * 2),
                      child: Center(
                        child: SegmentedCapsule<LibraryOptionsTab>(
                          value: _tab,
                          options: [for (final t in LibraryOptionsTab.values) (t, t.label(context.l10n))],
                          onChanged: (t) => setState(() => _tab = t),
                        ),
                      ),
                    ),
                  ),
                  widget.tabBuilder(context, _tab, _push),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final medium = screen.height * _SheetMetrics.heightFraction;
    final large = screen.height - top - 10;
    // The keyboard lifts the sheet (its New category field stays visible): it grows to the large detent while the
    // keyboard is up and ends above it.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final typing = keyboard > 0;
    final available = (large - keyboard).clamp(120.0, large);
    final height = typing ? available : ((_large ? large : medium) - _drag).clamp(medium * 0.5, large);
    // iOS 26 sheet: at the medium detent it floats 8 points in from the screen edges with the display's 36-point
    // corners; at the large detent it attaches to the screen's sides and bottom (rounded only at the top).
    final floating = !_large && !typing;
    final sheet = AnimatedPadding(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(floating ? 8 : 0, 0, floating ? 8 : 0, typing ? keyboard : (floating && bottomInset > 0 ? 8 : 0)),
      child: AnimatedContainer(
        duration: _drag == 0 ? const Duration(milliseconds: 280) : Duration.zero,
        curve: Curves.easeOutCubic,
        height: _drag > 0 && !_large && !typing ? medium : height,
        constraints: const BoxConstraints(maxWidth: 640),
        child: ClipRRect(
          borderRadius: floating ? BorderRadius.circular(36) : const BorderRadius.vertical(top: Radius.circular(36)),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: floating || typing,
            child: HeroControllerScope.none(
              child: Navigator(
                key: _navigator,
                onGenerateRoute: (_) => PageRouteBuilder<void>(pageBuilder: (context, _, _) => _root(context)),
              ),
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        // The dimmed page: a tap, or a drag that starts on it, closes the sheet (iOS's dimming view).
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            onPanStart: (_) => _close(),
            child: const SizedBox.expand(),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Transform.translate(offset: Offset(0, _drag > 0 && !_large ? _drag : 0), child: sheet),
        ),
      ],
    );
  }
}

/// An inset group of the sheet's form (iOS 26 `Form` in a sheet): a 26-point card 16 points in, 50-point rows,
/// hairlines inset 16 points from both sides of the card (or from [separatorIndent] at the start), the section
/// gap above it and an optional header and footer.
class OptionsGroup extends StatelessWidget {
  const OptionsGroup({super.key, required this.children, this.header, this.footer, this.separatorIndent = 16});
  final List<Widget> children;
  final String? header;
  final String? footer;
  final double separatorIndent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    return Padding(
      padding: EdgeInsets.fromLTRB(_SheetMetrics.margin, header == null ? _SheetMetrics.sectionGap : 26, _SheetMetrics.margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
              child: SizedBox(
                height: 22,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(header!, style: IosType.headline.copyWith(color: palette.secondaryText)),
                ),
              ),
            ),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: card,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(_SheetMetrics.radius)),
            ),
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(_SheetMetrics.radius),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: EdgeInsetsDirectional.only(start: separatorIndent, end: 16),
                        child: Container(height: 0.5, color: palette.separator),
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Text(footer!, style: IosType.footnote.copyWith(color: palette.secondaryText)),
            ),
        ],
      ),
    );
  }
}

/// A row of the sheet's form: 50 points, 16 in from the card's sides.
class OptionsRow extends StatelessWidget {
  const OptionsRow({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => PressableRow(
        onTap: onTap,
        minHeight: _SheetMetrics.row,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: child,
      );
}

/// A row with a label and a menu picker on the trailing side (SwiftUI's `Picker` in a form).
class PickerRow<T> extends StatelessWidget {
  const PickerRow({super.key, required this.label, required this.value, required this.options, required this.onChanged});
  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final current = options.firstWhere((o) => o.$1 == value, orElse: () => options.first).$2;
    final accent = palette.readableAccent(palette.card(dark: context.isDark));
    // iOS 26 menu picker in a form: the value in the label colour, the up-down chevron in the tint.
    return Builder(
      builder: (anchor) => OptionsRow(
        onTap: () => showAnchoredMenu(
          anchor,
          [
            for (final (v, name) in options) MenuAction(label: name, selected: v == value, onTap: () => onChanged(v)),
          ],
          alignEnd: true,
          width: 240,
        ),
        child: Row(
          children: [
            Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
            Text(current, style: IosType.body.copyWith(color: palette.onSurface)),
            const SizedBox(width: 5),
            Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, weight: 600, color: accent),
          ],
        ),
      ),
    );
  }
}

class OptionsSwitchRow extends StatelessWidget {
  const OptionsSwitchRow({super.key, required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return OptionsRow(
      onTap: () => onChanged(!value),
      child: Row(
        children: [
          Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
          CupertinoSwitch(value: value, activeTrackColor: palette.primary, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _FilterTab extends ConsumerWidget {
  const _FilterTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(librarySettingsProvider);
    final notifier = ref.read(librarySettingsProvider.notifier);
    final f = settings.filters;
    final types = [for (final t in SeriesType.values) if (t != SeriesType.webtoon) t];
    final l10n = context.l10n;
    List<(int, String)> tri(String on, String off) => [(0, l10n.commonOff), (1, on), (2, off)];
    return OptionsGroup(
      children: [
        PickerRow<int>(
          label: l10n.libraryFilterUnread,
          value: f.unread,
          options: [
            (0, l10n.commonOff),
            (1, l10n.libraryFilterUnread),
            (2, l10n.libraryFilterRead),
            (3, l10n.libraryFilterNotStarted),
            (4, l10n.libraryFilterInProgress),
          ],
          onChanged: (v) => notifier.setFilters(f.copyWith(unread: v)),
        ),
        PickerRow<int>(
          label: l10n.libraryFilterDownloaded,
          value: f.downloaded,
          options: tri(l10n.libraryFilterDownloaded, l10n.libraryFilterNotDownloaded),
          onChanged: (v) => notifier.setFilters(f.copyWith(downloaded: v)),
        ),
        PickerRow<int>(
          label: l10n.libraryFilterCompleted,
          value: f.completed,
          options: tri(l10n.libraryFilterCompleted, l10n.libraryFilterOngoing),
          onChanged: (v) => notifier.setFilters(f.copyWith(completed: v)),
        ),
        PickerRow<int>(
          label: l10n.libraryFilterSeriesType,
          value: f.mangaType,
          options: [(0, l10n.commonOff), for (final t in types) (t.rawValue, t.label(l10n))],
          onChanged: (v) => notifier.setFilters(f.copyWith(mangaType: v)),
        ),
        PickerRow<int>(
          label: l10n.libraryFilterBookmarked,
          value: f.bookmarked,
          options: tri(l10n.libraryFilterBookmarked, l10n.libraryFilterNotBookmarked),
          onChanged: (v) => notifier.setFilters(f.copyWith(bookmarked: v)),
        ),
        PickerRow<int>(
          label: l10n.libraryFilterTracked,
          value: f.tracked,
          options: tri(l10n.libraryFilterTracked, l10n.libraryFilterNotTracked),
          onChanged: (v) => notifier.setFilters(f.copyWith(tracked: v)),
        ),
        if (f.activeCount > 0)
          OptionsRow(
            onTap: notifier.clearFilters,
            child: Text(l10n.libraryClearFilters, style: IosType.body.copyWith(color: const Color(0xFFFF3B30))),
          ),
      ],
    );
  }
}

/// `LibrarySort.systemImage`, and the CupertinoIcons glyph drawn while it loads (or off iOS).
(String, IconData) librarySortSymbol(LibrarySort s) => switch (s) {
      LibrarySort.byTitle => ('textformat.abc', CupertinoIcons.textformat_abc),
      LibrarySort.lastRead => ('book', CupertinoIcons.book),
      LibrarySort.latestChapter => ('sparkles', CupertinoIcons.sparkles),
      LibrarySort.unread => ('eye.slash', CupertinoIcons.eye_slash),
      LibrarySort.totalChapters => ('number', CupertinoIcons.number),
      LibrarySort.dateAdded => ('heart', CupertinoIcons.heart),
      LibrarySort.dateFetched => ('calendar', CupertinoIcons.calendar),
      LibrarySort.dragAndDrop => ('arrow.up.arrow.down', CupertinoIcons.arrow_up_arrow_down),
      LibrarySort.personalScore => ('star', CupertinoIcons.star),
    };

/// A sort row's `Label` icon: the SF Symbol at the body size, centred in the label's icon column.
class SortRowIcon extends StatelessWidget {
  const SortRowIcon({super.key, required this.symbol, required this.fallback, required this.color});
  final String symbol;
  final IconData fallback;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 28, child: Center(child: SfSymbol(symbol, size: 17, color: color, fallback: fallback)));
}

class _SortTab extends ConsumerWidget {
  const _SortTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final settings = ref.watch(librarySettingsProvider);
    return OptionsGroup(
      separatorIndent: 54,
      footer: context.l10n.librarySortFooter,
      children: [
            for (final sort in LibrarySort.selectable)
              OptionsRow(
                onTap: () {
                  ref.read(librarySettingsProvider.notifier).pickSort(sort);
                  // Sorts every category again.
                  ref.read(libraryActionsProvider).resetCategorySorts();
                },
                child: Row(
                  children: [
                    // iOS: `Label(title, systemImage:)` in primary (the icon too); the arrow in the button's tint.
                    SortRowIcon(symbol: librarySortSymbol(sort).$1, fallback: librarySortSymbol(sort).$2, color: palette.onSurface),
                    const SizedBox(width: 10),
                    Expanded(child: Text(sort.label(context.l10n), style: IosType.body.copyWith(color: palette.onSurface))),
                    if (settings.sort == sort)
                      Icon(
                        settings.ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down,
                        size: 16,
                        color: palette.readableAccent(palette.card(dark: context.isDark)),
                      ),
                  ],
                ),
              ),
      ],
    );
  }
}

class _DisplayTab extends ConsumerWidget {
  const _DisplayTab({required this.onOpenSections});

  /// Pushes "Library sections" inside the sheet.
  final VoidCallback onOpenSections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final s = ref.watch(librarySettingsProvider);
    final sections = ref.watch(librarySectionsProvider);
    final n = ref.read(librarySettingsProvider.notifier);
    final l10n = context.l10n;
    return Column(
      children: [
        OptionsGroup(
          children: [
            PickerRow<LibraryLayout>(
              label: l10n.libraryLayout,
              value: s.layout,
              options: [for (final l in LibraryLayout.values) (l, l.label(l10n))],
              onChanged: n.setLayout,
            ),
            if (s.layout != LibraryLayout.list)
              // `VStack { Text("Grid size"); Slider(in: 0.6...2, step: 0.1) }` with `square.grid.3x3` and
              // `square.grid.2x2` at the ends: an 88-point row.
              Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.l, 13, Spacing.l, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 22, child: Text(l10n.libraryGridSize, style: IosType.body.copyWith(color: palette.onSurface))),
                    const SizedBox(height: 8),
                    StepSlider(
                      value: s.gridSize,
                      min: 0.6,
                      max: 2,
                      step: 0.1,
                      semanticLabel: l10n.libraryGridSize,
                      minimumLabel: const GridGlyph(columns: 3),
                      maximumLabel: const GridGlyph(columns: 2),
                      onChanged: n.setGridSize,
                    ),
                  ],
                ),
              ),
            // iOS `UnreadBadge.title`.
            PickerRow<int>(
              label: l10n.libraryUnreadBadge,
              value: s.unreadBadge,
              options: [(0, l10n.libraryUnreadBadgeHide), (1, l10n.libraryUnreadBadgeDot), (2, l10n.libraryUnreadBadgeCount)],
              onChanged: n.setUnreadBadge,
            ),
            OptionsSwitchRow(label: l10n.libraryDownloadBadge, value: s.downloadBadge, onChanged: n.setDownloadBadge),
            OptionsSwitchRow(label: l10n.libraryStatusBadge, value: s.statusBadges, onChanged: n.setStatusBadges),
            // Android only (Mihon's Display tab): the source language on covers and the continue-reading button.
            if (defaultTargetPlatform == TargetPlatform.android) ...[
              OptionsSwitchRow(label: l10n.libraryLanguageBadge, value: s.languageBadge, onChanged: n.setLanguageBadge),
              OptionsSwitchRow(label: l10n.libraryContinueButton, value: s.continueButton, onChanged: n.setContinueButton),
            ],
            // iOS `NavigationLink { LibrarySectionsView() } label: { LabeledContent("Library sections", value:) }`.
            OptionsRow(
              onTap: onOpenSections,
              child: Row(
                children: [
                  Expanded(child: Text(l10n.librarySections, style: IosType.body.copyWith(color: palette.onSurface))),
                  Text(sections.summaryIn(l10n), style: IosType.body.copyWith(color: palette.secondaryText)),
                  const SizedBox(width: 8),
                  Icon(CupertinoIcons.chevron_forward, size: 14, weight: 600, color: palette.secondaryText.withValues(alpha: 0.6)),
                ],
              ),
            ),
          ],
        ),
        OptionsGroup(
          header: l10n.libraryOptionsTabCategories,
          children: [
            PickerRow<CategoryLayout>(
              label: l10n.libraryCategoryLayout,
              value: s.categoryLayout,
              options: [for (final l in CategoryLayout.values) (l, l.label(l10n))],
              onChanged: n.setCategoryLayout,
            ),
            OptionsSwitchRow(label: l10n.libraryShowItemCounts, value: s.itemCounts, onChanged: n.setItemCounts),
            PickerRow<bool>(
              label: l10n.libraryCategoryHeader,
              value: s.stickyHeaders,
              options: [(true, l10n.libraryCategoryHeaderStick), (false, l10n.libraryCategoryHeaderScroll)],
              onChanged: n.setStickyHeaders,
            ),
          ],
        ),
      ],
    );
  }
}

/// Create, rename, reorder and delete categories (J2K's category controller; iOS `CategoriesEditor`): one form
/// section titled "Categories", rows that swipe to Delete or Rename, held and dragged to reorder, and the new
/// category field at its end.
class CategoriesEditor extends ConsumerStatefulWidget {
  const CategoriesEditor({super.key, this.editing});

  /// The categories to edit and how; null edits the manga categories.
  final CategoryEditing Function(WidgetRef ref)? editing;

  @override
  ConsumerState<CategoriesEditor> createState() => _CategoriesEditorState();
}

/// A category as [CategoriesEditor] shows it.
typedef EditableCategory = ({int id, String name});

/// What [CategoriesEditor] edits: the manga categories ([CategoryEditing.manga]), or the Anime and Movies & TV ones.
class CategoryEditing {
  const CategoryEditing({
    required this.categories,
    required this.create,
    required this.rename,
    required this.delete,
    required this.reorder,
    this.isTaken,
    this.sectionOf,
    this.setSection,
  });

  final List<EditableCategory> categories;

  /// Whether another category (not [excluding]) already has [name]: the editor then refuses it with "That name is
  /// taken" (iOS media `MediaCategoryNames.validated`). Null: a taken name is quietly ignored, as the Manga library.
  final bool Function(String name, {int? excluding})? isTaken;

  /// Creates [name] (trimmed, not empty, not taken).
  final void Function(String name) create;
  final Future<void> Function(EditableCategory category, String name) rename;
  final void Function(int id) delete;
  final void Function(List<int> ids) reorder;

  /// The media categories' library of a category (`anime`, `movies`, null = both), and moving one; null for the manga
  /// categories. The editor then shows "Show in" beside each name.
  final MediaCategorySection? Function(int id)? sectionOf;
  final void Function(int id, MediaCategorySection? section)? setSection;

  /// The manga categories; a rename carries the update's include and exclude lists over.
  static CategoryEditing manga(WidgetRef ref) {
    final records = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
    final repo = ref.read(categoryRepositoryProvider);
    return CategoryEditing(
      categories: [for (final c in records) if (c.id != null) (id: c.id!, name: c.name)],
      create: repo.create,
      rename: (category, name) async {
        final store = ref.read(settingsStoreProvider).value;
        if (store != null) {
          for (final key in [includedCategoriesKey, excludedCategoriesKey]) {
            final keys = store.get(key);
            final renamed = renamedCategoryKeys(keys, from: category.name, to: name);
            if (!identical(renamed, keys)) await store.set(key, renamed);
          }
        }
        repo.rename(category.id, name);
      },
      delete: repo.delete,
      reorder: repo.reorder,
    );
  }
}

/// "Anime", "Movies & TV" or "Both" for a media category's library (iOS `MediaCategorySections.label`).
String _sectionLabel(BuildContext context, MediaCategorySection? section) => switch (section) {
      MediaCategorySection.anime => context.l10n.libraryModeAnime,
      MediaCategorySection.movies => context.l10n.libraryModeMoviesTV,
      null => context.l10n.mediaCategoryBoth,
    };

/// iOS `LibraryUpdateSettings.renameCategory`: the update's include and exclude lists name categories, so a rename
/// carries them over.
List<String> renamedCategoryKeys(List<String> keys, {required String from, required String to}) {
  if (from == to || !keys.contains(from)) return keys;
  return {for (final k in keys) k == from ? to : k}.toList();
}

class _CategoriesEditorState extends ConsumerState<CategoriesEditor> {
  final _newName = TextEditingController();

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  CategoryEditing get _editing => (widget.editing ?? CategoryEditing.manga)(ref);

  /// iOS `.alert("That name is taken")`.
  Future<void> _refuse() => showCupertinoDialog<void>(
        context: context,
        builder: (context) => YorinAlertDialog(
          title: Text(context.l10n.libraryCategoryNameTaken),
          content: Text(context.l10n.libraryCategoryNameTakenMessage),
          actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonOk))],
        ),
      );

  void _add(List<EditableCategory> categories) {
    final name = _newName.text.trim();
    if (name.isEmpty) return;
    if (_editing.isTaken?.call(name) ?? false) {
      _refuse();
      return;
    }
    if (categories.any((c) => c.name == name)) return;
    _editing.create(name);
    _newName.clear();
    setState(() {});
  }

  Future<void> _rename(EditableCategory category) async {
    final controller = TextEditingController(text: category.name);
    final name = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(context.l10n.libraryRenameCategory),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CupertinoTextField(controller: controller, placeholder: context.l10n.detailsCategoryName, autofocus: true),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(context, controller.text), child: Text(context.l10n.libraryRename)),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || !mounted) return;
    final editing = _editing;
    if (editing.isTaken?.call(name.trim(), excluding: category.id) ?? false) {
      await _refuse();
      return;
    }
    await editing.rename(category, name);
  }

  void _delete(EditableCategory category) => _editing.delete(category.id);

  /// iOS `Picker("Show in")`: Anime, Movies & TV or Both, for a media category.
  void _showIn(BuildContext rowContext, EditableCategory category) {
    final editing = _editing;
    final current = editing.sectionOf?.call(category.id);
    final l10n = context.l10n;
    showYorinMenu(rowContext, [
      for (final (label, section) in [
        (l10n.libraryModeAnime, MediaCategorySection.anime),
        (l10n.libraryModeMoviesTV, MediaCategorySection.movies),
        (l10n.mediaCategoryBoth, null),
      ])
        YorinMenuAction(
          label: label,
          selected: current == section,
          onTap: () => editing.setSection?.call(category.id, section),
        ),
    ]);
  }

  /// The row a hold lifted for a drag, and where the finger went down: a hold released in place opens the row's
  /// context menu (iOS `.contextMenu` beside `.onMove`: Rename, Delete), a hold that moves reorders.
  int? _lifted;
  Offset? _downAt;
  bool _moved = false;

  void _reorderStarted(int index) => _lifted = index;

  void _pointerUp(BuildContext rowContext, EditableCategory category, int index) {
    final lifted = _lifted == index && !_moved;
    _lifted = null;
    _downAt = null;
    if (!lifted) return;
    // After the list has dropped the row back in place.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !rowContext.mounted) return;
      showYorinMenu(rowContext, [
        if (_editing.setSection != null)
          YorinMenuAction(label: context.l10n.mediaCategoryShowIn, icon: CupertinoIcons.eye, symbol: 'eye', onTap: () => _showIn(rowContext, category)),
        YorinMenuAction(label: context.l10n.libraryRename, icon: CupertinoIcons.pencil, symbol: 'pencil', onTap: () => _rename(category)),
        YorinMenuAction(label: context.l10n.commonDelete, icon: CupertinoIcons.trash, symbol: 'trash', destructive: true, onTap: () => _delete(category)),
      ]);
    });
  }

  Widget _row(List<EditableCategory> categories, int i, Color card, Palette palette) {
    final category = categories[i];
    return ReorderableDelayedDragStartListener(
      key: ValueKey(category.id),
      index: i,
      child: Builder(
        builder: (rowContext) => Listener(
          onPointerDown: (e) {
            _downAt = e.position;
            _moved = false;
          },
          onPointerMove: (e) {
            final down = _downAt;
            if (down != null && (e.position - down).distance > 8) _moved = true;
          },
          onPointerUp: (_) => _pointerUp(rowContext, category, i),
          onPointerCancel: (_) {
            _lifted = null;
            _downAt = null;
          },
          child: RowSwipeActions(
        trailing: [
          RowSwipeAction(label: context.l10n.commonDelete, icon: CupertinoIcons.trash, color: CupertinoColors.systemRed, onTap: () => _delete(category)),
          RowSwipeAction(label: context.l10n.libraryRename, icon: CupertinoIcons.pencil, color: CupertinoColors.systemOrange, onTap: () => _rename(category)),
        ],
        child: Container(
          color: card,
          constraints: const BoxConstraints(minHeight: _SheetMetrics.row),
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            children: [
              Icon(CupertinoIcons.folder_fill, size: 18, color: palette.readableAccent(card)),
              const SizedBox(width: 12),
              Expanded(child: Text(category.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface))),
              // iOS: the library it shows in, in secondary text; a tap changes it.
              if (_editing.sectionOf case final sectionOf?)
                Semantics(
                  button: true,
                  label: context.l10n.mediaCategoryShowIn,
                  value: _sectionLabel(context, sectionOf(category.id)),
                  excludeSemantics: true,
                  child: CupertinoButton(
                    padding: const EdgeInsets.only(left: 8),
                    minimumSize: const Size(44, 44),
                    onPressed: () => _showIn(context, category),
                    child: Text(_sectionLabel(context, sectionOf(category.id)), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ),
                ),
            ],
          ),
        ),
      ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final editing = _editing;
    final categories = editing.categories;
    Widget separator() => Padding(
          padding: const EdgeInsetsDirectional.only(start: 46, end: 16),
          child: Container(height: 0.5, color: palette.separator),
        );
    final addRow = Row(
      children: [
        Expanded(
          child: CupertinoTextField(
            controller: _newName,
            placeholder: context.l10n.detailsNewCategory,
            decoration: null,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 14),
            style: IosType.body.copyWith(color: palette.onSurface),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _add(categories),
          ),
        ),
        Semantics(
          button: true,
          label: context.l10n.libraryAddCategory,
          excludeSemantics: true,
          child: CupertinoButton(
            padding: const EdgeInsets.only(right: 8),
            minimumSize: const Size(44, 44),
            onPressed: _newName.text.trim().isEmpty ? null : () => _add(categories),
            child: const Icon(CupertinoIcons.add_circled_solid, size: 24),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(_SheetMetrics.margin, 26, _SheetMetrics.margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 9),
            child: SizedBox(
              height: 22,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(context.l10n.libraryOptionsTabCategories, style: IosType.headline.copyWith(color: palette.secondaryText)),
              ),
            ),
          ),
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(_SheetMetrics.radius),
            child: ColoredBox(
              color: card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (categories.isEmpty) ...[
                    Container(
                      constraints: const BoxConstraints(minHeight: _SheetMetrics.row),
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.folder, size: 18, color: palette.secondaryText),
                          const SizedBox(width: 12),
                          Text(context.l10n.libraryNoCategories, style: IosType.body.copyWith(color: palette.secondaryText)),
                        ],
                      ),
                    ),
                    separator(),
                  ] else ...[
                    ReorderableList(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: categories.length,
                      onReorderStart: _reorderStarted,
                      onReorderItem: (from, to) {
                        final ids = [for (final c in categories) c.id];
                        ids.insert(to, ids.removeAt(from));
                        editing.reorder(ids);
                      },
                      itemBuilder: (context, i) => Column(
                        key: ValueKey(categories[i].id),
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [_row(categories, i, card, palette), separator()],
                      ),
                    ),
                  ],
                  addRow,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
            child: Text(context.l10n.libraryCategoriesHint, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/db/providers.dart' show categoriesProvider, libraryProvider;
import '../data/db/records.dart' show CategoryRecord;
import '../design/adaptive_layout.dart';
import '../design/theme.dart';
import '../design/tokens.dart';
import '../design/widgets/ios_type.dart';
import '../design/widgets/yorin_page_route.dart';
import '../features/library/library_chrome.dart' show modeIcon;
import '../features/library/library_logic.dart' show LibraryLogic;
import '../features/library/library_modes.dart' show LibraryMode, ModeState, modeProvider;
import '../features/library/library_screen.dart' show LibraryScreen;
import '../features/media_library/media_library_state.dart' show mediaLibraryDataProvider, mediaSelectedTabProvider;
import '../features/recents/recents_options.dart' show recentsUpdatesRequestProvider;
import '../l10n/l10n.dart';
import 'shell.dart' show shellTabs, shellTabBadgeProvider;
import 'shell_tabs.dart';

/// Whether the tablet sidebar is shown as an icon rail: null follows the window (a rail below
/// [AdaptiveLayout.sidebarExpandedWidth]), true or false is what the sidebar toggle last chose.
final sidebarCollapsedProvider = NotifierProvider<SidebarCollapsedNotifier, bool?>(SidebarCollapsedNotifier.new);

class SidebarCollapsedNotifier extends Notifier<bool?> {
  @override
  bool? build() => null;

  void set(bool? collapsed) => state = collapsed;
}

/// One category row of the sidebar: its name and the titles in it.
class SidebarCategory {
  const SidebarCategory({required this.id, required this.name, required this.count});
  final int id;
  final String name;
  final int count;
}

/// The categories of the mode's library with their counts, as the sidebar lists them: Manga's stored categories,
/// Anime's and Movies & TV's status categories. Books have none.
final sidebarCategoriesProvider = Provider<List<SidebarCategory>>((ref) {
  final mode = ref.watch(modeProvider).mode;
  if (mode == LibraryMode.manga) {
    final categories = ref.watch(categoriesProvider).value ?? const <CategoryRecord>[];
    final items = ref.watch(libraryProvider).value ?? const [];
    return [
      for (final g in LibraryLogic.group(items, categories))
        if (g.id != CategoryRecord.defaultId) SidebarCategory(id: g.id, name: LibraryLogic.categoryName(g.category), count: g.items.length),
    ];
  }
  if (mode.isMedia) {
    final data = ref.watch(mediaLibraryDataProvider(mode));
    return [for (final t in data.tabs) SidebarCategory(id: t.id, name: t.name, count: t.items.length)];
  }
  return const [];
});

/// The tablet shell (the approved redesign): a persistent sidebar (a mode switch, the tabs, the library's categories
/// with their counts) beside the chosen page, collapsing to an icon rail in a narrow window or with the toggle. The
/// tabs' stacks are the router's branches, so resizing a window keeps where each tab was.
class SidebarShell extends ConsumerStatefulWidget {
  const SidebarShell({super.key, required this.shell, required this.visible, required this.onSelect, required this.onOpenDownloads});

  final StatefulNavigationShell shell;
  final List<RootTab> visible;
  final void Function(RootTab tab) onSelect;
  final VoidCallback onOpenDownloads;

  @override
  ConsumerState<SidebarShell> createState() => _SidebarShellState();
}

class _SidebarShellState extends ConsumerState<SidebarShell> {
  /// The rail follows the collapse: it shows only once the sidebar has left (the two never overlap) and goes before
  /// the sidebar comes back. With reduced motion there is no animation.
  bool _railShown = false;
  bool? _seen;
  Timer? _timer;

  static const _collapse = Duration(milliseconds: 220);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sync(bool collapsed, bool reduceMotion) {
    if (_seen == collapsed) return;
    final first = _seen == null;
    _seen = collapsed;
    _timer?.cancel();
    if (!collapsed) {
      _railShown = false;
    } else if (first || reduceMotion) {
      _railShown = true;
    } else {
      _railShown = false;
      _timer = Timer(_collapse + const Duration(milliseconds: 20), () {
        if (mounted) setState(() => _railShown = true);
      });
    }
  }

  void _openCategory(int id) {
    widget.onSelect(RootTab.library);
    final mode = ref.read(modeProvider).mode;
    if (mode.isMedia) {
      ref.read(mediaSelectedTabProvider(mode).notifier).select(id);
      return;
    }
    final navigator = widget.shell.route.branches[RootTab.library.branch].navigatorKey.currentState;
    navigator?.popUntil((route) => route.isFirst);
    navigator?.push(YorinPageRoute<void>(builder: (_) => LibraryScreen(categoryId: id)));
  }

  void _openUpdates() {
    widget.onSelect(RootTab.recents);
    ref.read(recentsUpdatesRequestProvider.notifier).request();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final width = MediaQuery.sizeOf(context).width;
    final collapsed = ref.watch(sidebarCollapsedProvider) ?? width < AdaptiveLayout.sidebarExpandedWidth;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _sync(collapsed, reduceMotion);
    return Row(
      children: [
        AnimatedContainer(
          duration: reduceMotion ? Duration.zero : _collapse,
          curve: Curves.easeOutCubic,
          width: collapsed ? AdaptiveLayout.railWidth : AdaptiveLayout.sidebarWidth,
          // The full sidebar is laid out at its own width and clipped while the column narrows.
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: _railShown ? AdaptiveLayout.railWidth : AdaptiveLayout.sidebarWidth,
              maxWidth: _railShown ? AdaptiveLayout.railWidth : AdaptiveLayout.sidebarWidth,
              child: AnimatedOpacity(
                duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                opacity: 1,
                child: TabletSidebar(
            current: RootTab.values[widget.shell.currentIndex],
            visible: widget.visible,
            collapsed: _railShown,
            onToggle: () => ref.read(sidebarCollapsedProvider.notifier).set(!collapsed),
            onSelect: widget.onSelect,
            onUpdates: _openUpdates,
            onCategory: _openCategory,
            onOpenDownloads: widget.onOpenDownloads,
          ),
              ),
            ),
          ),
        ),
        Container(width: 0.5, color: palette.separator),
        Expanded(child: widget.shell),
      ],
    );
  }
}

/// The sidebar column: [collapsed] draws the icon rail.
class TabletSidebar extends ConsumerWidget {
  const TabletSidebar({
    super.key,
    required this.current,
    required this.visible,
    required this.collapsed,
    required this.onToggle,
    required this.onSelect,
    required this.onUpdates,
    required this.onCategory,
    required this.onOpenDownloads,
  });

  /// The tab on show.
  final RootTab current;
  final List<RootTab> visible;
  final bool collapsed;
  final VoidCallback onToggle;
  final void Function(RootTab tab) onSelect;
  final VoidCallback onUpdates;
  final void Function(int categoryId) onCategory;
  final VoidCallback onOpenDownloads;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final modes = ref.watch(modeProvider);
    final mode = modes.mode;
    final categories = ref.watch(sidebarCategoriesProvider);
    final l10n = context.l10n;

    Widget row({
      required IconData icon,
      required String title,
      required bool selected,
      required VoidCallback onTap,
      int badge = 0,
    }) {
      final tint = selected ? CupertinoColors.white : palette.onSurface;
      return Semantics(
        button: true,
        selected: selected,
        label: title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: collapsed ? 14 : 14, vertical: 2),
            height: collapsed ? 48 : 40,
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 12),
            decoration: BoxDecoration(color: selected ? palette.primary : null, borderRadius: BorderRadius.circular(collapsed ? 12 : 10)),
            child: collapsed
                ? Center(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(icon, size: 22, color: selected ? CupertinoColors.white : palette.secondaryText),
                        if (badge > 0) Positioned(right: -4, top: -3, child: Container(width: 9, height: 9, decoration: const BoxDecoration(color: CupertinoColors.systemRed, shape: BoxShape.circle))),
                      ],
                    ),
                  )
                : Row(
                    children: [
                      Icon(icon, size: 20, color: selected ? CupertinoColors.white : palette.secondaryText),
                      const SizedBox(width: 12),
                      Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: tint))),
                      if (badge > 0) Text('$badge', style: IosType.subheadline.copyWith(color: selected ? CupertinoColors.white : palette.secondaryText)),
                    ],
                  ),
          ),
        ),
      );
    }

    Widget header(String text) =>
        Text(text.toUpperCase(), style: IosType.caption.semibold.copyWith(color: palette.secondaryText, letterSpacing: 0.6));

    final toggle = Semantics(
      button: true,
      label: collapsed ? l10n.libraryShowSidebar : l10n.libraryHideSidebar,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: SizedBox(width: 40, height: 40, child: Icon(CupertinoIcons.sidebar_left, size: 22, color: palette.primary)),
      ),
    );

    final tabs = <Widget>[
      for (final tab in visible.where((t) => t != RootTab.settings))
        if (tab == RootTab.recents) ...[
          row(
            icon: shellTabs[tab.branch].forMode(mode).activeIcon,
            title: shellTabs[tab.branch].forMode(mode).label(l10n),
            selected: current == tab,
            onTap: () => onSelect(tab),
          ),
          row(icon: CupertinoIcons.bell, title: l10n.coreTabUpdates, selected: false, onTap: onUpdates),
        ] else
          row(
            icon: shellTabs[tab.branch].forMode(mode).activeIcon,
            title: shellTabs[tab.branch].forMode(mode).label(l10n),
            selected: current == tab,
            badge: ref.watch(shellTabBadgeProvider(tab)),
            onTap: () => onSelect(tab),
          ),
      row(icon: CupertinoIcons.arrow_down_to_line, title: l10n.libraryDownloads, selected: false, onTap: onOpenDownloads),
      row(
        icon: shellTabs[RootTab.settings.branch].activeIcon,
        title: shellTabs[RootTab.settings.branch].label(l10n),
        selected: current == RootTab.settings,
        badge: ref.watch(shellTabBadgeProvider(RootTab.settings)),
        onTap: () => onSelect(RootTab.settings),
      ),
    ];

    return ColoredBox(
      color: palette.background,
      child: SafeArea(
        right: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(collapsed ? 18 : 22, 10, collapsed ? 18 : 12, 8),
              child: collapsed
                  ? Align(alignment: Alignment.centerLeft, child: toggle)
                  : Row(
                      children: [
                        Expanded(child: Text('Yorin', style: IosType.title2.bold.copyWith(color: palette.onSurface))),
                        toggle,
                      ],
                    ),
            ),
            if (modes.switchable)
              collapsed
                  ? _railMode(context, ref, modes, mode)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 0, 6), child: header(l10n.librarySidebarModeHeader)),
                          CupertinoSlidingSegmentedControl<int>(
                            groupValue: modes.visible.indexOf(mode),
                            children: {
                              for (var i = 0; i < modes.visible.length; i++)
                                i: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(modes.visible[i].label(l10n), style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
                                  ),
                                ),
                            },
                            onValueChanged: (i) {
                              if (i != null) ref.read(modeProvider.notifier).switchTo(modes.visible[i]);
                            },
                          ),
                        ],
                      ),
                    ),
            if (!collapsed) Padding(padding: const EdgeInsets.fromLTRB(26, 8, 20, 4), child: header(l10n.librarySidebarGoToHeader)),
            ...tabs,
            if (!collapsed && categories.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(26, 22, 20, 6),
                child: Text(l10n.libraryCategoriesHeader.toUpperCase(), style: IosType.caption.semibold.copyWith(color: palette.secondaryText, letterSpacing: 0.6)),
              ),
              for (final c in categories)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onCategory(c.id),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(26, 9, 26, 9),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.folder, size: 18, color: palette.secondaryText),
                        const SizedBox(width: Spacing.m),
                        Expanded(child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface))),
                        Text('${c.count}', style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// The rail's mode: a bordered pill with the icon and a short name, and a divider under it.
  Widget _railMode(BuildContext context, WidgetRef ref, ModeState modes, LibraryMode mode) {
    final palette = context.palette;
    final l10n = context.l10n;
    final name = mode == LibraryMode.moviesTV ? l10n.libraryModeRailTV : mode.label(l10n);
    return Column(children: [
      Semantics(
        button: true,
        label: l10n.libraryModeRailLabel(mode.label(l10n)),
        hint: l10n.libraryModeRailHint,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            final i = modes.visible.indexOf(mode);
            ref.read(modeProvider.notifier).switchTo(modes.visible[(i + 1) % modes.visible.length]);
          },
          child: Container(
            width: 56,
            height: 54,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: palette.onSurface.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.onSurface.withValues(alpha: 0.25)),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(modeIcon(mode), size: 17, color: palette.onSurface),
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1, style: IosType.caption2.semibold.copyWith(color: palette.onSurface))),
              ),
            ]),
          ),
        ),
      ),
      Container(height: 0.5, margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), color: palette.separator),
    ]);
  }
}

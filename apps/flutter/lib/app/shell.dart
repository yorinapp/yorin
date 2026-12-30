import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import '../data/downloads/download_providers.dart' show chapterDownloadQueueProvider;
import '../data/settings/settings_providers.dart';
import '../design/theme.dart';
import '../design/widgets/dock_tab_bar.dart';
import '../design/widgets/floating_tab_bar.dart';
import '../design/widgets/glass_tab_bar.dart';
import '../features/browse/browse_mode_stacks.dart';
import '../features/account/account_controller.dart' show accountControllerProvider;
import '../features/account/account_settings_screen.dart' show AccountSettingsScreen;
import '../features/sources/source_health.dart' show sourceHealthProvider;
import '../features/settings/settings_keys.dart';
import '../features/settings/tab_bar_style.dart';
import '../features/library/library_modes.dart' show LibraryMode, modeProvider;
import '../features/library/library_chrome.dart' show modeIcon;
import '../features/library/library_hooks.dart' show libraryHooksProvider;
import '../features/library/library_providers.dart' show librarySelectionProvider;
import '../features/media_show/discover/media_onboarding.dart';
import '../features/onboarding/onboarding_state.dart';
import '../features/search/search_open_signal.dart';
import '../features/tracking/library_tracking/library_tracking_screen.dart' show openLibraryTracking;
import '../features/onboarding/whats_new/whats_new_state.dart';
import '../features/onboarding/whats_new/account_showcase.dart' show AccountSettingsLink;
import 'link_handler.dart';
import 'services/app_intents.dart' show appIntentHandlerProvider;
import 'services/app_intents_channel.dart';
import 'router.dart' show coveringRoutes, dimmingRoutes, sheetRoutes;
import 'shell_navigation.dart';
import 'shell_tabs.dart';
import 'sidebar_shell.dart';
import '../design/adaptive_layout.dart';
import '../features/downloads/downloads_screen.dart' show DownloadsScreen;
import 'tv/is_television.dart';
import 'tv/tv_shell.dart';
import '../design/widgets/yorin_page_route.dart';
import '../l10n/l10n.dart';

/// One tab of the shell, as iOS `RootView.Tab` (title and SF Symbol → Cupertino icon).
class ShellTab {
  const ShellTab(this.title, this.icon, this.activeIcon, this.symbol);
  final String title;
  final IconData icon;
  final IconData activeIcon;

  /// The SF Symbol the native iPhone tab bar shows, as `RootView` does.
  final String symbol;

  /// The tab's name as shown, in the app's language ([title] is the English name the tab is known by).
  String label(L10n l10n) => switch (title) {
        'Library' => l10n.coreTabLibrary,
        'Recents' => l10n.coreTabRecents,
        'Browse' => l10n.coreTabBrowse,
        'Search' => l10n.coreTabSearch,
        'Settings' => l10n.coreTabSettings,
        _ => title,
      };

  /// [symbol]'s outline (Settings › Appearance › Tab icons › Outlined): `clock` for `clock.fill`.
  String get outlineSymbol => symbol.endsWith('.fill') ? symbol.substring(0, symbol.length - 5) : symbol;

  /// The tab as it shows in [mode]: the Library tab's icon follows the mode, as iOS `Tab.systemImage(mode:)` with
  /// `MediaMode.libraryTabImage`.
  ShellTab forMode(LibraryMode mode) {
    if (title != 'Library') return this;
    return switch (mode) {
      LibraryMode.manga => this,
      LibraryMode.anime => const ShellTab(
        'Library',
        CupertinoIcons.play_rectangle,
        CupertinoIcons.play_rectangle_fill,
        'play.rectangle.on.rectangle.fill',
      ),
      LibraryMode.moviesTV => const ShellTab(
        'Library',
        CupertinoIcons.film,
        CupertinoIcons.film_fill,
        'film.stack.fill',
      ),
      LibraryMode.novels => const ShellTab('Library', CupertinoIcons.book, CupertinoIcons.book, 'books.vertical'),
    };
  }
}

const shellTabs = [
  ShellTab('Library', CupertinoIcons.book, CupertinoIcons.book_fill, 'books.vertical.fill'),
  ShellTab('Recents', CupertinoIcons.clock, CupertinoIcons.clock_fill, 'clock.fill'),
  ShellTab('Browse', CupertinoIcons.compass, CupertinoIcons.compass_fill, 'safari.fill'),
  ShellTab('Search', CupertinoIcons.search, CupertinoIcons.search, 'magnifyingglass'),
  ShellTab('Settings', CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill, 'gearshape.fill'),
];

/// The shell around the tabs: the iOS tab bar on phones and tablets, the side menu on Android TV.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final television = ref.watch(isTelevisionProvider).value ?? false;
    // iOS `TVRootView` has no `.mediaOnboarding()`: no onboarding sheet, and no coach for a mode chip the TV lacks.
    if (television) return LinkHandler(child: TvShell(shell: shell));
    final body = PhoneShell(shell: shell);
    // What's new's Set up (iOS `AccountSettingsLink.open`): the Settings tab, then Yorin account on its stack.
    AccountSettingsLink.openInSettingsTab = () async {
      shell.goBranch(RootTab.settings.branch);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final navigator = shell.route.branches[RootTab.settings.branch].navigatorKey.currentState;
      if (navigator == null || !navigator.mounted) return;
      await navigator.push(
        YorinPageRoute<void>(title: navigator.context.l10n.coreYorinAccount, builder: (_) => const AccountSettingsScreen()),
      );
    };
    return LinkHandler(
      child: MediaOnboardingHost(
        // iOS `onboarding.phase == .hidden`: undecided does not count as hidden.
        welcomeHidden: ref.watch(onboardingProvider) == OnboardingPhase.hidden,
        whatsNewShowing: ref.watch(whatsNewProvider) != null,
        // `MediaTabSwitch.request(.library)`, then `requestedRoute = .trackLibrary(nil)` on the Library's stack.
        onTrackLibrary: () async {
          shell.goBranch(RootTab.library.branch);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          final navigator = shell.route.branches[RootTab.library.branch].navigatorKey.currentState;
          if (navigator != null && navigator.mounted) openLibraryTracking(navigator.context);
        },
        // `MediaTabSwitch.request(.browse)`: selects the tab, its stack as it was.
        onStartWatching: () {
          final index = RootTab.browse.branch;
          // A mode switch made while Browse was in the background: Browse opens at that mode's own stack.
          if (shell.currentIndex != index && BrowseModeStacks.instance.openPending()) return;
          shell.goBranch(index);
        },
        child: body,
      ),
    );
  }
}

/// The phone and tablet shell: the real UIKit tab bar (Liquid Glass) on iPhone and iPad, the same look drawn by
/// Flutter everywhere else. The bar hides under covering pages and while the Library is selecting (its batch
/// action bar takes the bar's place, as on iOS). It shows the visible tabs only (Search can be turned off), with
/// `RootView`'s badges.
class PhoneShell extends ConsumerStatefulWidget {
  const PhoneShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends ConsumerState<PhoneShell> {
  StatefulNavigationShell get shell => widget.shell;

  @override
  void initState() {
    super.initState();
    ShellNavigation.activeBranchNavigator = _activeNavigator;
    HardwareKeyboard.instance.addHandler(_keyCommand);
    // Siri and Shortcuts (iOS `AppIntents.swift`): the Runner's intents ask the handler.
    AppIntentsChannel.install(() => ref.read(appIntentHandlerProvider));
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_keyCommand);
    AppIntentsChannel.uninstall();
    if (ShellNavigation.activeBranchNavigator == _activeNavigator) ShellNavigation.activeBranchNavigator = null;
    _collapsed.dispose();
    super.dispose();
  }

  /// The floating tab bar is drawn in (the content is scrolling down); the native bar ignores it.
  final _collapsed = ValueNotifier<bool>(false);

  /// The tab bar style is Floating.
  bool _floating = false;

  /// The tab bar style is Dock (which also draws in on scroll, so [_floating] is set with it).
  bool _dock = false;

  /// How far a list has gone one way since it last turned: the dock reacts only to a deliberate scroll, not to a
  /// thumb settling on the glass.
  double _travel = 0;
  static const _collapseTravel = 40.0;

  /// Draws the floating dock in while a list scrolls down and opens it on the way back up or near the top.
  bool _onScroll(ScrollUpdateNotification notification) {
    if (!_floating || notification.metrics.axis != Axis.vertical) return false;
    final metrics = notification.metrics;
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    if (metrics.pixels <= metrics.minScrollExtent + 8) {
      _travel = 0;
      _collapsed.value = false;
      return false;
    }
    if ((delta > 0) != (_travel > 0)) _travel = 0;
    _travel += delta;
    if (_travel > _collapseTravel) {
      _collapsed.value = true;
      _travel = 0;
    } else if (_travel < -_collapseTravel) {
      _collapsed.value = false;
      _travel = 0;
    }
    return false;
  }

  /// `ShellKeyCommands`: ⌘1… for the visible tabs, ⌘F for Search (Browse when the Search tab is off), ⌘R to update
  /// the library, and Ctrl-⌘1… for the media modes while the mode switch shows.
  bool _keyCommand(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isMetaPressed || keyboard.isAltPressed || keyboard.isShiftPressed) return false;
    final key = event.logicalKey;
    final digit = _digits.indexOf(key);
    if (keyboard.isControlPressed) {
      if (digit < 0) return false;
      final modes = ref.read(modeProvider);
      final mode = LibraryMode.values.where((m) => _modeShortcut(m) == digit + 1).firstOrNull;
      if (!modes.switchable || mode == null || !modes.visible.contains(mode)) return false;
      ref.read(modeProvider.notifier).switchTo(mode);
      return true;
    }
    final visible = RootTab.visible(showSearch: ref.read(boolSettingProvider(AppSettingKeys.showSearchTab)));
    if (digit >= 0 && digit < visible.length) {
      _goTo(visible[digit]);
      return true;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _goTo(visible.contains(RootTab.search) ? RootTab.search : RootTab.browse);
      return true;
    }
    if (key == LogicalKeyboardKey.keyR) {
      final update = ref.read(libraryHooksProvider).updateLibrary;
      if (update != null) unawaited(update());
      return true;
    }
    return false;
  }

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
  ];

  /// `MediaMode.shortcut`.
  static int _modeShortcut(LibraryMode mode) => switch (mode) {
    LibraryMode.manga => 1,
    LibraryMode.anime => 2,
    LibraryMode.moviesTV => 3,
    LibraryMode.novels => 4,
  };

  /// Selects [tab] as the selection binding does (no pop, no scroll).
  void _goTo(RootTab tab) {
    if (tab.branch == shell.currentIndex) return;
    _select(tab);
  }

  NavigatorState? _activeNavigator() => _navigator(shell.currentIndex);

  NavigatorState? _navigator(int branch) => shell.route.branches[branch].navigatorKey.currentState;

  /// A tap on a tab, as `TabView`: another tab selects it; the selected tab pops its stack to the root, and at the
  /// root scrolls its list to the top.
  void _select(RootTab tab) {
    MediaOnboardingHost.tabSelected(context);
    _collapsed.value = false;
    _travel = 0;
    final index = tab.branch;
    final reselect = index == shell.currentIndex;
    // A mode switch made while Browse was in the background: Browse opens at that mode's own stack.
    if (!reselect && index == BrowseModeStacks.branch && BrowseModeStacks.instance.openPending()) return;
    if (!reselect && index == SearchOpenSignal.branch) SearchOpenSignal.instance.opened();
    if (!reselect) {
      // A tab whose stack belongs to a mode that is no longer showing opens at the new mode's root.
      shell.goBranch(index, initialLocation: _staleBranches.remove(index));
      return;
    }
    final navigator = _navigator(index);
    // `TabView`: a re-tap while the pop to the root is still running does nothing; only a later one, at a settled
    // root, scrolls to the top (Settings keeps its scroll position across the pop).
    if (_popping.contains(index)) return;
    if (navigator != null && ShellNavigation.atRoot(navigator)) {
      ShellNavigation.scrollToTop(navigator);
      return;
    }
    final top = navigator == null ? null : ShellNavigation.topRoute(navigator);
    // The pages pushed without a route (every Settings page, global search, a title's details) as well as the
    // router's.
    navigator?.popUntil((route) => route.isFirst);
    shell.goBranch(index, initialLocation: true);
    if (top is TransitionRoute && !top.isFirst) {
      _popping.add(index);
      // `completed` finishes once the departing page's pop transition is over.
      unawaited(top.completed.whenComplete(() => _popping.remove(index)));
      // In case the page is kept (a router page the branch rebuilds): never longer than the transition.
      Timer(top.reverseTransitionDuration + const Duration(milliseconds: 50), () => _popping.remove(index));
    }
  }

  /// The sidebar's Downloads row: the download manager on the Settings tab's stack, where it lives.
  Future<void> _openDownloads() async {
    _select(RootTab.settings);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final navigator = _navigator(RootTab.settings.branch);
    if (navigator == null || !navigator.mounted) return;
    unawaited(navigator.push(YorinPageRoute<void>(title: context.l10n.libraryDownloads, builder: (_) => const DownloadsScreen())));
  }

  /// The tabs whose pop to the root (a re-tap) is still animating.
  final _popping = <int>{};

  /// The tabs whose router pages were opened under another mode, reset to their root when next selected.
  final _staleBranches = <int>{};

  /// `ModePathStore` for Library, Recents and Search: a mode's pages do not stay open under another mode; each
  /// opens at the new mode's root. Browse keeps a stack per mode itself ([BrowseModeStacks]); Settings keeps its
  /// stack. The pages pushed without a route close now; the router's close on the shown tab now, and on another tab
  /// when it is next selected (the router only rewrites the branch on screen).
  void _modeChanged() {
    for (final tab in const [RootTab.library, RootTab.recents, RootTab.search]) {
      final navigator = _navigator(tab.branch);
      navigator?.popUntil((route) => route.settings is Page);
      if (tab.branch == shell.currentIndex) {
        if (navigator != null && !ShellNavigation.atRoot(navigator)) shell.goBranch(tab.branch, initialLocation: true);
      } else if (navigator != null && !ShellNavigation.atRoot(navigator)) {
        _staleBranches.add(tab.branch);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    ref.listen(modeProvider.select((s) => s.mode), (previous, next) {
      if (previous != null && previous != next) _modeChanged();
    });
    final showSearch = ref.watch(boolSettingProvider(AppSettingKeys.showSearchTab));
    // The Search tab turned off while open: Settings, where the switch is.
    ref.listen(boolSettingProvider(AppSettingKeys.showSearchTab), (_, shown) {
      if (!shown && shell.currentIndex == RootTab.search.branch) shell.goBranch(RootTab.settings.branch);
    });
    final selecting = shell.currentIndex == 0 && ref.watch(librarySelectionProvider.select((s) => s.active));
    final mode = ref.watch(modeProvider.select((s) => s.mode));
    final visible = RootTab.visible(showSearch: showSearch);
    final tabs = [for (final tab in visible) shellTabs[tab.branch].forMode(mode)];
    final badges = [for (final tab in visible) ref.watch(shellTabBadgeProvider(tab))];
    final current = RootTab.values[shell.currentIndex];
    final selected = visible.contains(current) ? visible.indexOf(current) : visible.length - 1;
    void onSelect(int i) => _select(visible[i]);
    final startupError = ref.watch(startupErrorProvider);
    // Settings › Appearance › Tab bar: Floating draws Yorin's own dock (tabs and a mode button) everywhere, the native
    // bar on iOS included.
    final tabBarStyle = ref.watch(tabBarStyleProvider);
    _dock = tabBarStyle == TabBarStyle.dock;
    _floating = tabBarStyle == TabBarStyle.floating || _dock;
    // The dock's mode button: the modes that are on, switched as the mode chip switches them.
    final modes = ref.watch(modeProvider);
    final dockModes = modes.switchable
        ? [
            for (final m in modes.visible)
              FloatingDockMode(
                label: m.title,
                icon: modeIcon(m),
                selected: m == modes.mode,
                color: m.tint(palette, dark: context.isDark),
              ),
          ]
        : const <FloatingDockMode>[];
    // Settings › Appearance › Tab icons: the iPhone app's filled SF Symbols, or outlines.
    final outlined = ref.watch(tabBarIconsProvider) == TabBarIcons.outlined;
    final barItems = [
      for (var i = 0; i < tabs.length; i++)
        GlassTabBarItem(
          icon: tabs[i].icon,
          activeIcon: tabs[i].activeIcon,
          label: tabs[i].label(context.l10n),
          badge: badges[i],
          symbol: tabs[i].symbol,
        ),
    ];
    final scaffold = CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: ListenableBuilder(
        listenable: Listenable.merge([coveringRoutes, dimmingRoutes, sheetRoutes]),
        builder: (context, _) => NativeTabBarScaffold(
          items: [
            for (var i = 0; i < tabs.length; i++)
              NativeTabBarItem(
                title: tabs[i].label(context.l10n),
                symbol: outlined ? tabs[i].outlineSymbol : tabs[i].symbol,
                selectedSymbol: outlined ? tabs[i].symbol : null,
                badge: badges[i] > 0 ? '${badges[i]}' : null,
              ),
          ],
          selectedIndex: selected,
          onSelect: onSelect,
          tint: palette.primary,
          brightness: context.isDark ? Brightness.dark : Brightness.light,
          // Under a sheet the bar stays behind its dim, as on iOS: the UIKit bar, above all of Flutter, would cover
          // the sheet, so the same bar drawn by Flutter stands in for it while one is up (a large sheet covers it).
          hidden: coveringRoutes.value > 0 || selecting,
          standIn: sheetRoutes.value > 0,
          dimmed: dimmingRoutes.value > 0,
          native: !_floating,
          // Off iOS the same floating glass bar, drawn by Flutter, over the content with the same inset; or the
          // floating dock everywhere when picked.
          fallbackInset: _dock
              ? DockTabBar.insetFor
              : _floating
                  ? FloatingTabBar.insetFor
                  : GlassTabBar.insetFor,
          fallbackBar: _dock
              ? ValueListenableBuilder<bool>(
                  valueListenable: _collapsed,
                  builder: (context, collapsed, _) => DockTabBar(
                    currentIndex: selected,
                    tint: palette.primary,
                    onTap: onSelect,
                    collapsed: collapsed,
                    items: barItems,
                    modes: dockModes,
                    outlinedIcons: outlined,
                    onModeSelected: (i) => ref.read(modeProvider.notifier).switchTo(modes.visible[i]),
                  ),
                )
              : _floating
              ? ValueListenableBuilder<bool>(
                  valueListenable: _collapsed,
                  builder: (context, collapsed, _) => FloatingTabBar(
                    currentIndex: selected,
                    tint: palette.primary,
                    onTap: onSelect,
                    collapsed: collapsed,
                    items: barItems,
                    modes: dockModes,
                    outlinedIcons: outlined,
                    onModeSelected: (i) => ref.read(modeProvider.notifier).switchTo(modes.visible[i]),
                  ),
                )
              : GlassTabBar(
                  currentIndex: selected,
                  tint: palette.primary,
                  onTap: onSelect,
                  items: barItems,
                  outlinedIcons: outlined,
                ),
          // Always wrapped, so switching the style keeps the tabs' state.
          child: NotificationListener<ScrollUpdateNotification>(onNotification: _onScroll, child: shell),
        ),
      ),
    );
    // A tablet window of regular width: the sidebar shell (iOS `SidebarShell`) in place of the tab bar.
    final padded = AdaptiveLayout.isPadRegular(context) && !_floating
        ? CupertinoPageScaffold(
            backgroundColor: palette.background,
            child: SidebarShell(
              shell: shell,
              visible: visible,
              onSelect: _select,
              onOpenDownloads: _openDownloads,
            ),
          )
        : scaffold;
    // Android's More > Downloaded only: the banner above the app (`AppStateBanners`), the content pushed under it.
    final withBanner = ref.watch(downloadedOnlyActiveProvider)
        ? Column(
            children: [
              const DownloadedOnlyBanner(),
              Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: padded)),
            ],
          )
        : padded;
    if (startupError == null) return withBanner;
    return Stack(
      children: [
        withBanner,
        Positioned(top: 0, left: 0, right: 0, child: StartupErrorBanner(message: startupError)),
      ],
    );
  }
}

/// Downloaded only is on (Android only; the switch is not shown elsewhere, and a value carried in a backup is
/// ignored there).
final downloadedOnlyActiveProvider = Provider<bool>((ref) {
  return defaultTargetPlatform == TargetPlatform.android && ref.watch(boolSettingProvider(AppSettingKeys.downloadedOnly));
});

/// Android's `DownloadedOnlyModeBanner`: the "Downloaded only" label in a bar across the top of the app.
class DownloadedOnlyBanner extends StatelessWidget {
  const DownloadedOnlyBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.palette.primary,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Text(
            context.l10n.settingsDownloadedOnly,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: CupertinoColors.white, decoration: TextDecoration.none),
          ),
        ),
      ),
    );
  }
}

/// `RootView.StartupErrorBanner`: shown when the library database could not be opened; the app then runs on an
/// empty in-memory database so nothing is overwritten.
class StartupErrorBanner extends StatelessWidget {
  const StartupErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        // `.frame(maxWidth: .infinity)`: the text block centred, its lines leading-aligned (SwiftUI's default).
        alignment: Alignment.center,
        color: CupertinoColors.systemRed.withValues(alpha: 0.9),
        child: Text(
          context.l10n.coreLibraryOpenFailed(message),
          style: const TextStyle(fontSize: 13, color: CupertinoColors.white),
        ),
      ),
    );
  }
}

/// `RootView.badge(for:)`: active downloads, unseen recommendations and friend requests on Settings (where the
/// download manager and Friends live); failing library sources on Browse (where Source health is).
final shellTabBadgeProvider = Provider.family<int, RootTab>((ref, tab) {
  switch (tab) {
    case RootTab.settings:
      final queue = ref.watch(chapterDownloadQueueProvider.select((s) => s.value?.queue.length ?? 0));
      final account = ref.watch(accountControllerProvider.select((s) => s.badgeCount));
      return queue + account;
    case RootTab.browse:
      return ref.watch(sourceHealthProvider.select((s) => s.problemCount));
    default:
      return 0;
  }
});

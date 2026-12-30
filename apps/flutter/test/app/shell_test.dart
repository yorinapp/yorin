import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/content_back_swipe.dart';
import 'package:yorin/app/router.dart' show CoveringRoutesObserver, coveringRoutes, dimmingRoutes;
import 'package:yorin/app/shell.dart';
import 'package:yorin/app/shell_navigation.dart';
import 'package:yorin/app/shell_tabs.dart';
import 'package:yorin/app/tv/is_television.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/features/library/library_modes.dart' show LibraryMode, modeProvider;
import 'package:yorin/features/media_show/discover/discover_layout.dart' show DiscoverKeys;
import 'package:yorin/features/settings/general_settings_screen.dart';
import 'package:yorin/features/settings/settings_keys.dart';

/// The shell as iOS `RootView` and `TabView`: the visible tabs, the starting screen, badges, re-tapping the
/// selected tab (pop to the root, then scroll to the top), the content back swipe and the status bar tap.
void main() {
  group('RootTab', () {
    test('Search leaves the bar when the Search tab is off', () {
      expect(RootTab.visible(showSearch: true), RootTab.values);
      expect(RootTab.visible(showSearch: false), [RootTab.library, RootTab.recents, RootTab.browse, RootTab.settings]);
    });

    test('the starting screen falls back to the Library when hidden or unknown', () {
      expect(RootTab.starting(1, showSearch: true), RootTab.recents);
      expect(RootTab.starting(3, showSearch: true), RootTab.search);
      expect(RootTab.starting(3, showSearch: false), RootTab.library);
      expect(RootTab.starting(9, showSearch: true), RootTab.library);
      expect(RootTab.starting(-1, showSearch: true), RootTab.library);
    });

    test('Settings › General offers the startable tabs that show', () {
      String titles(bool showSearch) =>
          GeneralSettingsScreen.startingScreens(showSearch: showSearch).map((o) => o.$2).join(',');
      expect(titles(true), 'Library,Recents,Browse,Search');
      expect(titles(false), 'Library,Recents,Browse');
    });
  });

  group('PhoneShell', () {
    late GlobalKey<NavigatorState> rootKey;
    late List<GlobalKey<NavigatorState>> tabKeys;
    late SettingsStore store;

    Future<GoRouter> pump(WidgetTester tester, {Map<RootTab, int> badges = const {}}) async {
      coveringRoutes.value = 0;
      dimmingRoutes.value = 0;
      rootKey = GlobalKey<NavigatorState>();
      tabKeys = [for (var b = 0; b < 5; b++) GlobalKey<NavigatorState>()];
      final router = GoRouter(
        navigatorKey: rootKey,
        initialLocation: '/b0',
        observers: [CoveringRoutesObserver()],
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) => AppShell(shell: shell),
            branches: [
              for (var b = 0; b < 5; b++)
                StatefulShellBranch(
                  navigatorKey: tabKeys[b],
                  routes: [
                    GoRoute(
                      path: '/b$b',
                      builder: (c, s) => CupertinoPageScaffold(
                        child: ListView(children: [for (var i = 0; i < 80; i++) SizedBox(height: 60, child: Text('root$b row $i'))]),
                      ),
                      routes: [
                        GoRoute(
                          path: 'page',
                          builder: (c, s) => CupertinoPageScaffold(child: Center(child: Text('page$b'))),
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isTelevisionProvider.overrideWith((ref) async => false),
            settingsStoreProvider.overrideWithValue(AsyncData(store)),
            shellTabBadgeProvider.overrideWith((ref, tab) => badges[tab] ?? 0),
          ],
          child: CupertinoApp.router(
            routerConfig: router,
            builder: (context, child) => StatusBarScrollToTop(
              rootNavigator: rootKey,
              child: ContentBackSwipe(rootNavigator: rootKey, child: child!),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    setUp(() {
      store = SettingsStore(MemorySettingsBackend());
      // The mode chip's one-time tip would sit over the tabs.
      unawaited(store.set(DiscoverKeys.chipCoachShown, true));
    });

    Finder tab(String label) => find.descendant(of: find.byType(GlassTabBar), matching: find.text(label));

    void pushPage(int branch, String text) {
      unawaited(tabKeys[branch].currentState!.push(
        CupertinoPageRoute<void>(builder: (_) => CupertinoPageScaffold(child: Center(child: Text(text)))),
      ));
    }

    testWidgets('re-tapping the selected tab pops its stack to the root, as Settings › Sources back to Settings',
        (tester) async {
      await pump(tester);
      await tester.tap(tab('Settings'));
      await tester.pumpAndSettle();
      pushPage(4, 'Sources');
      await tester.pumpAndSettle();
      pushPage(4, 'Repositories');
      await tester.pumpAndSettle();
      expect(find.text('Repositories'), findsOneWidget);
      await tester.tap(tab('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Repositories'), findsNothing);
      expect(find.text('Sources'), findsNothing);
      expect(find.text('root4 row 0'), findsOneWidget);
      expect(ShellNavigation.atRoot(tabKeys[4].currentState!), isTrue);
    });

    testWidgets('a re-tap during the pop to the root does not scroll; a later one at the settled root does',
        (tester) async {
      await pump(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      pushPage(0, 'Details');
      await tester.pumpAndSettle();

      await tester.tap(tab('Library'));
      await tester.pump(const Duration(milliseconds: 100));
      // The page is still leaving: this tap does nothing (TabView), the root keeps its scroll position.
      await tester.tap(tab('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsNothing);
      expect(find.text('root0 row 0'), findsNothing);

      await tester.tap(tab('Library'));
      await tester.pumpAndSettle();
      expect(find.text('root0 row 0'), findsOneWidget);
    });

    testWidgets('re-tapping at the root scrolls the list to the top', (tester) async {
      await pump(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.text('root0 row 0'), findsNothing);

      await tester.tap(tab('Library'));
      await tester.pumpAndSettle();
      expect(find.text('root0 row 0'), findsOneWidget);
    });

    testWidgets('a status bar tap scrolls the front list to the top', (tester) async {
      await pump(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(find.text('root0 row 0'), findsNothing);

      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.statusBar.name,
        SystemChannels.statusBar.codec.encodeMethodCall(const MethodCall('handleScrollToTop')),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(find.text('root0 row 0'), findsOneWidget);
    });

    testWidgets('a rightward swipe from the middle of a pushed page goes back', (tester) async {
      await pump(tester);
      pushPage(0, 'Details');
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);

      // A leftward drag does nothing.
      await tester.dragFrom(const Offset(300, 300), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);

      await tester.timedDragFrom(const Offset(200, 300), const Offset(450, 0), const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsNothing);
      expect(find.text('root0 row 0'), findsOneWidget);
    });

    testWidgets('the Search tab leaves the bar when turned off; Settings takes over if it was open', (tester) async {
      await pump(tester);
      expect(tab('Search'), findsOneWidget);
      await tester.tap(tab('Search'));
      await tester.pumpAndSettle();
      expect(find.text('root3 row 0'), findsOneWidget);

      await store.set(AppSettingKeys.showSearchTab, false);
      await tester.pumpAndSettle();
      expect(tab('Search'), findsNothing);
      expect(find.text('root4 row 0'), findsOneWidget);

      // Bar positions map to the visible tabs: the fourth is now Settings.
      await tester.tap(tab('Recents'));
      await tester.pumpAndSettle();
      expect(find.text('root1 row 0'), findsOneWidget);
    });

    testWidgets('a mode switch made on another tab opens Library at the new mode\'s root (ModePathStore)',
        (tester) async {
      unawaited(store.set(DiscoverKeys.onboarded, true));
      final router = await pump(tester);
      router.go('/b0/page');
      await tester.pumpAndSettle();
      pushPage(0, 'Pageless');
      await tester.pumpAndSettle();
      expect(find.text('Pageless'), findsOneWidget);

      await tester.tap(tab('Recents'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      expect(container.read(modeProvider.notifier).select(LibraryMode.anime), isTrue);
      await tester.pumpAndSettle();

      await tester.tap(tab('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Pageless'), findsNothing);
      expect(find.text('page0'), findsNothing);
      expect(find.text('root0 row 0'), findsOneWidget);
      expect(ShellNavigation.atRoot(tabKeys[0].currentState!), isTrue);
    });

    testWidgets('a mode switch leaves the Settings stack as it was', (tester) async {
      unawaited(store.set(DiscoverKeys.onboarded, true));
      await pump(tester);
      await tester.tap(tab('Settings'));
      await tester.pumpAndSettle();
      pushPage(4, 'Sources');
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(AppShell)));
      container.read(modeProvider.notifier).select(LibraryMode.anime);
      await tester.pumpAndSettle();
      // Settings is the one tab without a stack per mode.
      expect(find.text('Sources'), findsOneWidget);
    });

    testWidgets('Settings and Browse show their badges', (tester) async {
      await pump(tester, badges: {RootTab.settings: 3, RootTab.browse: 2});
      final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
      expect([for (final item in bar.items) item.badge], [0, 0, 2, 0, 3]);
      expect(find.descendant(of: find.byType(GlassTabBar), matching: find.text('3')), findsOneWidget);
    });

    testWidgets('an alert dims the bar in place; a page that hides the bar hides it', (tester) async {
      await pump(tester);
      unawaited(showCupertinoDialog<void>(
        context: tabKeys[0].currentContext!,
        builder: (_) => const CupertinoAlertDialog(title: Text('Alert')),
      ));
      await tester.pumpAndSettle();
      expect(dimmingRoutes.value, 1);
      expect(coveringRoutes.value, 0);
      Navigator.of(tabKeys[0].currentContext!, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      expect(dimmingRoutes.value, 0);

      unawaited(tabKeys[0].currentState!.push(CupertinoPageRoute<void>(
        settings: const RouteSettings(name: tabBarHiddenRouteName),
        builder: (_) => const Center(child: Text('WebView')),
      )));
      await tester.pumpAndSettle();
      expect(coveringRoutes.value, 1);
      tabKeys[0].currentState!.pop();
      await tester.pumpAndSettle();
      expect(coveringRoutes.value, 0);
    });
  });
}

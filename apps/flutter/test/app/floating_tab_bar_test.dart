import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/router.dart' show CoveringRoutesObserver, coveringRoutes, dimmingRoutes;
import 'package:yorin/app/shell.dart';
import 'package:yorin/app/shell_navigation.dart';
import 'package:yorin/app/shell_tabs.dart';
import 'package:yorin/app/tv/is_television.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/widgets/dock_tab_bar.dart';
import 'package:yorin/design/widgets/floating_tab_bar.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/design/widgets/sf_symbol.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart' show DiscoverKeys;
import 'package:yorin/features/settings/settings_keys.dart';
import 'package:yorin/features/settings/settings_providers.dart' show stringSettingProvider;
import 'package:yorin/features/settings/tab_bar_style.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

/// Settings › Appearance › Tab bar: the experimental floating dock (glass tabs and a mode button) in place of the
/// system bar, kept across launches, switched live, with the tabs, badges, re-tap and insets of the native bar.
void main() {
  group('the Tab bar setting', () {
    test('is Native until set, and keeps Floating across a relaunch', () async {
      final backend = MemorySettingsBackend();
      final first = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(backend)))],
      );
      addTearDown(first.dispose);
      expect(first.read(tabBarStyleProvider), TabBarStyle.native);
      await first.read(stringSettingProvider(AppSettingKeys.tabBarStyle).notifier).set(TabBarStyle.floating.name);
      expect(first.read(tabBarStyleProvider), TabBarStyle.floating);

      final relaunched = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(backend)))],
      );
      addTearDown(relaunched.dispose);
      expect(relaunched.read(tabBarStyleProvider), TabBarStyle.floating);
    });

    test('an unknown stored value is Native', () {
      expect(TabBarStyle.fromRaw('liquid'), TabBarStyle.native);
      expect(TabBarStyle.fromRaw('floating'), TabBarStyle.floating);
    });
  });

  group('the Tab icons setting', () {
    test('is iOS (the filled SF Symbols) until set, and keeps Outlined across a relaunch', () async {
      final backend = MemorySettingsBackend();
      final first = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(backend)))],
      );
      addTearDown(first.dispose);
      expect(AppSettingKeys.tabBarIcons.defaultValue, 'native');
      expect(first.read(tabBarIconsProvider), TabBarIcons.native);
      await first.read(stringSettingProvider(AppSettingKeys.tabBarIcons).notifier).set(TabBarIcons.outlined.name);

      final relaunched = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(backend)))],
      );
      addTearDown(relaunched.dispose);
      expect(relaunched.read(tabBarIconsProvider), TabBarIcons.outlined);
      expect(TabBarIcons.fromRaw('glyphs'), TabBarIcons.native);
    });

    test('the outline of a tab symbol drops its .fill', () {
      expect(shellTabs.map((t) => t.outlineSymbol), ['books.vertical', 'clock', 'safari', 'magnifyingglass', 'gearshape']);
      expect(shellTabs[0].forMode(LibraryMode.novels).outlineSymbol, 'books.vertical');
    });
  });

  group('PhoneShell with the floating bar', () {
    late List<GlobalKey<NavigatorState>> tabKeys;
    late SettingsStore store;

    Future<void> pump(WidgetTester tester, {Map<RootTab, int> badges = const {}}) async {
      coveringRoutes.value = 0;
      dimmingRoutes.value = 0;
      tabKeys = [for (var b = 0; b < 5; b++) GlobalKey<NavigatorState>()];
      final router = GoRouter(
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
                        child: ListView(
                          children: [for (var i = 0; i < 80; i++) SizedBox(height: 60, child: Text('root$b row $i'))],
                        ),
                      ),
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
          child: CupertinoApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    setUp(() {
      store = SettingsStore(MemorySettingsBackend());
      unawaited(store.set(DiscoverKeys.chipCoachShown, true));
    });

    Finder tab(String label) => find.descendant(of: find.byType(FloatingTabBar), matching: find.text(label));

    // The whole tab, which stays tappable with its label faded away (the dock draws in while a list scrolls down).
    Finder tabButton(String label) => find.ancestor(of: tab(label), matching: find.byType(GestureDetector)).first;

    // The list's own padding (its rows have it removed).
    double listBottomPadding(WidgetTester tester) =>
        MediaQuery.paddingOf(tester.element(find.byType(ListView).first)).bottom;

    testWidgets('switches live between the native bar and the floating one, with the floating inset', (tester) async {
      await pump(tester);
      expect(find.byType(GlassTabBar), findsOneWidget);
      expect(find.byType(FloatingTabBar), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();

      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.floating.name);
      await tester.pumpAndSettle();
      expect(find.byType(GlassTabBar), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
      // The tabs kept their state through the swap.
      expect(find.text('root0 row 0'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      final viewPadding = MediaQuery.viewPaddingOf(tester.element(find.byType(FloatingTabBar)));
      expect(listBottomPadding(tester), FloatingTabBar.insetFor(viewPadding));
      expect(tester.getSize(find.byType(FloatingTabBar)).height, FloatingTabBar.insetFor(viewPadding));

      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.native.name);
      await tester.pumpAndSettle();
      expect(find.byType(GlassTabBar), findsOneWidget);
      expect(find.byType(FloatingTabBar), findsNothing);
      expect(listBottomPadding(tester), GlassTabBar.insetFor(viewPadding));
    });

    testWidgets('selects tabs, pops a re-tapped tab to its root and then scrolls it to the top', (tester) async {
      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.floating.name);
      await pump(tester);
      await tester.tap(tabButton('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('root4 row 0'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      unawaited(
        tabKeys[4].currentState!.push(
          CupertinoPageRoute<void>(
            builder: (_) => const CupertinoPageScaffold(child: Center(child: Text('Sources'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sources'), findsOneWidget);

      await tester.tap(tabButton('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Sources'), findsNothing);
      expect(ShellNavigation.atRoot(tabKeys[4].currentState!), isTrue);
      expect(find.text('root4 row 0'), findsNothing);

      await tester.tap(tabButton('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('root4 row 0'), findsOneWidget);
    });

    testWidgets('shows the badges', (tester) async {
      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.floating.name);
      await pump(tester, badges: {RootTab.settings: 3, RootTab.browse: 2});
      final bar = tester.widget<FloatingTabBar>(find.byType(FloatingTabBar));
      expect([for (final item in bar.items) item.badge], [0, 0, 2, 0, 3]);
      expect(find.descendant(of: find.byType(FloatingTabBar), matching: find.text('3')), findsOneWidget);
    });

    testWidgets('draws in while scrolling down, next to the mode button, and opens on the way back up', (tester) async {
      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.floating.name);
      await pump(tester);
      final dock = find.byKey(const ValueKey('floatingTabBar.dock'));
      final button = find.byKey(const ValueKey('floatingTabBar.modeButton'));
      final open = tester.getSize(dock);
      final buttonSize = tester.getSize(button);
      expect(open.height, FloatingTabBar.height);
      expect(buttonSize, const Size.square(FloatingTabBar.modeButtonSize));
      final inset = listBottomPadding(tester);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      final shut = tester.getSize(dock);
      expect(shut.height, FloatingTabBar.collapsedHeight);
      expect(shut.width, 5 * FloatingTabBar.collapsedTabWidth + 8);
      // Right next to the mode button, which keeps its size.
      expect(tester.getTopLeft(button).dx - tester.getTopRight(dock).dx, FloatingTabBar.modeGap);
      expect(tester.getSize(button), buttonSize);
      expect(tab('Recents').hitTestable(), findsNothing, reason: 'the labels fade away');
      // The space the content leaves for the bar does not move while it draws in.
      expect(listBottomPadding(tester), inset);

      await tester.drag(find.byType(ListView), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(tester.getSize(dock), open);

      // Still tappable drawn in, and a tab change opens it.
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.getSize(dock), shut);
      await tester.tap(find.descendant(of: find.byType(FloatingTabBar), matching: find.byKey(const ValueKey('tabIcon.clock.fill'))));
      await tester.pumpAndSettle();
      expect(find.text('root1 row 0'), findsOneWidget);
      expect(tester.getSize(dock), open);
    });

    testWidgets('the mode button opens the mode menu, and a row switches the app mode', (tester) async {
      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.floating.name);
      await pump(tester);
      final container = ProviderScope.containerOf(tester.element(find.byType(PhoneShell)));
      expect(container.read(modeProvider).mode, LibraryMode.manga);
      final menu = find.byKey(const ValueKey('floatingTabBar.modeMenu'));
      expect(menu, findsNothing);

      await tester.tap(find.byKey(const ValueKey('floatingTabBar.modeButton')));
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      for (final mode in container.read(modeProvider).visible) {
        expect(find.descendant(of: menu, matching: find.text(mode.title)), findsOneWidget);
      }
      // Above the button, its right edge on the button's.
      final buttonRect = tester.getRect(find.byKey(const ValueKey('floatingTabBar.modeButton')));
      final menuRect = tester.getRect(menu);
      expect(menuRect.bottom, lessThan(buttonRect.top));
      expect(menuRect.right, moreOrLessEquals(buttonRect.right));
      expect(find.descendant(of: menu, matching: find.byIcon(CupertinoIcons.checkmark)), findsOneWidget);

      await tester.tap(find.descendant(of: menu, matching: find.text('Anime')));
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(container.read(modeProvider).mode, LibraryMode.anime);
      expect(store.get(ModeSettingKeys.mode), LibraryMode.anime.rawValue);

      // A tap outside closes it without switching.
      await tester.tap(find.byKey(const ValueKey('floatingTabBar.modeButton')));
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
      await tester.tapAt(const Offset(200, 200));
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      expect(container.read(modeProvider).mode, LibraryMode.anime);
    });

    testWidgets('has no mode button with one mode on', (tester) async {
      await store.set(AppSettingKeys.tabBarStyle, TabBarStyle.floating.name);
      await store.set(ModeSettingKeys.mediaEnabled, false);
      await pump(tester);
      expect(find.byKey(const ValueKey('floatingTabBar.modeButton')), findsNothing);
      expect(find.byKey(const ValueKey('floatingTabBar.dock')), findsOneWidget);
    });
  });

  group('PhoneShell tab icons', () {
    Future<SettingsStore> pumpShell(WidgetTester tester, {required TabBarStyle style, TabBarIcons? icons}) async {
      coveringRoutes.value = 0;
      dimmingRoutes.value = 0;
      final store = SettingsStore(MemorySettingsBackend());
      await store.set(DiscoverKeys.chipCoachShown, true);
      await store.set(AppSettingKeys.tabBarStyle, style.name);
      if (icons != null) await store.set(AppSettingKeys.tabBarIcons, icons.name);
      final router = GoRouter(
        initialLocation: '/b0',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) => AppShell(shell: shell),
            branches: [
              for (var b = 0; b < 5; b++)
                StatefulShellBranch(routes: [GoRoute(path: '/b$b', builder: (c, s) => Text('root$b'))]),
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
            shellTabBadgeProvider.overrideWith((ref, tab) => 0),
          ],
          child: CupertinoApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return store;
    }

    Finder symbols(Type bar) => find.descendant(of: find.byType(bar), matching: find.byType(SfSymbol));

    for (final style in TabBarStyle.values) {
      final bar = switch (style) {
        TabBarStyle.floating => FloatingTabBar,
        TabBarStyle.dock => DockTabBar,
        TabBarStyle.native => GlassTabBar,
      };
      testWidgets('${style.title}: the iPhone app\'s filled symbols by default, the outlines when picked', (tester) async {
        final store = await pumpShell(tester, style: style);
        expect(
          [for (final e in tester.widgetList<SfSymbol>(symbols(bar))) e.name],
          ['books.vertical.fill', 'clock.fill', 'safari.fill', 'magnifyingglass', 'gearshape.fill'],
        );
        expect(tester.widget<SfSymbol>(symbols(bar).first).weight, TabBarIcon.symbolWeight);

        await store.set(AppSettingKeys.tabBarIcons, TabBarIcons.outlined.name);
        await tester.pumpAndSettle();
        expect(symbols(bar), findsNothing);
        // The selected tab (Library) filled, the others outlined.
        Finder icon(IconData data) => find.descendant(of: find.byType(bar), matching: find.byIcon(data));
        // The Dock's mode orb shows the manga icon too.
        expect(icon(CupertinoIcons.book_fill), style == TabBarStyle.dock ? findsNWidgets(2) : findsOneWidget);
        expect(icon(CupertinoIcons.clock), findsOneWidget);
        expect(icon(CupertinoIcons.gear_alt), findsOneWidget);
        expect(icon(CupertinoIcons.clock_fill), findsNothing);
      });
    }

    testWidgets('the system bar gets the outline symbols, the filled one when selected', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final configs = <Map<Object?, Object?>>[];
      const channel = MethodChannel('yorin_native_chrome/tab_bar');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'configure') configs.add(call.arguments as Map<Object?, Object?>);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      List<Object?> items() => configs.last['items']! as List<Object?>;

      final store = await pumpShell(tester, style: TabBarStyle.native);
      expect((items().first! as Map)['symbol'], 'books.vertical.fill');
      expect((items().first! as Map)['selectedSymbol'], isNull);

      await store.set(AppSettingKeys.tabBarIcons, TabBarIcons.outlined.name);
      await tester.pumpAndSettle();
      expect([for (final i in items()) (i! as Map)['symbol']], ['books.vertical', 'clock', 'safari', 'magnifyingglass', 'gearshape']);
      expect((items()[1]! as Map)['selectedSymbol'], 'clock.fill');

      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('NativeTabBarScaffold on iOS', () {
    testWidgets('removes the native bar while the floating bar is picked and adds it back after', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final calls = <String>[];
      const channel = MethodChannel('yorin_native_chrome/tab_bar');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

      Widget scaffold({required bool native}) => CupertinoApp(
        home: NativeTabBarScaffold(
          native: native,
          items: const [NativeTabBarItem(title: 'Library', symbol: 'books.vertical.fill')],
          selectedIndex: 0,
          onSelect: (_) {},
          fallbackInset: (viewPadding) => 80,
          fallbackBar: const SizedBox(key: ValueKey('fallback'), height: 80),
          child: const Text('content'),
        ),
      );

      await tester.pumpWidget(scaffold(native: true));
      expect(calls, ['configure']);
      expect(find.byKey(const ValueKey('fallback')), findsNothing);

      await tester.pumpWidget(scaffold(native: false));
      await tester.pumpAndSettle();
      expect(calls.last, 'dispose');
      expect(find.byKey(const ValueKey('fallback')), findsOneWidget);
      expect(MediaQuery.paddingOf(tester.element(find.text('content'))).bottom, 80);

      await tester.pumpWidget(scaffold(native: true));
      await tester.pumpAndSettle();
      expect(calls.last, 'configure');
      expect(find.byKey(const ValueKey('fallback')), findsNothing);

      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/router.dart' show CoveringRoutesObserver, coveringRoutes, sheetRoutes;
import 'package:yorin/app/shell_navigation.dart' show ShellNavigation;
import 'package:yorin/design/widgets/detent_sheet.dart';
import 'package:yorin/app/shell.dart';
import 'package:yorin/app/shell_navigation.dart' show tabBarHiddenRouteName;
import 'package:yorin/app/tv/is_television.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart' show DiscoverPrefs, DiscoverPrefsNotifier, discoverPrefsProvider;

/// The tab bar stays on pages pushed inside a tab (details, every Settings page, Downloads), as SwiftUI's
/// `NavigationLink` keeps it; it hides under what covers the tabs (the reader on the root navigator, sheets and
/// full-screen covers).
void main() {
  late GlobalKey<NavigatorState> rootKey;
  late GlobalKey<NavigatorState> tabKey;

  Future<GoRouter> pump(WidgetTester tester) async {
    coveringRoutes.value = 0;
    sheetRoutes.value = 0;
    rootKey = GlobalKey<NavigatorState>();
    tabKey = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: rootKey,
      initialLocation: '/b0',
      observers: [CoveringRoutesObserver()],
      routes: [
        GoRoute(
          path: '/reader',
          parentNavigatorKey: rootKey,
          builder: (c, s) => const Center(child: Text('reader')),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(shell: shell),
          branches: [
            for (var b = 0; b < 5; b++)
              StatefulShellBranch(
                navigatorKey: b == 0 ? tabKey : null,
                routes: [
                  GoRoute(
                    path: '/b$b',
                    builder: (c, s) => Center(child: Text('root$b')),
                    routes: [
                      GoRoute(
                        path: 'detail',
                        builder: (c, s) => Center(child: Text('detail$b')),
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
          settingsStoreProvider.overrideWith((ref) => Completer<Never>().future),
          // A user past the media onboarding: the mode chip's coach would cover the tab bar until tapped.
          discoverPrefsProvider.overrideWith(_OnboardedPrefs.new),
        ],
        child: CupertinoApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  bool barShown() => find.byType(GlassTabBar).hitTestable().evaluate().isNotEmpty;

  testWidgets('a page pushed inside a tab keeps the tab bar', (tester) async {
    final router = await pump(tester);
    expect(barShown(), isTrue);

    router.push('/b0/detail');
    await tester.pumpAndSettle();
    expect(find.text('detail0'), findsOneWidget);
    expect(coveringRoutes.value, 0);
    expect(barShown(), isTrue);

    // A plain Navigator push in the tab, as the Settings pages and the Library's Downloads are.
    unawaited(tabKey.currentState!.push(CupertinoPageRoute<void>(builder: (_) => const Center(child: Text('pushed')))));
    await tester.pumpAndSettle();
    expect(find.text('pushed'), findsOneWidget);
    expect(coveringRoutes.value, 0);
    expect(barShown(), isTrue);

    tabKey.currentState!.pop();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('root0'), findsOneWidget);
    expect(coveringRoutes.value, 0);
  });

  testWidgets('the reader, a sheet and a full-screen cover hide it until they close', (tester) async {
    final router = await pump(tester);

    router.push('/reader');
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 1);
    router.pop();
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 0);
    expect(barShown(), isTrue);

    unawaited(tabKey.currentState!.push(CupertinoSheetRoute<void>(scrollableBuilder: (_, _) => const Text('sheet'))));
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 1);
    expect(barShown(), isFalse);
    tabKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 0);

    unawaited(
      tabKey.currentState!.push(
        CupertinoPageRoute<void>(fullscreenDialog: true, builder: (_) => const Center(child: Text('cover'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 1);
    expect(barShown(), isFalse);
    tabKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 0);
    expect(barShown(), isTrue);
  });

  testWidgets('a bar-hiding page hides the bar only while on top, as .toolbar(.hidden, for: .tabBar)', (tester) async {
    await pump(tester);
    Future<void> push(String text, {bool hides = false}) async {
      unawaited(
        tabKey.currentState!.push(
          CupertinoPageRoute<void>(
            settings: hides ? const RouteSettings(name: tabBarHiddenRouteName) : null,
            builder: (_) => Center(child: Text(text)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // The batch migration hides the bar; the results pushed over it bring it back.
    await push('batch', hides: true);
    expect(coveringRoutes.value, 1);
    await push('results');
    expect(coveringRoutes.value, 0);
    // Back on the batch migration: hidden again; back at the root: shown.
    tabKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 1);
    tabKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 0);

    // A re-tap pops both at once.
    await push('batch', hides: true);
    await push('results');
    tabKey.currentState!.popUntil((route) => route.isFirst);
    await tester.pumpAndSettle();
    expect(coveringRoutes.value, 0);
  });

  testWidgets('a sheet over the whole app keeps the Flutter bar behind it, as a SwiftUI .sheet over the TabView',
      (tester) async {
    await pump(tester);
    unawaited(
      showDetentSheet<void>(tabKey.currentContext!, builder: (_) => const Center(child: Text('detent'))),
    );
    await tester.pumpAndSettle();
    expect(sheetRoutes.value, 1);
    expect(coveringRoutes.value, 0);
    // Behind the sheet's dim (not hit-testable), but still there.
    expect(find.byType(GlassTabBar), findsOneWidget);
    rootKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(sheetRoutes.value, 0);
    expect(barShown(), isTrue);

    unawaited(showCupertinoModalPopup<void>(
      context: tabKey.currentContext!,
      builder: (_) => const Center(child: Text('popup')),
    ));
    await tester.pumpAndSettle();
    expect(sheetRoutes.value, 1);
    expect(coveringRoutes.value, 0);
    rootKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(sheetRoutes.value, 0);
  });
  testWidgets('a page opened from a sheet goes on the selected tab, which keeps the bar (iOS Route)', (tester) async {
    await pump(tester);
    late BuildContext sheetContext;
    unawaited(showCupertinoModalPopup<void>(
      context: tabKey.currentContext!,
      builder: (context) {
        sheetContext = context;
        return const Center(child: Text('popup'));
      },
    ));
    await tester.pumpAndSettle();
    // From the sheet: the selected tab's stack, not the root navigator above the tabs.
    expect(ShellNavigation.tabNavigator(sheetContext), same(tabKey.currentState));
    // From a tab's page: that tab's navigator.
    expect(ShellNavigation.tabNavigator(tabKey.currentContext!), isNot(same(rootKey.currentState)));
    final navigator = ShellNavigation.tabNavigator(sheetContext);
    Navigator.of(sheetContext).pop();
    unawaited(navigator.push(CupertinoPageRoute<void>(builder: (_) => const Center(child: Text('grid')))));
    await tester.pumpAndSettle();
    expect(find.text('grid'), findsOneWidget);
    expect(coveringRoutes.value, 0);
    expect(barShown(), isTrue);
  });
}

class _OnboardedPrefs extends DiscoverPrefsNotifier {
  @override
  DiscoverPrefs build() => const DiscoverPrefs(onboarded: true, chipCoachShown: true);
}

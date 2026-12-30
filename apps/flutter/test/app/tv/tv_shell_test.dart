import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/shell.dart';
import 'package:yorin/app/tv/is_television.dart';
import 'package:yorin/app/tv/tv_pages.dart';
import 'package:yorin/app/tv/tv_section.dart';
import 'package:yorin/app/tv/tv_shell.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/tv/tv_state.dart';

/// A page of a branch: two cards side by side; the first opens a detail page in the branch.
Widget page(int branch) => Builder(
      builder: (context) => Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final i in [0, 1])
              SizedBox(
                width: 120,
                height: 160,
                child: TvFocusable(
                  semanticLabel: 'b$branch-$i',
                  onSelect: i == 0 ? () => context.go('/b$branch/detail') : null,
                  child: Text('b$branch-$i'),
                ),
              ),
          ],
        ),
      ),
    );

GoRouter testRouter() => GoRouter(
      initialLocation: '/b0',
      routes: [
        // A root route over the shell, as the reader and the player are.
        GoRoute(
          path: '/reader',
          builder: (c, s) => const Center(
            child: SizedBox(width: 120, height: 160, child: TvFocusable(semanticLabel: 'reader', child: Text('reader'))),
          ),
        ),
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => AppShell(shell: shell),
          branches: [
            for (var b = 0; b < 5; b++)
              StatefulShellBranch(routes: [
                GoRoute(
                  path: '/b$b',
                  builder: (c, s) => page(b),
                  routes: [
                    GoRoute(
                      path: 'detail',
                      builder: (c, s) => Center(
                        child: SizedBox(
                          width: 120,
                          height: 160,
                          child: TvFocusable(semanticLabel: 'detail$b', child: Text('detail$b')),
                        ),
                      ),
                    ),
                  ],
                ),
              ]),
          ],
        ),
      ],
    );

/// A TV page of the shell test: two cards side by side, as `page` is for a branch.
Widget tvPage(String name) => Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final i in [0, 1])
            SizedBox(
              width: 120,
              height: 160,
              child: TvFocusable(semanticLabel: '$name-$i', child: Text('$name-$i')),
            ),
        ],
      ),
    );

final searchScopes = <SearchScope>[];

Future<GoRouter> pumpShell(
  WidgetTester tester, {
  required bool television,
  List<TvSection> sections = TvSection.values,
}) async {
  searchScopes.clear();
  final router = testRouter();
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        isTelevisionProvider.overrideWith((ref) async => television),
        // The settings store never opens: the mode switches keep their defaults.
        settingsStoreProvider.overrideWith((ref) => Completer<Never>().future),
        tvSectionsProvider.overrideWithValue(sections),
        tvPageBuilderProvider.overrideWithValue((section, scope) {
          if (!section.isTvPage) return null;
          if (section == TvSection.search) searchScopes.add(scope);
          return tvPage('t-${section.name}');
        }),
      ],
      child: CupertinoApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

String? focused() {
  final node = FocusManager.instance.primaryFocus;
  return node?.context?.findAncestorWidgetOfExactType<TvFocusable>()?.semanticLabel ?? node?.debugLabel;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

Future<bool> back(WidgetTester tester) async {
  // ignore: invalid_use_of_protected_member
  final handled = await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return handled;
}

bool shows(String text) => find.text(text).hitTestable().evaluate().isNotEmpty;

void main() {
  testWidgets('phones and tablets keep the iOS tab bar', (tester) async {
    await pumpShell(tester, television: false);
    // The floating glass bar (the Flutter-drawn stand-in for the UIKit bar off iOS), its five tabs as buttons.
    expect(find.byType(GlassTabBar), findsOneWidget);
    for (final tab in shellTabs) {
      expect(find.descendant(of: find.byType(GlassTabBar), matching: find.bySemanticsLabel(tab.title)), findsOneWidget);
    }
    expect(find.byType(TvShell), findsNothing);
  });

  testWidgets('a TV opens on Home, in its page, with the side menu', (tester) async {
    await pumpShell(tester, television: true);
    expect(find.byType(GlassTabBar), findsNothing);
    expect(find.byType(TvShell), findsOneWidget);
    for (final title in ['Home', 'Search', 'Library', 'Anime', 'Movies & TV', 'Manga', 'Sources', 'Settings']) {
      expect(find.bySemanticsLabel(title), findsOneWidget);
    }
    // Home is a TV page, not a branch.
    expect(shows('t-home-0'), isTrue);
    expect(focused(), 't-home-0');
  });

  testWidgets('the D-pad moves through the page, into the menu, along it and back into the page', (tester) async {
    await pumpShell(tester, television: true);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 't-home-1');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(), 't-home-0');

    // Left off the page's edge: the menu, on the current section.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'TvRail home');

    // Down the menu: focusing a section shows it.
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'TvRail search');
    expect(shows('t-search-0'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'TvRail library');
    // Library is a TV page too (the library with its servers row), though its branch stays for deep links.
    expect(shows('t-library-0'), isTrue);

    // Right goes into the page.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 't-library-0');

    // Anime is a TV page: it replaces the Library page, and Right goes into it.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(), 'TvRail anime');
    expect(shows('t-anime-0'), isTrue);
    expect(shows('t-library-0'), isFalse);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focused(), 't-anime-0');
    await press(tester, LogicalKeyboardKey.arrowLeft);

    // The menu stops at its ends.
    await press(tester, LogicalKeyboardKey.arrowDown, 10);
    expect(focused(), 'TvRail settings');
    await press(tester, LogicalKeyboardKey.arrowUp, 10);
    expect(focused(), 'TvRail home');
  });

  testWidgets('select on a menu item enters its page; select on a card opens it', (tester) async {
    await pumpShell(tester, television: true);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown, 7);
    expect(focused(), 'TvRail settings');
    await press(tester, LogicalKeyboardKey.select);
    expect(focused(), 'b4-0');

    await press(tester, LogicalKeyboardKey.select);
    expect(shows('detail4'), isTrue);
  });

  testWidgets('Back closes a page, then goes to the menu, then Home, then leaves', (tester) async {
    await pumpShell(tester, television: true);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown, 7);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.select);
    expect(shows('detail4'), isTrue);

    // A pushed page closes first.
    expect(await back(tester), isTrue);
    expect(shows('detail4'), isFalse);
    expect(shows('b4-0'), isTrue);

    // Then the page hands focus to the menu.
    expect(await back(tester), isTrue);
    expect(focused(), 'TvRail settings');

    // Then the menu returns to Home.
    expect(await back(tester), isTrue);
    expect(focused(), 'TvRail home');
    expect(shows('t-home-0'), isTrue);

    // From Home's menu, Back leaves the app (the system handles it).
    expect(await back(tester), isFalse);
  });

  testWidgets('a link into another branch moves the menu to its section', (tester) async {
    final router = await pumpShell(tester, television: true);
    router.go('/b4');
    await tester.pumpAndSettle();
    expect(shows('b4-0'), isTrue);
    await press(tester, LogicalKeyboardKey.arrowLeft, 3);
    expect(focused(), 'TvRail settings');
  });

  testWidgets('with nothing focused, any arrow finds the page again', (tester) async {
    await pumpShell(tester, television: true);
    FocusManager.instance.primaryFocus?.unfocus(disposition: UnfocusDisposition.scope);
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focused(), 't-home-0');
  });

  testWidgets('a mode that is off leaves the menu', (tester) async {
    await pumpShell(
      tester,
      television: true,
      sections: [for (final s in TvSection.values) if (s != TvSection.anime) s],
    );
    expect(find.bySemanticsLabel('Anime'), findsNothing);
    expect(find.bySemanticsLabel('Movies & TV'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown, 3);
    expect(focused(), 'TvRail moviesTV');
  });

  testWidgets('Search opens on the scope of the section the user was in', (tester) async {
    await pumpShell(tester, television: true);
    // Into Anime's page, back to the menu, up to Search.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown, 3);
    expect(focused(), 'TvRail anime');
    await press(tester, LogicalKeyboardKey.select);
    expect(focused(), 't-anime-0');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowUp, 2);
    expect(focused(), 'TvRail search');
    expect(searchScopes.last, SearchScope.anime);
  });

  testWidgets('Back closes a root page pushed over the shell first, even from the menu', (tester) async {
    final router = await pumpShell(tester, television: true);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focused(), 'TvRail home');
    router.push('/reader');
    await tester.pumpAndSettle();
    expect(shows('reader'), isTrue);

    expect(await back(tester), isTrue);
    expect(shows('reader'), isFalse);
    expect(find.byType(TvShell), findsOneWidget);
  });

  test('off Android the app is never a TV', () async {
    expect(await detectTelevision(platform: TargetPlatform.iOS), isFalse);
    expect(await detectTelevision(platform: TargetPlatform.macOS), isFalse);
  });

  test('on Android the platform channel answers', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
    messenger.setMockMethodCallHandler(platformChannel, (call) async => call.method == 'isTelevision');
    expect(await detectTelevision(platform: TargetPlatform.android), isTrue);

    messenger.setMockMethodCallHandler(platformChannel, (call) async => throw PlatformException(code: 'x'));
    expect(await detectTelevision(platform: TargetPlatform.android), isFalse);

    messenger.setMockMethodCallHandler(platformChannel, (call) async => throw MissingPluginException());
    expect(await detectTelevision(platform: TargetPlatform.android), isFalse);
  });
}

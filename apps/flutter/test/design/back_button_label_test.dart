import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/semantics.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/back_title.dart';
import 'package:yorin/design/widgets/large_title_page.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';

Widget _themed(Widget app) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return YorinTheme(palette: palette, dark: false, child: app);
}

/// The back button's semantics, as XCUITest reads them (label and identifier).
SemanticsData _back(WidgetTester tester) => tester.getSemantics(find.byType(GlassBackButton)).getSemanticsData();

void main() {
  testWidgets('the back button reads the previous page title, identifier BackButton', (tester) async {
    final handle = tester.ensureSemantics();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_themed(CupertinoApp(
      navigatorKey: key,
      navigatorObservers: [BackTitleObserver()],
      home: const LargeTitlePage(title: 'Settings', slivers: [SliverToBoxAdapter(child: Text('Rows'))]),
    )));
    key.currentState!.push(CupertinoPageRoute<void>(
      builder: (_) => const InlineTitlePage(title: 'Video downloads', child: SizedBox()),
    ));
    await tester.pumpAndSettle();
    final data = _back(tester);
    expect(data.label, 'Settings');
    expect(data.identifier, 'BackButton');

    // A page with no titled bar under it reads "Back", as UIKit's back button does.
    key.currentState!.push(CupertinoPageRoute<void>(builder: (_) => const CupertinoPageScaffold(child: SizedBox())));
    await tester.pumpAndSettle();
    key.currentState!.push(CupertinoPageRoute<void>(
      builder: (_) => const InlineTitlePage(title: 'Third', child: SizedBox()),
    ));
    await tester.pumpAndSettle();
    expect(_back(tester).label, 'Back');
    handle.dispose();
  });

  testWidgets('a page pushed over the tabs reads the visible tab page title', (tester) async {
    final handle = tester.ensureSemantics();
    final root = GlobalKey<NavigatorState>();
    final router = GoRouter(
      navigatorKey: root,
      initialLocation: '/library',
      observers: [BackTitleObserver()],
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => shell,
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/library',
                builder: (_, _) => const LargeTitlePage(title: 'Library', slivers: []),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) => const LargeTitlePage(title: 'Settings', slivers: []),
              ),
            ]),
          ],
        ),
        GoRoute(
          path: '/downloads',
          parentNavigatorKey: root,
          builder: (_, _) => const InlineTitlePage(title: 'Downloads', child: SizedBox()),
        ),
      ],
    );
    await tester.pumpWidget(_themed(CupertinoApp.router(routerConfig: router)));
    await tester.pumpAndSettle();
    router.go('/settings');
    await tester.pumpAndSettle();
    router.push('/downloads');
    await tester.pumpAndSettle();
    expect(_back(tester).label, 'Settings');
    expect(_back(tester).identifier, 'BackButton');
    handle.dispose();
  });
}

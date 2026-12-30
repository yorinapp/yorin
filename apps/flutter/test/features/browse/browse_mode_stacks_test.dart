import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/features/browse/browse_mode_stacks.dart';
import 'package:yorin/features/library/library_modes.dart';

/// Three branches, Browse at [BrowseModeStacks.branch], as the app's shell.
GoRouter _router() => GoRouter(
      initialLocation: '/library',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => shell,
          branches: [
            StatefulShellBranch(routes: [GoRoute(path: '/library', builder: (c, s) => const Text('library'))]),
            StatefulShellBranch(routes: [GoRoute(path: '/recents', builder: (c, s) => const Text('recents'))]),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/browse',
                  builder: (c, s) => const Text('browse root'),
                  routes: [GoRoute(path: 'source/:id', builder: (c, s) => Text('source ${s.pathParameters['id']}'))],
                ),
              ],
            ),
          ],
        ),
      ],
    );

void main() {
  testWidgets('a mode switch opens Browse at the new mode\'s stack and keeps the old one', (tester) async {
    final router = _router();
    await tester.pumpWidget(CupertinoApp.router(routerConfig: router));
    final stacks = BrowseModeStacks.instance..attach(router);

    // Manga: open a source in Browse, then go back to the Library.
    router.go('/browse/source/1');
    await tester.pumpAndSettle();
    expect(find.text('source 1'), findsOneWidget);
    router.go('/library');
    await tester.pumpAndSettle();

    // Switch to Movies & TV from the Library: Browse opens at its root.
    stacks.modeChanged(from: LibraryMode.manga, to: LibraryMode.moviesTV, browseShown: false);
    expect(stacks.openPending(), isTrue);
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/browse');

    // Back to Manga while on Browse: the manga stack comes back.
    stacks.modeChanged(from: LibraryMode.moviesTV, to: LibraryMode.manga, browseShown: true);
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/browse/source/1');
    expect(stacks.openPending(), isFalse);
  });
}

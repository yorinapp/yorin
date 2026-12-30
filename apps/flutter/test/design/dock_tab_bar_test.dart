import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/dock_tab_bar.dart';
import 'package:yorin/design/widgets/floating_tab_bar.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';

Widget _app(Widget child) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return YorinTheme(
    palette: palette,
    dark: true,
    child: CupertinoApp(
      debugShowCheckedModeBanner: false,
      theme: cupertinoTheme(palette, dark: true),
      home: CupertinoPageScaffold(child: Align(alignment: Alignment.bottomCenter, child: child)),
    ),
  );
}

const _items = [
  GlassTabBarItem(icon: CupertinoIcons.book, label: 'Library'),
  GlassTabBarItem(icon: CupertinoIcons.clock, label: 'Recents'),
  GlassTabBarItem(icon: CupertinoIcons.compass, label: 'Browse'),
  GlassTabBarItem(icon: CupertinoIcons.search, label: 'Search'),
  GlassTabBarItem(icon: CupertinoIcons.settings, label: 'Settings'),
];

void main() {
  testWidgets('Dock: orb and tabs, a tap selects and expands the pill, the orb opens the mode menu', (tester) async {
    var current = 0;
    var picked = -1;
    late StateSetter set;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return DockTabBar(
              items: _items,
              currentIndex: current,
              onTap: (i) => set(() => current = i),
              modes: const [
                FloatingDockMode(label: 'Manga', icon: CupertinoIcons.book_fill, selected: true, color: Color(0xFF0A84FF)),
                FloatingDockMode(label: 'Anime', icon: CupertinoIcons.play_rectangle_fill, selected: false, color: Color(0xFFFF2D55)),
              ],
              onModeSelected: (i) => picked = i,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dockTabBar.orb')), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.book_fill), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Browse'), findsNothing);

    await tester.tap(find.byIcon(CupertinoIcons.compass));
    await tester.pumpAndSettle();
    expect(current, 2);
    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('Library'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('dockTabBar.orb')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('floatingTabBar.modeMenu')), findsOneWidget);
    await tester.tap(find.text('Anime'));
    await tester.pumpAndSettle();
    expect(picked, 1);

    await expectLater(find.byKey(const ValueKey('dockTabBar.capsule')), matchesGoldenFile('goldens/dock_tab_bar.png'));
  });

  testWidgets('Dock: a swipe on the orb cycles the mode; collapsed keeps the orb and the selected pill', (tester) async {
    var picked = -1;
    var collapsed = false;
    late StateSetter set;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return DockTabBar(
              items: _items,
              currentIndex: 1,
              onTap: (_) {},
              collapsed: collapsed,
              modes: const [
                FloatingDockMode(label: 'Manga', icon: CupertinoIcons.book_fill, selected: true),
                FloatingDockMode(label: 'Anime', icon: CupertinoIcons.play_rectangle_fill, selected: false),
              ],
              onModeSelected: (i) => picked = i,
            );
          },
        ),
      ),
    );
    await tester.fling(find.byKey(const ValueKey('dockTabBar.orb')), const Offset(-80, 0), 800);
    await tester.pumpAndSettle();
    expect(picked, 1);
    set(() => collapsed = true);
    await tester.pumpAndSettle();
    expect(find.text('Recents'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.compass), findsNothing);
    expect(find.byKey(const ValueKey('dockTabBar.orb')), findsOneWidget);
  });
}

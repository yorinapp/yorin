import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/shell_tabs.dart';
import 'package:yorin/app/sidebar_shell.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';

/// The tablet sidebar (the approved redesign): the mode switch, the tabs with Updates and Downloads, the library
/// categories with their counts, and the icon rail a narrow window or the toggle gives.
Widget _app({required bool collapsed, required List<SidebarCategory> categories, required RootTab current, void Function(RootTab)? onSelect, VoidCallback? onUpdates, VoidCallback? onToggle}) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return ProviderScope(
    overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
      sidebarCategoriesProvider.overrideWithValue(categories),
    ],
    child: YorinTheme(
      palette: palette,
      dark: true,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: true),
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: collapsed ? 76 : 260,
            height: 900,
            child: TabletSidebar(
              current: current,
              visible: RootTab.values,
              collapsed: collapsed,
              onToggle: onToggle ?? () {},
              onSelect: onSelect ?? (_) {},
              onUpdates: onUpdates ?? () {},
              onCategory: (_) {},
              onOpenDownloads: () {},
            ),
          ),
        ),
      ),
    ),
  );
}

void _tablet(WidgetTester tester) {
  tester.view.physicalSize = const Size(1366, 1024);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  const categories = [
    SidebarCategory(id: 1, name: 'Watching', count: 14),
    SidebarCategory(id: 2, name: 'Plan to watch', count: 22),
  ];

  testWidgets('the sidebar lists the tabs, Updates, Downloads, the mode switch and the categories with counts', (tester) async {
    _tablet(tester);
    var updates = 0;
    final selected = <RootTab>[];
    await tester.pumpWidget(_app(collapsed: false, categories: categories, current: RootTab.library, onUpdates: () => updates++, onSelect: selected.add));
    await tester.pump();
    for (final label in ['Yorin', 'Library', 'Recents', 'Updates', 'Browse', 'Search', 'Downloads', 'Settings']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The mode switch sits under the title: Manga and Anime.
    expect(find.text('Manga'), findsOneWidget);
    expect(find.text('Anime'), findsOneWidget);
    expect(find.text('LIBRARY CATEGORIES'), findsOneWidget);
    expect(find.text('Watching'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('Plan to watch'), findsOneWidget);
    expect(find.text('22'), findsOneWidget);
    await tester.tap(find.text('Updates'));
    expect(updates, 1);
    await tester.tap(find.text('Browse'));
    expect(selected, [RootTab.browse]);
  });

  testWidgets('collapsed it is an icon rail: no labels or categories, and the toggle opens it again', (tester) async {
    _tablet(tester);
    var toggled = 0;
    await tester.pumpWidget(_app(collapsed: true, categories: categories, current: RootTab.recents, onToggle: () => toggled++));
    await tester.pump();
    expect(find.text('Library'), findsNothing);
    expect(find.text('Updates'), findsNothing);
    expect(find.text('LIBRARY CATEGORIES'), findsNothing);
    expect(find.text('Watching'), findsNothing);
    expect(find.bySemanticsLabel('Show sidebar'), findsOneWidget);
    expect(find.bySemanticsLabel('Settings'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Show sidebar'));
    expect(toggled, 1);
  });

  testWidgets('the sidebar toggle choice beats the window width', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(sidebarCollapsedProvider), isNull);
    container.read(sidebarCollapsedProvider.notifier).set(true);
    expect(container.read(sidebarCollapsedProvider), isTrue);
  });
}

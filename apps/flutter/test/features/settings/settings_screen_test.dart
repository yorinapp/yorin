import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/reader/reader_settings_screen.dart';
import 'package:yorin/features/settings/appearance_settings_screen.dart';
import 'package:yorin/features/settings/settings_destinations.dart';
import 'package:yorin/features/settings/settings_screen.dart';
import 'package:yorin/features/settings/settings_sections.dart';
import 'package:yorin/features/settings/widgets/settings_controls.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';
import 'package:yorin/features/settings/widgets/theme_grid.dart';

/// The app's theme plumbing (as `YorinApp`) around [home], so palette changes show in the subtree.
class _Harness extends ConsumerWidget {
  const _Harness(this.home);
  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsProvider);
    final dark = settings.nightMode == NightMode.dark;
    final palette = (dark ? settings.darkTheme : settings.theme).palette(dark: dark, amoled: settings.amoled);
    return YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: dark),
        home: home,
      ),
    );
  }
}

Palette _palette(WidgetTester tester) => YorinTheme.paletteOf(tester.element(find.byType(CupertinoPageScaffold).last));

Future<SettingsStore> _pump(WidgetTester tester, Widget home, {List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = SettingsStore(MemorySettingsBackend());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store)), ...overrides],
      child: _Harness(home),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

/// Pulls the list down, as on iOS, to show the search field `.searchable` keeps out of sight.
Future<void> _revealSearch(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
  await tester.pumpAndSettle();
}

/// The Settings search field (`.searchable`'s glass capsule).
Finder get _search => find.byKey(const ValueKey('settings.search'));

void main() {
  group('Settings root', () {
    testWidgets('the search field stays hidden until the list is pulled down', (tester) async {
      await _pump(tester, const SettingsScreen());
      expect(_search, findsNothing);
      await _revealSearch(tester);
      expect(_search, findsOneWidget);
    });

    testWidgets('the account row of the plain build says it is unavailable, without a chevron', (tester) async {
      await _pump(tester, const SettingsScreen());
      expect(find.text('Not signed in'), findsOneWidget);
      await tester.tap(find.text('Yorin account'));
      await tester.pumpAndSettle();
      expect(find.text("Yorin account isn't available in this build"), findsOneWidget);
    });

    testWidgets('lists the iOS rows and sections in the iOS order', (tester) async {
      await _pump(tester, const SettingsScreen());
      final titles = [
        'Yorin account',
        'Sources',
        'Incognito mode',
        'Modes',
        'Download manager',
        'Statistics',
        'Send to TV',
        for (final group in SettingsSection.shownGroups(discordAvailable: false))
          for (final section in group) section.title,
        'About',
      ];
      final tops = [for (final title in titles) tester.getTopLeft(find.text(title).first).dy];
      expect(tops, [...tops]..sort(), reason: 'rows are in order');
      expect(find.text('Settings'), findsWidgets);
    });

    testWidgets('incognito mode writes the store', (tester) async {
      final store = await _pump(tester, const SettingsScreen());
      await tester.tap(find.byType(SettingsSwitch).first);
      await tester.pumpAndSettle();
      expect(store.get(SettingKeys.incognitoMode), isTrue);
    });

    testWidgets('search lists matching settings and opens their section', (tester) async {
      await _pump(tester, const SettingsScreen());
      await _revealSearch(tester);
      await tester.enterText(_search, 'pure black');
      await tester.pumpAndSettle();
      expect(find.text('Pure black dark mode'), findsOneWidget);
      expect(find.text('Library'), findsNothing);
      await tester.tap(find.text('Pure black dark mode'));
      await tester.pumpAndSettle();
      expect(find.byType(AppearanceSettingsScreen), findsOneWidget);

      expect(searchSettings('zzz'), isEmpty);
      expect(searchSettings('INCOGNITO').map((m) => m.section), [SettingsSection.general, SettingsSection.security]);
      // iOS `localizedCaseInsensitiveContains` on the raw query: surrounding spaces are not trimmed.
      expect(searchSettings('  INCOGNITO '), isEmpty);
      expect(searchSettings('Theme '), isEmpty);
    });

    testWidgets('search also finds settings on pages outside the sections, as iOS', (tester) async {
      // No registered pages, so the hit's destination opens as the named placeholder: this checks the routing
      // without starting the torrent engine behind the real Torrent streaming page.
      await _pump(
        tester,
        const SettingsScreen(),
        overrides: [settingsPagesProvider.overrideWithValue(const <SettingsDestination, SettingsPageBuilder>{})],
      );
      await _revealSearch(tester);
      await tester.enterText(_search, 'vpn');
      await tester.pumpAndSettle();
      expect(find.text('Only with a VPN'), findsOneWidget);
      expect(find.text('Watching › Torrent streaming'), findsOneWidget);
      await tester.tap(find.text('Only with a VPN'));
      await tester.pumpAndSettle();
      expect(find.text('Torrent streaming'), findsWidgets);
      expect(find.text('Coming in a later phase.'), findsOneWidget);

      expect(searchSettingsPages('magnet').map((e) => e.title), [
        'Torrent streaming',
        'Only with a VPN',
        'Torrent cache',
      ]);
      expect(searchSettingsPages('  '), isEmpty);
    });

    testWidgets('a search with no hits shows the empty state', (tester) async {
      await _pump(tester, const SettingsScreen());
      await _revealSearch(tester);
      await tester.enterText(_search, 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No Results for \u201Czzz\u201D'), findsOneWidget);
    });

    testWidgets('a ported section opens its page', (tester) async {
      // Reader is ported now (it was the placeholder example when this test was written).
      await _pump(tester, const SettingsScreen());
      await tester.tap(find.text('Reader'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderSettingsScreen), findsOneWidget);
      expect(find.text('Coming in a later phase.'), findsNothing);
    });

    testWidgets('an unregistered destination opens a placeholder page', (tester) async {
      await _pump(
        tester,
        const SettingsScreen(),
        overrides: [settingsPagesProvider.overrideWithValue(const <SettingsDestination, SettingsPageBuilder>{})],
      );
      await tester.tap(find.text('Sources'));
      await tester.pumpAndSettle();
      expect(find.text('Coming in a later phase.'), findsOneWidget);
    });
  });

  group('Appearance', () {
    testWidgets('shows every light theme and every dark theme that has a dark variant', (tester) async {
      await _pump(tester, const AppearanceSettingsScreen());
      final previews = tester.widgetList<ThemePreview>(find.byType(ThemePreview)).toList();
      expect(previews.where((p) => !p.dark).map((p) => p.theme), AppTheme.values);
      expect(previews.where((p) => p.dark).map((p) => p.theme), AppTheme.values.where((t) => t.hasDarkVariant));
      expect(previews.where((p) => p.selected).length, 2);
    });

    testWidgets('picking a light theme changes the palette', (tester) async {
      await _pump(tester, const AppearanceSettingsScreen());
      expect(_palette(tester), AppTheme.tachiyomi.palette(dark: false));
      await tester.tap(find.bySemanticsLabel('Lavender'));
      await tester.pumpAndSettle();
      expect(_palette(tester), AppTheme.lavender.palette(dark: false));
      final selected = tester.widgetList<ThemePreview>(find.byType(ThemePreview)).where((p) => p.selected && !p.dark);
      expect(selected.single.theme, AppTheme.lavender);
    });

    testWidgets('dark mode, a dark theme and pure black change the palette', (tester) async {
      await _pump(tester, const AppearanceSettingsScreen());
      await tester.tap(
        find.descendant(of: find.byType(SegmentedCapsule<NightMode>), matching: find.text('Dark')),
      );
      await tester.pumpAndSettle();
      expect(_palette(tester), AppTheme.tachiyomi.palette(dark: true));
      await tester.tap(find.bySemanticsLabel('Tokyo night'));
      await tester.pumpAndSettle();
      expect(_palette(tester), AppTheme.tokyoNight.palette(dark: true));
      // The Glass effects row also carries a switch (Android), so pick the pure black row's.
      await tester.tap(
        find.descendant(
          of: find.ancestor(of: find.text('Pure black dark mode'), matching: find.byType(SettingsSwitchRow)),
          matching: find.byType(SettingsSwitch),
        ),
      );
      await tester.pumpAndSettle();
      expect(_palette(tester).background, const Color(0xFF000000));
    });

    test('preview covers use the iOS card colour', () {
      final light = AppTheme.tachiyomi.palette(dark: false);
      expect(previewCardColor(light, dark: false), Color.lerp(light.background, const Color(0xFFFFFFFF), 0.75));
      final dark = AppTheme.tachiyomi.palette(dark: true);
      final expected = Color.lerp(Color.lerp(dark.background, const Color(0xFFFFFFFF), 0.07), dark.primary, 0.05);
      expect(previewCardColor(dark, dark: true), expected);
    });

    test('the grid fits adaptive columns between 76 and 110 points', () {
      expect(ThemeGrid.itemWidth(300), closeTo((300 - 24) / 3, 0.01));
      expect(ThemeGrid.itemWidth(1000), closeTo((1000 - 120) / 11, 0.01));
      expect(ThemeGrid.itemWidth(160), 110); // One column, capped.
      expect(ThemeGrid.itemWidth(60), 60);
    });
  });
}

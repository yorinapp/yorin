import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/library_filter_groups.dart';
import 'package:yorin/features/library/library_headers.dart';
import 'package:yorin/features/library/library_hooks.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/library/library_options_sheet.dart';
import 'package:yorin/features/library/library_screen.dart';
import 'package:yorin/features/library/library_logic.dart' show LibrarySort;
import 'package:yorin/features/media_library/media_library.dart';

Future<void> _pumpBooks(WidgetTester tester, {required bool canRefresh}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = SettingsStore(MemorySettingsBackend());
  await store.set(ModeSettingKeys.novelsEnabled, true);
  await store.set(ModeSettingKeys.mode, LibraryMode.novels.rawValue);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        libraryProvider.overrideWith((ref) => Stream.value(const [])),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        libraryModeSliversProvider.overrideWithValue({
          LibraryMode.novels: (context, ref) => const [SliverToBoxAdapter(child: Text('No novels yet'))],
        }),
        libraryModeRefreshProvider.overrideWithValue({LibraryMode.novels: (ref) async {}}),
        libraryModeCanRefreshProvider.overrideWithValue({LibraryMode.novels: (ref) => canRefresh}),
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: const LibraryScreen()),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('Books pulls to refresh only once loaded and not empty (iOS .refreshable on the loaded ScrollView)', (tester) async {
    await _pumpBooks(tester, canRefresh: false);
    expect(find.text('No novels yet'), findsOneWidget);
    expect(find.byType(CupertinoSliverRefreshControl, skipOffstage: false), findsNothing);

  });

  testWidgets('Books with novels pulls to refresh', (tester) async {
    await _pumpBooks(tester, canRefresh: true);
    expect(find.text('No novels yet'), findsOneWidget);
    expect(find.byType(CupertinoSliverRefreshControl, skipOffstage: false), findsOneWidget);
  });

  test('sort rows draw the SF Symbols of LibrarySort.systemImage', () {
    expect({for (final s in LibrarySort.values) s: librarySortSymbol(s).$1}, {
      LibrarySort.byTitle: 'textformat.abc',
      LibrarySort.lastRead: 'book',
      LibrarySort.latestChapter: 'sparkles',
      LibrarySort.unread: 'eye.slash',
      LibrarySort.totalChapters: 'number',
      LibrarySort.dateAdded: 'heart',
      LibrarySort.dateFetched: 'calendar',
      LibrarySort.dragAndDrop: 'arrow.up.arrow.down',
      LibrarySort.personalScore: 'star',
    });
    expect([for (final s in MediaLibrarySort.values) mediaSortSymbol(s).$1], ['textformat.abc', 'play.circle', 'heart', 'sparkles']);
  });

  testWidgets('the filter bar fades and scales Clear in, and slides a group that turns on to the front', (tester) async {
    final palette = AppTheme.tachiyomi.palette(dark: false);
    Widget bar(List<FilterGroup> groups, {required bool active}) => YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        home: Align(
          alignment: Alignment.topLeft,
          child: FilterBarRow(
            background: palette.background,
            pills: [for (final g in groups) (g.key, FilterTagGroup(key: ValueKey(g.key), group: g, onSelect: (_) {}))],
            trigger: Object.hashAll([for (final g in groups) (g.key, g.selected)]),
            clearAccent: active ? palette.primary : null,
            onClear: () {},
          ),
        ),
      ),
    );
    const r = FilterGroup('r', ['Unread', 'Read'], null);
    const d = FilterGroup('d', ['Downloaded', 'Not downloaded'], null);
    const dOn = FilterGroup('d', ['Downloaded', 'Not downloaded'], 0);
    await tester.pumpWidget(bar(const [r, d], active: false));
    expect(find.text('Clear'), findsNothing);
    final before = tester.getTopLeft(find.text('Downloaded')).dx;

    await tester.pumpWidget(bar(const [dOn, r], active: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // Mid-way: Clear is fading in and Downloaded has not reached the front yet.
    final clear = tester.widget<FadeTransition>(find.ancestor(of: find.byKey(const ValueKey('clear')), matching: find.byType(FadeTransition)).first);
    expect(clear.opacity.value, inExclusiveRange(0, 1));
    final mid = tester.getTopLeft(find.text('Downloaded')).dx;
    expect(mid, lessThan(before));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Downloaded')).dx, lessThan(mid));
  });
}

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/tablet_title.dart';

Widget _app(Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return ProviderScope(
    overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
    child: YorinTheme(
      palette: palette,
      dark: true,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: true), home: home),
    ),
  );
}

void _tablet(WidgetTester tester) {
  tester.view.physicalSize = const Size(1366, 1024);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('the page pins a bar with the title and Resume once the header has scrolled away', (tester) async {
    _tablet(tester);
    await tester.pumpWidget(_app(
      TabletTitlePage(
        header: TabletTitleHeader(
          backdrop: const SizedBox.shrink(),
          poster: const SizedBox.shrink(),
          title: 'Starfall Academy',
          eyebrow: 'Anime \u00b7 Season 1 of 2',
          meta: '2025 \u00b7 TV',
          synopsis: 'A first-year at a school for star cartographers.',
          actions: const [Text('Resume E5')],
        ),
        pinned: TabletPinnedBar(
          poster: const SizedBox.shrink(),
          title: 'Starfall Academy',
          subtitle: '24 episodes',
          primary: const Text('Resume E5 pinned'),
        ),
        slivers: [SliverToBoxAdapter(child: SizedBox(height: 3000, child: Text('content')))],
      ),
    ));
    await tester.pump();
    expect(find.text('ANIME \u00b7 SEASON 1 OF 2'), findsOneWidget);
    expect(tester.getSize(find.byType(TabletTitleHeader)).height, greaterThanOrEqualTo(394));
    final pinned = find.byType(TabletPinnedBar);
    expect(tester.widget<IgnorePointer>(find.ancestor(of: pinned, matching: find.byType(IgnorePointer)).first).ignoring, isTrue);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<IgnorePointer>(find.ancestor(of: pinned, matching: find.byType(IgnorePointer)).first).ignoring, isFalse);
    expect(find.text('24 episodes'), findsOneWidget);
  });
}

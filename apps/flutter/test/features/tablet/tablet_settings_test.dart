import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/settings/tablet_settings.dart';

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: true);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
      child: YorinTheme(
        palette: palette,
        dark: true,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: true), home: const SettingsRoot()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('on a tablet Settings is a split: the list beside the page, General first', (tester) async {
    await _pump(tester, const Size(1366, 2600));
    // The list (with its rows) and the General page side by side.
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Date format'), findsOneWidget);
    final list = tester.getTopLeft(find.text('Appearance')).dx;
    final page = tester.getTopLeft(find.text('Date format')).dx;
    expect(page, greaterThan(list + 300));
  });

  testWidgets('tapping a row in the list fills the right pane instead of pushing', (tester) async {
    await _pump(tester, const Size(1366, 2600));
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    // The list is still on screen and General's page has gone from the right.
    expect(find.text('Appearance'), findsWidgets);
    expect(find.text('Date format'), findsNothing);
    expect(find.text('Library'), findsWidgets);
    expect(find.text('Sources'), findsOneWidget);
  });

  testWidgets('a phone keeps the plain list', (tester) async {
    await _pump(tester, const Size(402, 2600));
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Date format'), findsNothing);
  });
}

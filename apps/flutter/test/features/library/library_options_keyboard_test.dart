import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/library_options_sheet.dart';

void main() {
  testWidgets('the Library Options sheet ends above the keyboard', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.view.resetViewInsets);
    final palette = AppTheme.tachiyomi.palette(dark: false);
    final container = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: YorinTheme(
          palette: palette,
          dark: false,
          child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: const LibraryOptionsSheet()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    final card = find.byType(ClipRRect).first;
    expect(tester.getRect(card).bottom, greaterThan(850));

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getRect(card).bottom, lessThanOrEqualTo(900 - 320));
    expect(tester.getRect(card).height, greaterThan(300));
  });
}

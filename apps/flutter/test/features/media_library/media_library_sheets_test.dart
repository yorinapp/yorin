import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_library/media_library_sheets.dart';

Future<void> _pump(WidgetTester tester, LibraryMode mode) async {
  tester.view.physicalSize = const Size(430, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: MediaLibraryDisplaySheet(mode: mode)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('Display offers Group anime seasons in the anime library only (iOS MediaLibraryDisplaySheet)', (tester) async {
    await _pump(tester, LibraryMode.anime);
    expect(find.text('Group anime seasons'), findsOneWidget);
    expect(find.text('One card per franchise in the anime library, continuing the season you watched last.'), findsOneWidget);
    expect(find.text('Edit categories'), findsOneWidget);
    await _pump(tester, LibraryMode.moviesTV);
    expect(find.text('Group anime seasons'), findsNothing);
    expect(find.text('Edit categories'), findsOneWidget);
  });
}

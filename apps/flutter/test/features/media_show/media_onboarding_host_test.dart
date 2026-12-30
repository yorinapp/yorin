import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart';
import 'package:yorin/features/media_show/discover/media_onboarding.dart';

/// iOS `MediaOnboardingPresenter`: `.task(id: trigger)` checks again 600 ms after the mode changes, so the first
/// visit to Anime or Movies & TV shows the sheet at any time, not only at launch; its actions go where iOS's do.
void main() {
  late SettingsStore store;

  setUp(() {
    store = SettingsStore(MemorySettingsBackend());
    unawaited(store.set(DiscoverKeys.chipCoachShown, true));
  });

  Future<ProviderContainer> pump(WidgetTester tester, {VoidCallback? onTrackLibrary}) async {
    // An iPhone's screen: the sheet's pages fit as on the device.
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))],
      child: CupertinoApp(
        home: MediaOnboardingHost(
          onTrackLibrary: onTrackLibrary,
          child: const CupertinoPageScaffold(child: Center(child: Text('Tabs'))),
        ),
      ),
    ));
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.text('Tabs')));
  }

  testWidgets('switching to Anime later shows the sheet after 600 ms', (tester) async {
    final container = await pump(tester);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Switch modes anytime'), findsNothing);

    container.read(modeProvider.notifier).select(LibraryMode.anime);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Switch modes anytime'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Switch modes anytime'), findsOneWidget);
  });

  testWidgets('Track your library goes through the shell, and the sheet does not come back', (tester) async {
    var tracked = 0;
    final container = await pump(tester, onTrackLibrary: () => tracked++);
    container.read(modeProvider.notifier).select(LibraryMode.anime);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Track your library'));
    await tester.pumpAndSettle();
    expect(tracked, 1);
    expect(find.text('Bring your lists'), findsNothing);
    expect(store.get(DiscoverKeys.onboarded), isTrue);

    container.read(modeProvider.notifier).select(LibraryMode.manga);
    await tester.pump(const Duration(milliseconds: 700));
    container.read(modeProvider.notifier).select(LibraryMode.anime);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(find.text('Switch modes anytime'), findsNothing);
  });
}

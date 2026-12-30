import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/features/account/account_controller.dart';
import 'package:yorin/features/account/account_state.dart';
import 'package:yorin/features/account/sync/sync_settings_page.dart';

class _Harness extends ConsumerWidget {
  const _Harness(this.home);
  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsProvider);
    final palette = settings.theme.palette(dark: false, amoled: false);
    return YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
    );
  }
}

Future<SettingsStore> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = SettingsStore(MemorySettingsBackend());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))],
      child: const _Harness(SyncSettingsPage()),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('Sync is the folder page of iOS: hero, this device, Continuity, what syncs; no account group', (tester) async {
    await _pump(tester);
    expect(find.text('Sync is off'), findsOneWidget);
    expect(find.text('Choose sync folder'), findsOneWidget);
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Device name'), findsOneWidget);
    expect(find.text('Continuity'), findsOneWidget);
    expect(find.text('Spotlight'), findsOneWidget);
    expect(find.text('Handoff'), findsOneWidget);
    expect(find.text('What syncs'), findsOneWidget);
    expect(find.text('Custom covers'), findsOneWidget);
    expect(find.text('YORIN ACCOUNT'), findsNothing);
    expect(find.text('Stop syncing'), findsNothing);
  });

  testWidgets('the device name is kept under the native key and reaches the sync device', (tester) async {
    final store = await _pump(tester);
    await tester.enterText(find.byType(CupertinoTextField), 'Reading iPad');
    await tester.pump();
    expect(store.get(AccountKeys.deviceName), 'Reading iPad');
    final container = ProviderScope.containerOf(tester.element(find.byType(SyncSettingsPage)));
    expect(container.read(accountControllerProvider.notifier).deviceName, 'Reading iPad');
  });
}

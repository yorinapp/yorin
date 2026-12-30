import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';


import 'package:yorin/features/tracking/tracking_settings_screen.dart';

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
      child: const _Harness(TrackingSettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('Tracking lists native trackers, then Movies & TV, Books and Coming soon', (tester) async {
    await _pump(tester);
    expect(find.text('Trackers'), findsOneWidget);
    for (final name in ['AniList', 'MyAnimeList', 'Kitsu', 'MangaUpdates']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(find.text('Log in to keep your reading progress, scores and dates in sync.'), findsOneWidget);
    expect(find.text('Books'), findsOneWidget);
    expect(find.text('Coming soon'), findsOneWidget);
    expect(find.text('Shikimori'), findsOneWidget);
    expect(find.text('Your server'), findsNothing);
  });
}

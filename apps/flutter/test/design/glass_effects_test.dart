// Glass effects: off (the Android default) means no BackdropFilter anywhere in the tab bar or an open menu; on is the
// iOS-style blur.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/floating_tab_bar.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/glass_tab_bar.dart';
import 'package:yorin/design/widgets/yorin_menu.dart';
import 'package:yorin/features/settings/glass_effects.dart';
import 'package:yorin/features/settings/settings_keys.dart';

Widget _app(Widget child) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return YorinTheme(
    palette: palette,
    dark: true,
    child: CupertinoApp(
      debugShowCheckedModeBanner: false,
      theme: cupertinoTheme(palette, dark: true),
      home: CupertinoPageScaffold(child: Center(child: child)),
    ),
  );
}

Widget _bar() => _app(
  Align(
    alignment: Alignment.bottomCenter,
    child: FloatingTabBar(
      items: const [
        GlassTabBarItem(icon: CupertinoIcons.book, label: 'Library'),
        GlassTabBarItem(icon: CupertinoIcons.compass, label: 'Browse'),
      ],
      currentIndex: 0,
      onTap: (_) {},
    ),
  ),
);

Widget _menu() => _app(
  YorinMenuButton(
    entries: () => [YorinMenuAction(label: 'Anime', icon: CupertinoIcons.play, onTap: () {})],
    child: const Text('Manga'),
  ),
);

void main() {
  tearDown(() => GlassEffects.enabled.value = true);

  testWidgets('off on Android: no BackdropFilter in the tab bar or an open menu', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    GlassEffects.enabled.value = false;

    await tester.pumpWidget(_bar());
    expect(find.byType(FloatingTabBar), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);

    await tester.pumpWidget(_menu());
    await tester.tap(find.text('Manga'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MenuGlass), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('on: the tab bar and the menu blur', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    GlassEffects.enabled.value = true;

    await tester.pumpWidget(_bar());
    expect(find.byType(BackdropFilter), findsWidgets);

    await tester.pumpWidget(_menu());
    await tester.tap(find.text('Manga'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.descendant(of: find.byType(MenuGlass), matching: find.byType(BackdropFilter)), findsOneWidget);
  });

  test('the setting is off on Android until turned on, always on on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final container = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
    );
    addTearDown(container.dispose);
    expect(container.read(glassEffectsProvider), isFalse);
    expect(GlassEffects.enabled.value, isFalse);
    await container.read(boolSettingProvider(AppSettingKeys.glassEffects).notifier).set(true);
    expect(container.read(glassEffectsProvider), isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ios = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
    );
    addTearDown(ios.dispose);
    expect(ios.read(glassEffectsProvider), isTrue);
  });
}

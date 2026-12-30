// Glass off, Transparent: no BackdropFilter and a translucent fill; the FPS overlay follows its setting.
import 'dart:ui' as ui;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/fps_overlay.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/features/settings/settings_keys.dart';

void main() {
  tearDown(() {
    GlassEffects.enabled.value = true;
    GlassEffects.transparent.value = false;
  });

  testWidgets('Transparent: no blur, and the fill stays translucent; Solid is opaque', (tester) async {
    GlassEffects.enabled.value = false;
    const page = Color(0xFF101010);
    Widget glass() => Directionality(
      textDirection: TextDirection.ltr,
      child: GlassBackdrop(filter: ui.ImageFilter.blur(), solid: page, child: const SizedBox()),
    );
    GlassEffects.transparent.value = true;
    await tester.pumpWidget(glass());
    expect(find.byType(BackdropFilter), findsNothing);
    var fill = tester.widget<ColoredBox>(find.byType(ColoredBox)).color;
    expect(fill.a, lessThan(1));
    expect(fill.a, greaterThan(0));

    GlassEffects.transparent.value = false;
    await tester.pump();
    fill = tester.widget<ColoredBox>(find.byType(ColoredBox)).color;
    expect(fill.a, 1);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('the FPS overlay shows with the setting and goes away with it', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final container = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(
            builder: (context, ref, _) => Stack(
              children: [if (ref.watch(boolSettingProvider(AppSettingKeys.showFps))) const FpsOverlay()],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(FpsOverlay), findsNothing);
    await container.read(boolSettingProvider(AppSettingKeys.showFps).notifier).set(true);
    await tester.pump();
    expect(find.byType(FpsOverlay), findsOneWidget);
    expect(find.byType(IgnorePointer), findsWidgets);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('FPS'), findsOneWidget);
    await container.read(boolSettingProvider(AppSettingKeys.showFps).notifier).set(false);
    await tester.pump();
    expect(find.byType(FpsOverlay), findsNothing);
  });
}

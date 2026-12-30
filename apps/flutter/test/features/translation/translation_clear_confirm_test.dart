import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_ondevice.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/translation/translation_key_screen.dart';
import 'package:yorin/features/translation/translation_service.dart';
import 'package:yorin/features/translation/translation_settings_screen.dart';
import 'package:yorin/l10n/l10n.dart';

class _Cache implements TranslationCache {
  int cleared = 0;
  @override
  Future<String?> get(String key) async => null;
  @override
  Future<void> put(String key, String value) async {}
  @override
  Future<int> sizeBytes() async => 1024;
  @override
  Future<void> clear() async => cleared++;
}

class _Backend implements OnDeviceBackend {
  @override
  Future<bool> isDownloaded(String bcp) async => false;
  @override
  Future<bool> download(String bcp) async => true;
  @override
  Future<bool> delete(String bcp) async => true;
  @override
  Future<String?> detect(String sample) async => null;
  @override
  Future<String> translate(String text, String sourceBcp, String targetBcp) async => text;
}

void main() {
  Future<_Cache> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cache = _Cache();
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
          translationKeysShownProvider.overrideWith((ref) async => const {}),
          translationCacheSizeProvider.overrideWith((ref) async => 1024),
          translationCacheProvider.overrideWithValue(cache),
          onDeviceBackendProvider.overrideWithValue(_Backend()),
        ],
        child: YorinTheme(
          palette: palette,
          dark: false,
          child: CupertinoApp(
            theme: cupertinoTheme(palette, dark: false),
            localizationsDelegates: l10nDelegates,
            supportedLocales: l10nLocales,
            home: const TranslationSettingsScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    return cache;
  }

  // The action sheet slides up; Flutter's fake clock needs a few frames before its buttons are on screen.
  Future<void> slide(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  testWidgets('Clear translations asks first, and Cancel leaves the cache alone', (tester) async {
    final cache = await pump(tester);
    await tester.tap(find.text('Clear translations'));
    await slide(tester);
    expect(find.text('Clear all translations?'), findsOneWidget);
    expect(cache.cleared, 0);
    await tester.tap(find.text('Cancel'));
    await slide(tester);
    expect(find.text('Clear all translations?'), findsNothing);
    expect(cache.cleared, 0);
  });

  testWidgets('the destructive button clears it', (tester) async {
    final cache = await pump(tester);
    await tester.tap(find.text('Clear translations'));
    await slide(tester);
    // The sheet's destructive action carries the same words as the row.
    await tester.tap(find.descendant(of: find.byType(CupertinoActionSheet), matching: find.text('Clear translations')));
    await slide(tester);
    expect(cache.cleared, 1);
  });
}

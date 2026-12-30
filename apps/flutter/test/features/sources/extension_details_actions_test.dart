// Android's extension details: Enable all, Disable all and Clear cookies (Mihon ExtensionDetailsScreen).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/sources/source_sheet.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Host implements ExtensionHost {
  final calls = <(String, Map<String, Object?>)>[];
  Object? failure;

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add((method, args));
    if (failure != null) throw failure!;
    return {'result': 3};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

const _item = InstalledExtensionItem(
  id: 'mihon:org.example',
  runtime: CatalogRuntime.mihon,
  pkg: 'org.example',
  name: 'Example Reader',
  lang: 'all',
  versionName: '1.0',
  sourceIds: [11, 12, 13],
  sourceNames: ['One', 'Two', 'Three'],
  tabs: {SourcesTab.manga},
  mihon: MihonInstalledExtension(
    pkgName: 'org.example',
    name: 'Example Reader',
    versionName: '1.0',
    versionCode: 1,
    libVersion: 1.4,
    lang: 'all',
    sources: [],
  ),
);

void main() {
  test('the host is asked to clear the extension\'s cookies and answers how many it removed', () async {
    final host = _Host();
    final extensions = MihonExtensions(host, onChanged: () {});
    expect(await extensions.clearCookies('org.example'), 3);
    expect(host.calls.single.$1, 'clearCookies');
    expect(host.calls.single.$2, {'pkgName': 'org.example'});
  });

  test('a host that fails does not break the action', () async {
    final host = _Host()..failure = StateError('no host');
    await clearExtensionCookies(MihonExtensions(host, onChanged: () {}), 'org.example');
    expect(host.calls, hasLength(1));
  });

  Future<(ProviderContainer, _Host)> pump(WidgetTester tester, TargetPlatform platform) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final host = _Host();
    final palette = AppTheme.tachiyomi.palette(dark: false);
    final container = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
      mihonExtensionsProvider.overrideWithValue(MihonExtensions(host, onChanged: () {})),
      installedExtensionsProvider.overrideWithValue(const [_item]),
      uniqueCatalogProvider.overrideWithValue(const []),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: YorinTheme(
          palette: palette,
          dark: false,
          child: CupertinoApp(
            theme: cupertinoTheme(palette, dark: false),
            localizationsDelegates: l10nDelegates,
            supportedLocales: l10nLocales,
            home: const CupertinoPageScaffold(child: SourceSheet(item: _item)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    return (container, host);
  }

  testWidgets('on Android Disable all hides every source, Enable all shows them, Clear cookies asks the host', (tester) async {
    final (container, host) = await pump(tester, TargetPlatform.android);
    container.read(hiddenSourcesProvider);
    await tester.ensureVisible(find.text('Disable all'));
    await tester.tap(find.text('Disable all'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(hiddenSourcesProvider), containsAll(['11', '12', '13']));
    await tester.tap(find.text('Enable all'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(hiddenSourcesProvider), isNot(contains('11')));
    await tester.tap(find.text('Clear cookies'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(host.calls.where((c) => c.$1 == 'clearCookies'), hasLength(1));
  });

  testWidgets('on iPhone they are not offered', (tester) async {
    await pump(tester, TargetPlatform.iOS);
    expect(find.text('Disable all'), findsNothing);
    expect(find.text('Enable all'), findsNothing);
    expect(find.text('Clear cookies'), findsNothing);
  });
}

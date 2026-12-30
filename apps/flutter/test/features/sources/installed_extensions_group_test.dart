// Settings › Sources (Android): every extension installed on the device is listed whatever repository it came from,
// untrusted ones first with Trust and Uninstall, not-loaded ones with their reason (native `ExtensionsScreen`'s
// Untrusted and Installed sections); Trust loads the extension at once.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/sources/installed_extensions_group.dart';
import 'package:yorin/features/sources/source_sheet.dart' show confirmTrust;
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Host implements ExtensionHost {
  final calls = <(String, Map<String, Object?>)>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add((method, args));
    return {'result': null};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

MihonInstalledExtension _ext(String pkg, String name, {bool loaded = true, String? reason, String? message, String? signature}) =>
    MihonInstalledExtension(
      pkgName: pkg,
      name: 'Tachiyomi: $name',
      versionName: '1.0',
      versionCode: 7,
      libVersion: 1.5,
      lang: loaded ? 'en' : '',
      sources: const [],
      isShared: true,
      loaded: loaded,
      reason: reason,
      message: message,
      signatureHash: signature,
    );

InstalledExtensionItem _item(MihonInstalledExtension e) => InstalledExtensionItem(
      id: 'mihon:${e.pkgName}',
      runtime: CatalogRuntime.mihon,
      pkg: e.pkgName,
      name: e.displayName,
      lang: e.lang,
      versionName: e.versionName,
      sourceIds: const [],
      sourceNames: const [],
      tabs: const {SourcesTab.manga},
      brokenReason: e.loaded || e.isUntrusted ? null : (e.message ?? e.reason ?? ''),
      mihon: e,
    );

void main() {
  final untrusted = _ext('a.untrusted', 'Zeta', loaded: false, reason: 'untrusted', message: 'signer is not trusted', signature: 'abc');
  final broken = _ext('b.broken', 'Beta', loaded: false, reason: 'unsupportedLibVersion', message: 'Library version 1.2 is not supported');
  final good = _ext('c.good', 'Alpha');

  test('untrusted first, then the ones that did not load, then the rest by name, all of this tab', () {
    final rows = installedExtensionRows([_item(good), _item(broken), _item(untrusted)], SourcesTab.manga);
    expect([for (final r in rows) r.pkg], ['a.untrusted', 'b.broken', 'c.good']);
    expect(installedExtensionRows([_item(good)], SourcesTab.anime), isEmpty);
  });

  testWidgets('lists every installed extension; Trust loads the extension', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final host = _Host();
    final palette = AppTheme.tachiyomi.palette(dark: false);
    var changed = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        installedExtensionsProvider.overrideWithValue([_item(good), _item(broken), _item(untrusted)]),
        mihonExtensionsProvider.overrideWithValue(MihonExtensions(host, onChanged: () => changed++)),
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          localizationsDelegates: l10nDelegates,
          theme: cupertinoTheme(palette, dark: false),
          home: const CupertinoPageScaffold(child: SingleChildScrollView(child: InstalledExtensionsGroup(tab: SourcesTab.manga))),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('UNTRUSTED'), findsOneWidget);
    expect(find.textContaining('INSTALLED EXTENSIONS'), findsOneWidget);
    expect(find.text('Zeta'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Library version 1.2 is not supported'), findsOneWidget);
    expect(find.text('Uninstall'), findsOneWidget);

    await tester.tap(find.text('Trust'));
    await tester.pumpAndSettle();
    // The dialog's Trust button.
    await tester.tap(find.text('Trust').last);
    await tester.pumpAndSettle();
    final trust = host.calls.where((c) => c.$1 == 'trust').single.$2;
    expect(trust, {'pkgName': 'a.untrusted', 'versionCode': 7, 'signatureHash': 'abc'});
    expect(changed, 1);
  });

  testWidgets('Trust still works when the sheet that asked is gone before the answer (no disposed ref)', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final host = _Host();
    final palette = AppTheme.tachiyomi.palette(dark: false);
    final show = ValueNotifier(true);
    var infosRead = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mihonExtensionsProvider.overrideWithValue(MihonExtensions(host, onChanged: () {})),
        mihonSourceInfosProvider.overrideWith((ref) async {
          infosRead++;
          return const <MihonSourceInfo>[];
        }),
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          localizationsDelegates: l10nDelegates,
          theme: cupertinoTheme(palette, dark: false),
          home: CupertinoPageScaffold(
            child: ValueListenableBuilder<bool>(
              valueListenable: show,
              builder: (context, shown, _) => shown
                  ? Consumer(
                      builder: (context, ref, _) => CupertinoButton(
                        onPressed: () => confirmTrust(context, ref, _item(untrusted), 0),
                        child: const Text('ask'),
                      ),
                    )
                  : const SizedBox(),
            ),
          ),
        ),
      ),
    ));
    final container = ProviderScope.containerOf(tester.element(find.text('ask')));
    await container.read(mihonSourceInfosProvider.future);
    final before = infosRead;
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    // The widget that asked leaves (a sheet closing) while the dialog is open.
    show.value = false;
    await tester.pump();
    await tester.tap(find.text('Trust'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(host.calls.where((c) => c.$1 == 'trust'), hasLength(1));
    // The extension's sources are listed again at once, so Browse shows them.
    await container.read(mihonSourceInfosProvider.future);
    expect(infosRead, greaterThan(before));
  });
}

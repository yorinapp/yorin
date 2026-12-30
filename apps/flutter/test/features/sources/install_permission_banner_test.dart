// Android's "Permissions are needed to install extensions. Tap here to grant." banner (native ExtensionsScreen).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/sources/install_permission_banner.dart';
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Host implements ExtensionHost {
  _Host(this.canInstall);
  bool canInstall;
  final calls = <String>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add(method);
    return {'result': method == 'canInstallPackages' ? canInstall : true};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

Future<_Host> _pump(WidgetTester tester, {required bool canInstall, String installer = 'packageInstaller', TargetPlatform platform = TargetPlatform.android}) async {
  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final host = _Host(canInstall);
  final store = SettingsStore(MemorySettingsBackend());
  await store.set(SettingKeys.extensionInstaller, installer);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        mihonEnabledProvider.overrideWithValue(true),
        mihonExtensionsProvider.overrideWithValue(MihonExtensions(host, onChanged: () {})),
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          localizationsDelegates: l10nDelegates,
          supportedLocales: l10nLocales,
          home: const CupertinoPageScaffold(child: Column(children: [InstallPermissionBanner()])),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return host;
}

const _text = 'Permissions are needed to install extensions. Tap here to grant.';

void main() {
  test('the installers that need the system permission', () {
    expect(installerNeedsPermission('packageInstaller'), isTrue);
    expect(installerNeedsPermission('legacy'), isTrue);
    expect(installerNeedsPermission('private'), isFalse);
  });

  testWidgets('shown when the permission is off, and a tap opens Android\'s page for it', (tester) async {
    final host = await _pump(tester, canInstall: false);
    expect(find.text(_text), findsOneWidget);
    await tester.tap(find.text(_text));
    await tester.pump();
    expect(host.calls, contains('openInstallPermission'));
  });

  testWidgets('gone once the permission is given', (tester) async {
    await _pump(tester, canInstall: true);
    expect(find.text(_text), findsNothing);
  });

  testWidgets('not shown for the private installer, which needs no permission', (tester) async {
    await _pump(tester, canInstall: false, installer: 'private');
    expect(find.text(_text), findsNothing);
  });

  testWidgets('never shown on iPhone, and the host is not asked', (tester) async {
    final host = await _pump(tester, canInstall: false, platform: TargetPlatform.iOS);
    expect(find.text(_text), findsNothing);
    expect(host.calls, isEmpty);
  });
}

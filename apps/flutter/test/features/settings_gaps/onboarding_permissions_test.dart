import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/onboarding/onboarding_pages.dart';
import 'package:yorin/features/settings/advanced_actions.dart';
import 'package:yorin/l10n/l10n.dart';

const _channel = MethodChannel('test/onboarding_permissions');

Widget _host(Widget step) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [androidActionsProvider.overrideWithValue(const AndroidActions(_channel))],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        home: SingleChildScrollView(child: step),
      ),
    ),
  );
}

void main() {
  final calls = <String>[];
  var installAllowed = false;
  setUp(() {
    calls.clear();
    installAllowed = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'canRequestPackageInstalls' => installAllowed,
        'ignoringBatteryOptimizations' => false,
        _ => true,
      };
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  testWidgets('on Android the Sources step asks for the install permission, and opens its page when tapped', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(const SourcesStep()));
    await tester.pump();
    expect(find.text('Install apps permission'), findsOneWidget);
    expect(find.text('To install source extensions.'), findsOneWidget);
    await tester.tap(find.text('Install apps permission'));
    await tester.pump();
    expect(calls, contains('openInstallSettings'));
  });

  testWidgets('elsewhere there is no such card', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(const SourcesStep()));
    await tester.pump();
    expect(find.text('Install apps permission'), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('a granted permission is not asked again', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    installAllowed = true;
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(const SourcesStep()));
    await tester.pump();
    await tester.tap(find.text('Install apps permission'));
    await tester.pump();
    expect(calls, isNot(contains('openInstallSettings')));
  });
}

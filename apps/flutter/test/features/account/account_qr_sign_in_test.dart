import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/account/account_api.dart';
import 'package:yorin/data/account/account_models.dart';
import 'package:yorin/data/account/account_session.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/account/account_controller.dart';
import 'package:yorin/features/account/account_providers.dart';
import 'package:yorin/features/account/account_state.dart';
import 'package:yorin/features/account/qr/show_login_code_screen.dart';

/// The account backend with the QR sign-in answered in memory. Registering the device never answers, as a request
/// that stalls after the session was adopted.
class _FakeApi extends AccountApi {
  _FakeApi() : super(config: AccountConfig(baseUrl: Uri.parse('https://example.invalid'), key: 'k'), store: MemoryTokenStore());

  final stalled = Completer<void>();
  String? sentDeviceName;
  DeviceLoginPoll poll = const DeviceLoginPending();
  Completer<void>? verifyGate;

  @override
  Future<DeviceLoginStart> startDeviceLogin({required String deviceName, required AccountPlatform platform}) async {
    sentDeviceName = deviceName;
    return DeviceLoginStart(code: 'abc', pairCode: '1234', expiresAt: DateTime.now().add(const Duration(minutes: 5)));
  }

  @override
  Future<DeviceLoginPoll> pollDeviceLogin(String code) async => poll;

  @override
  Future<AccountSession> verifyMagicLink(String tokenHash) async {
    await verifyGate?.future;
    return AccountSession(
      accessToken: 'a',
      refreshToken: 'r',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      userId: 'u',
    );
  }

  @override
  Future<void> registerDevice({
    required String id,
    required String name,
    required AccountPlatform platform,
    required String appVersion,
  }) => stalled.future;
}

const _device = AccountDeviceInfo(name: 'System iPhone', platform: AccountPlatform.ios, appVersion: '1');

Future<SettingsStore> _store() async {
  final store = SettingsStore(MemorySettingsBackend());
  await store.set(AccountKeys.enabled, true);
  await store.set(AccountKeys.deviceName, 'Custom name');
  return store;
}

List<Override> _overrides(_FakeApi api, SettingsStore store) => [
  settingsStoreProvider.overrideWithValue(AsyncData(store)),
  accountApiProvider.overrideWithValue(api),
  accountDeviceInfoProvider.overrideWithValue(_device),
];

void main() {
  test('completeDeviceSignIn returns once the session is adopted, while the first sync still runs', () async {
    final api = _FakeApi();
    final container = ProviderContainer(overrides: _overrides(api, await _store()));
    addTearDown(container.dispose);
    final account = container.read(accountControllerProvider.notifier);
    await account.completeDeviceSignIn('hash').timeout(const Duration(seconds: 2));
    expect(container.read(accountControllerProvider).isSignedIn, isTrue);
    expect(api.stalled.isCompleted, isFalse);
  });

  test('a sign-in cancelled while the link is verified adopts no session', () async {
    final api = _FakeApi();
    final container = ProviderContainer(overrides: _overrides(api, await _store()));
    addTearDown(container.dispose);
    await container.read(accountControllerProvider.notifier).completeDeviceSignIn('hash', isCancelled: () => true);
    expect(container.read(accountControllerProvider).isSignedIn, isFalse);
  });

  test('the QR sign-in sends the system device name, not the custom one (iOS UIDevice.current.name)', () async {
    final api = _FakeApi();
    final container = ProviderContainer(overrides: _overrides(api, await _store()));
    addTearDown(container.dispose);
    await container.read(accountControllerProvider.notifier).startDeviceLogin();
    expect(api.sentDeviceName, 'System iPhone');
  });

  test('the controller survives the settings store arriving late (one long-lived object, as iOS)', () async {
    final api = _FakeApi();
    final store = await _store();
    final loaded = Completer<SettingsStore>();
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWith((ref) => loaded.future),
        accountApiProvider.overrideWithValue(api),
        accountDeviceInfoProvider.overrideWithValue(_device),
      ],
    );
    addTearDown(container.dispose);
    container.listen(accountControllerProvider, (_, _) {});
    final before = container.read(accountControllerProvider.notifier);
    expect(container.read(accountControllerProvider).enabled, isFalse);
    loaded.complete(store);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(identical(container.read(accountControllerProvider.notifier), before), isTrue);
    expect(container.read(accountControllerProvider).enabled, isTrue);
  });

  group('Sign in with a phone', () {
    Future<void> pumpHost(WidgetTester tester, _FakeApi api, SettingsStore store) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final palette = AppTheme.tachiyomi.palette(dark: false);
      await tester.pumpWidget(
        ProviderScope(
          overrides: _overrides(api, store),
          child: YorinTheme(
            palette: palette,
            dark: false,
            child: CupertinoApp(
              theme: cupertinoTheme(palette, dark: false),
              home: Builder(
                builder: (context) => CupertinoButton(
                  child: const Text('Open'),
                  onPressed: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => const ShowLoginCodeScreen())),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('closes as soon as the session is adopted, even while the first sync stalls', (tester) async {
      final api = _FakeApi();
      final store = await tester.runAsync(_store);
      await pumpHost(tester, api, store!);
      expect(find.byType(ShowLoginCodeScreen), findsOneWidget);
      expect(find.text('1 2 3 4'), findsOneWidget);
      api.poll = const DeviceLoginApproved('hash');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(ShowLoginCodeScreen), findsNothing);
      expect(api.stalled.isCompleted, isFalse);
    });

    testWidgets('Cancel while the link is verified signs nothing in', (tester) async {
      final api = _FakeApi()..verifyGate = Completer<void>();
      final store = await tester.runAsync(_store);
      await pumpHost(tester, api, store!);
      api.poll = const DeviceLoginApproved('hash');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      api.verifyGate!.complete();
      await tester.pump();
      final container = ProviderScope.containerOf(tester.element(find.text('Open')));
      expect(container.read(accountControllerProvider).isSignedIn, isFalse);
    });
  });
}

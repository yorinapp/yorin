import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/app_lock.dart';

class _Auth implements BiometricAuthenticator {
  _Auth({this.can = true, this.succeeds = true});
  bool can;
  bool succeeds;
  int asked = 0;
  @override
  Future<bool> canAuthenticate() async => can;
  @override
  Future<bool> authenticate({required String reason}) async {
    asked++;
    return succeeds;
  }
}

void main() {
  group('shouldLock (J2K rule)', () {
    final away = DateTime(2026, 1, 1, 12);
    test('0 locks every time, -1 only on launch', () {
      expect(shouldLock(enabled: true, lockAfterMinutes: 0, awaySince: away, now: away), isTrue);
      expect(shouldLock(enabled: true, lockAfterMinutes: -1, awaySince: away, now: away.add(const Duration(days: 9))), isFalse);
    });
    test('waits the chosen minutes', () {
      expect(shouldLock(enabled: true, lockAfterMinutes: 5, awaySince: away, now: away.add(const Duration(minutes: 4))), isFalse);
      expect(shouldLock(enabled: true, lockAfterMinutes: 5, awaySince: away, now: away.add(const Duration(minutes: 5))), isTrue);
    });
    test('disabled or never backgrounded does not lock', () {
      expect(shouldLock(enabled: false, lockAfterMinutes: 0, awaySince: away, now: away), isFalse);
      expect(shouldLock(enabled: true, lockAfterMinutes: 0, awaySince: null, now: away), isFalse);
    });
  });

  test('secure screen modes', () {
    expect(SecureScreenMode.parse('ALWAYS'), SecureScreenMode.always);
    expect(SecureScreenMode.parse('NEVER'), SecureScreenMode.never);
    expect(SecureScreenMode.parse('garbage'), SecureScreenMode.incognito);
    expect(hidesContent(active: true, mode: SecureScreenMode.always, incognito: true), isFalse);
    expect(hidesContent(active: false, mode: SecureScreenMode.always, incognito: false), isTrue);
    expect(hidesContent(active: false, mode: SecureScreenMode.incognito, incognito: false), isFalse);
    expect(hidesContent(active: false, mode: SecureScreenMode.incognito, incognito: true), isTrue);
    expect(hidesContent(active: false, mode: SecureScreenMode.never, incognito: true), isFalse);
  });

  group('AppLockController', () {
    ProviderContainer make(_Auth auth, AppLockConfig config) {
      final container = ProviderContainer(overrides: [
        biometricAuthenticatorProvider.overrideWithValue(auth),
        appLockConfigProvider.overrideWithValue(config),
      ]);
      addTearDown(container.dispose);
      return container;
    }

    test('locks at launch and unlocks on success', () async {
      final auth = _Auth();
      final c = make(auth, const AppLockConfig(useBiometrics: true));
      await c.read(appLockControllerProvider.notifier).checkLaunch();
      expect(auth.asked, 1);
      expect(c.read(appLockControllerProvider).locked, isFalse);
    });

    test('stays locked when the user cancels', () async {
      final c = make(_Auth(succeeds: false), const AppLockConfig(useBiometrics: true));
      await c.read(appLockControllerProvider.notifier).checkLaunch();
      expect(c.read(appLockControllerProvider).locked, isTrue);
    });

    test('no passcode on the device: not locked out', () async {
      final auth = _Auth(can: false);
      final c = make(auth, const AppLockConfig(useBiometrics: true));
      await c.read(appLockControllerProvider.notifier).checkLaunch();
      expect(auth.asked, 0);
      expect(c.read(appLockControllerProvider).locked, isFalse);
    });

    test('off does not lock, and the launch check runs once', () async {
      final auth = _Auth();
      final c = make(auth, const AppLockConfig());
      final controller = c.read(appLockControllerProvider.notifier);
      await controller.checkLaunch();
      await controller.checkLaunch();
      expect(auth.asked, 0);
    });

    test('returning after the delay locks again; a short absence does not', () async {
      final auth = _Auth(succeeds: false);
      final c = make(auth, const AppLockConfig(useBiometrics: true, lockAfterMinutes: 5));
      final controller = c.read(appLockControllerProvider.notifier);
      var clock = DateTime(2026, 1, 1, 12);
      controller.now = () => clock;

      await controller.didChangeLifecycle(AppLifecycleState.paused);
      clock = clock.add(const Duration(minutes: 1));
      await controller.didChangeLifecycle(AppLifecycleState.resumed);
      expect(c.read(appLockControllerProvider).locked, isFalse);

      await controller.didChangeLifecycle(AppLifecycleState.paused);
      clock = clock.add(const Duration(minutes: 6));
      await controller.didChangeLifecycle(AppLifecycleState.resumed);
      expect(c.read(appLockControllerProvider).locked, isTrue);
    });

    test('the privacy cover follows the lifecycle and the mode', () async {
      final c = make(_Auth(), const AppLockConfig(secureScreen: SecureScreenMode.always));
      final controller = c.read(appLockControllerProvider.notifier);
      await controller.didChangeLifecycle(AppLifecycleState.inactive);
      expect(c.read(appLockControllerProvider).covered, isTrue);
      await controller.didChangeLifecycle(AppLifecycleState.resumed);
      expect(c.read(appLockControllerProvider).covered, isFalse);
    });
  });
}

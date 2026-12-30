import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../features/recents/recent_row.dart' show BooksVerticalIcon;
import '../../features/settings/settings_providers.dart' show appInfoProvider;
import '../../l10n/l10n.dart';

/// J2K's app lock and secure screen (iOS `Shell/Security.swift`, `SecureActivityDelegate`): the device's
/// biometrics or passcode on launch and after the chosen time away, and hidden contents in the app switcher.

/// `SecureScreenMode`: when the app switcher shows a cover instead of the screen.
enum SecureScreenMode {
  always('ALWAYS'),
  incognito('INCOGNITO'),
  never('NEVER');

  const SecureScreenMode(this.rawValue);
  final String rawValue;

  /// Unknown or missing text is `incognito`, the default.
  static SecureScreenMode parse(String? text) {
    for (final mode in values) {
      if (mode.rawValue == text) return mode;
    }
    return incognito;
  }
}

/// The platform side: `local_auth` (Face ID, Touch ID, Android biometrics, or the device passcode). The
/// implementation is in `plugin_biometric_authenticator.dart.pending` until the dependency lands.
abstract interface class BiometricAuthenticator {
  /// Whether the device has anything to unlock with (biometrics or a passcode). With none, the app does not lock
  /// the user out (`canEvaluatePolicy(.deviceOwnerAuthentication)` is false).
  Future<bool> canAuthenticate();

  /// Asks the user to unlock; true on success. Passcode fallback allowed (`.deviceOwnerAuthentication`).
  Future<bool> authenticate({required String reason});
}

/// Never authenticates and never locks: platforms with no secure unlock (desktop, TV) and tests by default.
class UnavailableBiometricAuthenticator implements BiometricAuthenticator {
  const UnavailableBiometricAuthenticator();
  @override
  Future<bool> canAuthenticate() async => false;
  @override
  Future<bool> authenticate({required String reason}) async => false;
}

final biometricAuthenticatorProvider = Provider<BiometricAuthenticator>(
  (ref) => const UnavailableBiometricAuthenticator(),
);

/// The lock settings, read when they are needed.
@immutable
class AppLockConfig {
  const AppLockConfig({
    this.useBiometrics = false,
    this.lockAfterMinutes = 0,
    this.secureScreen = SecureScreenMode.incognito,
    this.incognito = false,
  });

  final bool useBiometrics;

  /// 0 every time, -1 only on launch.
  final int lockAfterMinutes;
  final SecureScreenMode secureScreen;
  final bool incognito;
}

/// The settings the lock follows, from the store (`use_biometrics`, `lock_after`, `secure_screen_v2`,
/// `incognito_mode`); the defaults until the store is open.
final appLockConfigProvider = Provider<AppLockConfig>((ref) {
  final store = ref.watch(settingsStoreProvider).value;
  if (store == null) return const AppLockConfig();
  final subscription = store.changes
      .where(
        (name) =>
            name == SettingKeys.useBiometrics.name ||
            name == SettingKeys.lockAfter.name ||
            name == SettingKeys.secureScreen.name ||
            name == SettingKeys.incognitoMode.name,
      )
      .listen((_) => ref.invalidateSelf());
  ref.onDispose(subscription.cancel);
  return AppLockConfig(
    useBiometrics: store.get(SettingKeys.useBiometrics),
    lockAfterMinutes: store.get(SettingKeys.lockAfter),
    secureScreen: SecureScreenMode.parse(store.get(SettingKeys.secureScreen)),
    incognito: store.get(SettingKeys.incognitoMode),
  );
});

/// J2K's rule: lock after [lockAfterMinutes] away (0 = every time, -1 = only on launch).
bool shouldLock({
  required bool enabled,
  required int lockAfterMinutes,
  required DateTime? awaySince,
  DateTime? now,
}) {
  if (!enabled || awaySince == null || lockAfterMinutes < 0) return false;
  return (now ?? DateTime.now()).difference(awaySince) >= Duration(minutes: lockAfterMinutes);
}

/// Whether the app switcher shows a cover while the app is not active.
bool hidesContent({required bool active, required SecureScreenMode mode, required bool incognito}) {
  if (active) return false;
  return switch (mode) {
    SecureScreenMode.always => true,
    SecureScreenMode.incognito => incognito,
    SecureScreenMode.never => false,
  };
}

/// Android's `SecureActivityDelegate`: whether the window carries FLAG_SECURE (no screenshots or recordings, a blank
/// Recents thumbnail): with Secure screen on Always, or on In incognito while incognito mode is on.
bool flagSecureWanted({required SecureScreenMode mode, required bool incognito}) {
  return mode == SecureScreenMode.always || (mode == SecureScreenMode.incognito && incognito);
}

/// Sets or clears FLAG_SECURE on the Android window; a no-op elsewhere (iOS covers the app switcher in Flutter).
class SecureWindow {
  const SecureWindow([this._channel = const MethodChannel('yorin/platform')]);

  final MethodChannel _channel;

  Future<void> set(bool secure) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setSecureScreen', {'enabled': secure});
    } on PlatformException {
      // An older runner without the call: the in-app cover still works.
    } on MissingPluginException {
      // Same.
    }
  }
}

final secureWindowProvider = Provider<SecureWindow>((ref) => const SecureWindow());

@immutable
class AppLockState {
  const AppLockState({this.locked = false, this.covered = false});
  final bool locked;

  /// The privacy cover shows (the app is not active and the secure screen says so).
  final bool covered;

  AppLockState copyWith({bool? locked, bool? covered}) =>
      AppLockState(locked: locked ?? this.locked, covered: covered ?? this.covered);

  @override
  bool operator ==(Object other) => other is AppLockState && other.locked == locked && other.covered == covered;
  @override
  int get hashCode => Object.hash(locked, covered);
}

/// The lock's state machine (iOS `SecurityGate`): lock at launch when enabled, note when the app went to the
/// background, lock again on return when [shouldLock] says so.
class AppLockController extends Notifier<AppLockState> {
  DateTime? _backgroundedAt;
  bool _checkedLaunch = false;

  /// Replaceable clock for tests.
  @visibleForTesting
  DateTime Function() now = DateTime.now;

  @override
  AppLockState build() => const AppLockState();

  AppLockConfig get _config => ref.read(appLockConfigProvider);
  BiometricAuthenticator get _auth => ref.read(biometricAuthenticatorProvider);

  /// First appearance of the app: locks when the lock is on. Once per process.
  Future<void> checkLaunch() async {
    if (_checkedLaunch) return;
    _checkedLaunch = true;
    if (!_config.useBiometrics) return;
    state = state.copyWith(locked: true);
    await unlock();
  }

  /// The app's lifecycle changed; `inactive` and `hidden` cover the switcher, `paused` also starts the clock.
  Future<void> didChangeLifecycle(AppLifecycleState lifecycle) async {
    final active = lifecycle == AppLifecycleState.resumed;
    final config = _config;
    state = state.copyWith(
      covered: hidesContent(active: active, mode: config.secureScreen, incognito: config.incognito),
    );
    switch (lifecycle) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _backgroundedAt ??= now();
      case AppLifecycleState.resumed:
        final away = _backgroundedAt;
        _backgroundedAt = null;
        if (shouldLock(
          enabled: config.useBiometrics,
          lockAfterMinutes: config.lockAfterMinutes,
          awaySince: away,
          now: now(),
        )) {
          state = state.copyWith(locked: true);
          await unlock();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Asks the device; no passcode or biometrics on it means nothing to unlock with, so the user is not locked out.
  Future<void> unlock() async {
    final auth = _auth;
    if (!await auth.canAuthenticate()) {
      state = state.copyWith(locked: false);
      return;
    }
    final success = await auth.authenticate(reason: currentL10n().coreLockReason(ref.read(appInfoProvider).name));
    if (success) state = state.copyWith(locked: false);
  }
}

final appLockControllerProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// Wraps the app: the lock screen or the privacy cover over [child] (iOS `securityGate()`).
class SecurityGate extends ConsumerStatefulWidget {
  const SecurityGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SecurityGate> createState() => _SecurityGateState();
}

class _SecurityGateState extends ConsumerState<SecurityGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _applySecure(ref.read(appLockConfigProvider));
      ref.read(appLockControllerProvider.notifier).checkLaunch();
    });
  }

  void _applySecure(AppLockConfig config) {
    unawaited(ref.read(secureWindowProvider).set(flagSecureWanted(mode: config.secureScreen, incognito: config.incognito)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    ref.read(appLockControllerProvider.notifier).didChangeLifecycle(lifecycle);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appLockControllerProvider);
    ref.listen(appLockConfigProvider, (_, config) => _applySecure(config));
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: widget.child),
        if (state.locked)
          // The UIKit tab bar sits above all of Flutter: the lock and the privacy cover hide it.
          Positioned.fill(
            child: NativeTabBarCover(
              child: LockScreen(
                appName: ref.watch(appInfoProvider).name,
                unlock: () => ref.read(appLockControllerProvider.notifier).unlock(),
              ),
            ),
          )
        else if (state.covered)
          const Positioned.fill(child: NativeTabBarCover(child: PrivacyCover())),
      ],
    );
  }
}

/// "Yorin is locked" with an Unlock button (iOS `LockScreen`): the build's name (`Brand.name`, "Yorin Friends" in
/// the Friends build) and a `.borderedProminent` capsule.
class LockScreen extends StatelessWidget {
  const LockScreen({super.key, required this.unlock, this.appName = 'Yorin'});
  final VoidCallback unlock;
  final String appName;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ColoredBox(
      color: palette.background,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.lock_fill, size: 48, color: palette.primary),
            const SizedBox(height: 20),
            DefaultTextStyle(
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: palette.onSurface, decoration: TextDecoration.none),
              child: Text(context.l10n.coreLockTitle(appName)),
            ),
            const SizedBox(height: 20),
            CupertinoButton(
              onPressed: unlock,
              color: palette.primary,
              borderRadius: BorderRadius.circular(100),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              minimumSize: const Size(0, 34),
              child: Text(context.l10n.coreLockUnlock, style: TextStyle(color: palette.onPrimary, fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the app switcher shows instead of the screen (iOS `PrivacyCover`).
class PrivacyCover extends StatelessWidget {
  const PrivacyCover({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ColoredBox(
      color: palette.background,
      // `books.vertical.fill` at 56 points.
      child: Center(child: BooksVerticalIcon(size: 46, color: palette.primary)),
    );
  }
}

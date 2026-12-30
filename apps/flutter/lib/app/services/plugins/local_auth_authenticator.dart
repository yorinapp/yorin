// Needs `local_auth: ^2.3.0` in pubspec.yaml, `NSFaceIDUsageDescription` in ios/Runner/Info.plist and
// `USE_BIOMETRIC` plus a FragmentActivity MainActivity on Android. Rename to .dart when wired. Not compiled yet.
import 'package:local_auth/local_auth.dart';

import '../app_lock.dart';

/// [BiometricAuthenticator] on `local_auth`: Face ID, Touch ID, Android biometrics, with the device passcode as
/// fallback (`.deviceOwnerAuthentication`).
class LocalAuthAuthenticator implements BiometricAuthenticator {
  LocalAuthAuthenticator([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  @override
  Future<bool> canAuthenticate() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate({required String reason}) async {
    try {
      // biometricOnly stays false: the passcode is the fallback.
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }
}

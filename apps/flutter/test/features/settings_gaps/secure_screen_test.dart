import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/app_lock.dart';

void main() {
  test('FLAG_SECURE follows Secure screen and incognito as Android does', () {
    expect(flagSecureWanted(mode: SecureScreenMode.always, incognito: false), isTrue);
    expect(flagSecureWanted(mode: SecureScreenMode.incognito, incognito: true), isTrue);
    expect(flagSecureWanted(mode: SecureScreenMode.incognito, incognito: false), isFalse);
    expect(flagSecureWanted(mode: SecureScreenMode.never, incognito: true), isFalse);
  });

  test('the window flag goes through the platform channel on Android only', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final calls = <MethodCall>[];
    const channel = MethodChannel('yorin/platform');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await const SecureWindow().set(true);
    expect(calls, isEmpty);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await const SecureWindow().set(true);
    await const SecureWindow().set(false);
    expect(calls.map((c) => c.method), ['setSecureScreen', 'setSecureScreen']);
    expect(calls.map((c) => (c.arguments as Map)['enabled']), [true, false]);
  });
}

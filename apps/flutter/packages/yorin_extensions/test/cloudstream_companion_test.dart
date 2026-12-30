import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('yorin/cloudstream');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> platformCalls(String method, Map<String, Object?> args) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }

  test('info says whether the add-on is installed', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'info');
      return {'installed': true, 'versionName': '1.0.1', 'nightly': false, 'package': 'app.yorin.cloudstream'};
    });
    final info = await MethodChannelCloudStreamPlatform().info();
    expect(info.installed, isTrue);
    expect(info.versionName, '1.0.1');
  });

  test('a build without the plugin reports the add-on missing', () async {
    final platform = MethodChannelCloudStreamPlatform();
    expect((await platform.info()).installed, isFalse);
    expect((await platform.handshake()).state, HandshakeState.missing);
    expect((await platform.install()).ok, isFalse);
    expect(await platform.openSettings('A'), isFalse);
  });

  test('the handshake carries the port and token of the add-on server', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => {
          'state': 'connected',
          'port': 4242,
          'token': 'tok',
          'apiVersion': 1,
          'versionName': '1.0.1',
        });
    final shake = await MethodChannelCloudStreamPlatform().handshake();
    expect(shake.isConnected, isTrue);
    expect(shake.baseUrl, 'http://127.0.0.1:4242');
    expect(shake.token, 'tok');
    expect(shake.apiVersion, 1);
  });

  test('a handshake refused for the signing key is denied, an error is failed', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => {'state': 'denied'});
    expect((await MethodChannelCloudStreamPlatform().handshake()).state, HandshakeState.denied);
    messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'failed', message: 'boom'));
    final failed = await MethodChannelCloudStreamPlatform().handshake();
    expect(failed.state, HandshakeState.failed);
    expect(failed.message, 'boom');
  });

  test('install answers how it ended, and the stages reach the app while it runs', () async {
    final platform = MethodChannelCloudStreamPlatform();
    final stages = <CompanionEvent>[];
    final sub = platform.events().listen(stages.add);
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'install');
      await platformCalls('stage', {'stage': 'downloading'});
      await platformCalls('stage', {'stage': 'installing'});
      return {'ok': false, 'error': 'untrusted'};
    });
    final result = await platform.install();
    await Future<void>.delayed(Duration.zero);
    expect(result.ok, isFalse);
    expect(result.error, 'untrusted');
    expect([for (final e in stages) (e as CompanionStage).stage], [CompanionInstallStage.downloading, CompanionInstallStage.installing]);
    await sub.cancel();
  });

  test('an update says which version code it needs, and the version code of the add-on is read', () async {
    final platform = MethodChannelCloudStreamPlatform();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'info' => {'installed': true, 'versionName': '1.0.1', 'versionCode': 1, 'nightly': false},
        'install' => {'ok': false, 'error': 'conflict'},
        _ => true,
      };
    });
    expect((await platform.info()).versionCode, 1);
    expect((await platform.install(requiredVersionCode: 2)).error, 'conflict');
    expect(calls.last.arguments, {'requiredVersionCode': 2});
    expect(await platform.openInstallSettings(), isTrue);
    expect(await platform.openAddonRemoval(), isTrue);
    expect([for (final c in calls) c.method], ['info', 'install', 'openInstallSettings', 'openAddonRemoval']);
  });

  test('package changes and the settings call', () async {
    final platform = MethodChannelCloudStreamPlatform();
    final events = <CompanionEvent>[];
    final sub = platform.events().listen(events.add);
    await platformCalls('package', {'change': 'installed', 'pkgName': 'app.yorin.cloudstream'});
    await Future<void>.delayed(Duration.zero);
    expect((events.single as CompanionPackageChange).change, 'installed');
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return true;
    });
    expect(await platform.openSettings('Example'), isTrue);
    expect(seen!.method, 'openSettings');
    expect(seen!.arguments, {'internalName': 'Example'});
    await sub.cancel();
  });
}

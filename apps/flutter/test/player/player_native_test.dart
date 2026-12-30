import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/player_native_ports.dart';
import 'package:yorin/player/player_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ChannelPictureInPicture', () {
    const channel = MethodChannel('test/pip');
    final calls = <MethodCall>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'isAvailable' || call.method == 'enter';
      });
    });

    test('enters at a clamped aspect ratio and caches availability', () async {
      final pip = ChannelPictureInPicture(channel: channel);
      expect(await pip.enter(aspectRatio: 100), true);
      expect(await pip.isAvailable(), true);
      expect(calls.where((c) => c.method == 'isAvailable').length, 1);
      expect(calls.last.arguments['aspectRatio'], 2.39);
    });

    test('active follows the native changed call', () async {
      final pip = ChannelPictureInPicture(channel: channel);
      final seen = <bool>[];
      pip.active.listen(seen.add);
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        'test/pip',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('changed', {'active': true})),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen, [true]);
    });

    test('a missing native side means unavailable', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      final pip = ChannelPictureInPicture(channel: channel);
      expect(await pip.isAvailable(), false);
      expect(await pip.enter(aspectRatio: 1.7), false);
    });

    test('clampAspect handles junk', () {
      expect(ChannelPictureInPicture.clampAspect(double.nan), 16 / 9);
      expect(ChannelPictureInPicture.clampAspect(0.1), closeTo(0.4184, 0.001));
    });
  });

  group('ChannelBackgroundPlayback', () {
    const channel = MethodChannel('test/bg');
    final calls = <String>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return null;
      });
    });

    test('update is ignored before start, then sent; stop releases', () async {
      final bg = ChannelBackgroundPlayback(channel: channel);
      await bg.update(
          title: 't', duration: Duration.zero, position: Duration.zero, playing: true, rate: 1);
      expect(calls, isEmpty);
      await bg.start();
      await bg.start();
      await bg.update(
          title: 't', duration: const Duration(minutes: 1), position: Duration.zero, playing: true, rate: 1);
      await bg.stop();
      expect(calls, ['start', 'update', 'stop']);
    });

    test('parses commands and forwards them', () async {
      expect(ChannelBackgroundPlayback.parseCommand('seekBack'), PlayerRemoteCommand.seekBack);
      expect(ChannelBackgroundPlayback.parseCommand('nope'), isNull);
      final bg = ChannelBackgroundPlayback(channel: channel);
      final got = <PlayerRemoteCommand>[];
      final sub = bg.commands.listen(got.add);
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        'test/bg',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('command', {'name': 'next'})),
        (_) {},
      );
      await Future<void>.delayed(Duration.zero);
      expect(got, [PlayerRemoteCommand.next]);
      await sub.cancel();
    });
  });
}

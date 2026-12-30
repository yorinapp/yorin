import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('yorin/extensions');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('sends the method and its arguments as JSON and answers the result', () async {
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return '{"result":{"mangas":[],"hasNextPage":true}}';
    });

    final answer = await MethodChannelExtensionHost().call('popular', {'source': '123', 'page': 2});

    expect(seen!.method, 'call');
    final args = (seen!.arguments as Map).cast<String, Object?>();
    expect(args['method'], 'popular');
    expect(jsonDecode(args['json']! as String), {'source': '123', 'page': 2});
    expect(answer, {
      'result': {'mangas': <Object?>[], 'hasNextPage': true},
    });
  });

  test('a list result comes back under result', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => '{"result":[{"id":"1"}]}');
    expect(await MethodChannelExtensionHost().result('sources'), [
      {'id': '1'},
    ]);
  });

  test('an error answer throws its code and message', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => '{"error":{"code":"unknownSource","message":"no source 9"}}',
    );
    await expectLater(
      MethodChannelExtensionHost().call('popular', {'source': '9'}),
      throwsA(isA<ExtensionHostException>()
          .having((e) => e.code, 'code', 'unknownSource')
          .having((e) => e.message, 'message', 'no source 9')),
    );
  });

  test('the iOS stub answer is unsupported', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => '{"error":{"code":"unsupported","message":"not yet"}}',
    );
    await expectLater(
      MethodChannelExtensionHost().call('sources', {}),
      throwsA(isA<ExtensionHostException>().having((e) => e.isUnsupported, 'isUnsupported', true)),
    );
  });

  test('no plugin is reported as unsupported', () async {
    await expectLater(
      MethodChannelExtensionHost(channel: const MethodChannel('yorin/none')).call('sources', {}),
      throwsA(isA<ExtensionHostException>().having((e) => e.isUnsupported, 'isUnsupported', true)),
    );
  });

  test('a malformed answer throws', () {
    expect(() => MethodChannelExtensionHost.decodeAnswer('[]'), throwsA(isA<ExtensionHostException>()));
    expect(() => MethodChannelExtensionHost.decodeAnswer(null), throwsA(isA<ExtensionHostException>()));
  });

  test('an http error keeps its details', () {
    try {
      MethodChannelExtensionHost.decodeAnswer(
        '{"error":{"code":"http","message":"HTTP 403","details":{"status":403,"headers":{"server":"x"},"body":"b"}}}',
      );
      fail('should throw');
    } on ExtensionHostException catch (e) {
      expect(e.details?['status'], 403);
      expect((e.details?['headers'] as Map)['server'], 'x');
    }
  });

  test('events decode from JSON strings', () {
    final event = HostEvent.fromJson(
      (jsonDecode('{"type":"install","stage":"installed","pkgName":"a.b"}') as Map).cast<String, Object?>(),
    );
    expect(event.type, 'install');
    expect(event.stage, 'installed');
    expect(event.pkgName, 'a.b');
  });
}

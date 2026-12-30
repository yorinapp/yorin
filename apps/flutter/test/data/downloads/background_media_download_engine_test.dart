import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/background_media_download_engine.dart';
import 'package:yorin/data/downloads/media_download_engine.dart';
import 'package:yorin/data/downloads/media_download_models.dart';
import 'package:yorin/domain/media/hls_download_plan.dart' show DownloadResource;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.yorin/bg_download');
  final calls = <MethodCall>[];
  late Directory root;

  setUp(() {
    calls.clear();
    root = Directory.systemTemp.createTempSync('bgdl');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'ready') {
        return [
          {'type': 'finished', 'item': 'a', 'path': 'seg0.ts', 'bytes': 12},
        ];
      }
      return null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    root.deleteSync(recursive: true);
  });

  test('events that finished while Dart was away arrive after the handshake, live ones after them', () async {
    final engine = BackgroundMediaDownloadEngine(root: root);
    final seen = <MediaDownloadEvent>[];
    engine.events.listen(seen.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(calls.first.method, 'ready');
    expect((calls.first.arguments as Map)['root'], root.path);
    engine.emitNative({'type': 'progress', 'item': 'a', 'path': 'x', 'written': 5, 'expected': 10});
    await Future<void>.delayed(Duration.zero);
    expect(seen[0], isA<MediaFileFinished>());
    expect((seen[0] as MediaFileFinished).bytes, 12);
    expect((seen[1] as MediaFileProgress).expected, 10);
  });

  test('start sends only the files not done, with the headers and the Wi-Fi flag', () async {
    final engine = BackgroundMediaDownloadEngine(root: root);
    final item = MediaDownloadItem(
      episodeId: 1,
      mediaId: 2,
      sourceId: 3,
      mediaTitle: 'T',
      mediaKind: 0,
      episodeTitle: 'E',
      episodeNumber: 1,
      episodeUrl: '/e',
      queuedAt: 1,
      headers: {'Referer': 'https://x'},
      resources: [DownloadResource(path: 'a.ts', url: 'https://x/a.ts'), DownloadResource(path: 'b.ts', url: 'https://x/b.ts')],
      done: {'a.ts'},
    );
    engine.start(item, wifiOnly: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final start = calls.firstWhere((c) => c.method == 'start').arguments as Map;
    expect(start['wifiOnly'], true);
    expect(start['headers'], {'Referer': 'https://x'});
    expect(start['resources'], [
      {'path': 'b.ts', 'url': 'https://x/b.ts'},
    ]);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/downloads/download_network.dart';
import 'package:yorin/data/downloads/download_settings.dart';
import 'package:yorin/data/downloads/media_download_center.dart';
import 'package:yorin/data/downloads/media_download_engine.dart';
import 'package:yorin/data/downloads/media_download_models.dart';
import 'package:yorin/data/downloads/media_download_preparer.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/domain/media/hls_download_plan.dart';
import 'package:yorin/domain/media/media_models.dart';
import 'package:yorin/domain/media/mirror_health.dart';

MediaDownloadItem item(int episode, {int at = 1}) => MediaDownloadItem(
  episodeId: episode,
  mediaId: 5,
  sourceId: 9,
  mediaTitle: 'Show',
  mediaKind: 0,
  episodeTitle: 'S1·E$episode',
  episodeNumber: episode.toDouble(),
  episodeUrl: '/e/$episode',
  queuedAt: at,
);

const online = NetworkState(online: true, expensive: false);
const metered = NetworkState(online: true, expensive: true);
const offline = NetworkState(online: false, expensive: false);

Uint8List text(String s) => Uint8List.fromList(utf8.encode(s));

const media = '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nseg0.ts\n#EXTINF:4,\nseg1.ts\n#EXT-X-ENDLIST\n';
const master =
    '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720\n720/index.m3u8\n'
    '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360\n360/index.m3u8\n';

void main() {
  group('MediaDownloadQueue', () {
    test('enqueue refuses a second download of an episode unless the first failed', () {
      final queue = MediaDownloadQueue();
      expect(queue.enqueue(item(1)), isTrue);
      expect(queue.enqueue(item(1, at: 2)), isFalse);
      queue.fail(queue.items.single.id, 'x');
      expect(queue.enqueue(item(1, at: 3)), isTrue);
      expect(queue.items, hasLength(1));
      expect(queue.items.single.queuedAt, 3);
    });

    test('schedule starts up to the limit and waits on metered or offline networks', () {
      final queue = MediaDownloadQueue();
      for (var i = 1; i <= 3; i++) {
        queue.enqueue(item(i));
        queue.prepared(queue.itemForEpisode(i)!.id);
      }
      final first = queue.schedule(limit: 2, network: online, wifiOnly: true);
      expect(first.start, hasLength(2));
      final stopped = queue.schedule(limit: 2, network: metered, wifiOnly: true);
      expect(stopped.stop, hasLength(2));
      expect(queue.items.every((i) => i.phase == MediaDownloadPhase.waiting), isTrue);
      expect(queue.items.every((i) => i.waitingForWifi), isTrue);
      queue.schedule(limit: 2, network: offline, wifiOnly: false);
      expect(queue.items.first.waitingForWifi, isFalse);
      final back = queue.schedule(limit: 2, network: online, wifiOnly: true);
      expect(back.start, hasLength(2));
    });

    test('pause all stops scheduling until resumed', () {
      final queue = MediaDownloadQueue();
      queue.enqueue(item(1));
      queue.prepared(queue.items.single.id);
      queue.pauseAll();
      expect(queue.schedule(limit: 2, network: online, wifiOnly: false).start, isEmpty);
      queue.resume(queue.items.single.id);
      expect(queue.pausedAll, isFalse);
      expect(queue.items.single.phase, MediaDownloadPhase.preparing);
    });

    test('json round trip keeps what the center needs', () {
      final queue = MediaDownloadQueue();
      final i = item(1);
      queue.enqueue(i);
      i
        ..headers = {'Referer': 'x'}
        ..entryPath = 'index.m3u8'
        ..done = {'index.m3u8'}
        ..bytes = 12;
      final back = MediaDownloadQueue.fromJson((jsonDecode(jsonEncode(queue.toJson())) as Map).cast<String, Object?>());
      expect(back.items.single.id, i.id);
      expect(back.items.single.headers, {'Referer': 'x'});
      expect(back.items.single.done, {'index.m3u8'});
    });

    test('progress counts files, or bytes for a single file', () {
      final i = item(1);
      expect(i.progress, 0);
      i.expectedBytes = 100;
      i.bytes = 25;
      i.resources = [];
      // iOS MediaDownloadItem.progress: bytes over the known size when there is at most one required file.
      expect(i.progress, 0.25);
      i.resources = [
        const DownloadResource(url: 'u/a', path: 'a.ts'),
        const DownloadResource(url: 'u/b', path: 'b.ts'),
      ];
      i.done = {'a.ts'};
      expect(i.progress, 0.5, reason: 'several files count files, not bytes');
    });
  });

  group('MediaDownloadPreparer', () {
    MediaDownloadPreparer preparer(Map<String, String> bodies) => MediaDownloadPreparer(
      health: MirrorHealth(),
      fetch: (url, headers, range) async {
        final body = bodies[url.toString()];
        if (body == null) throw Exception('404');
        return FetchResult(data: text(body), statusCode: 200, url: url, contentRange: range == null ? null : 'bytes 0-0/5000');
      },
    );

    test('a master playlist picks the variant closest to the quality and localises it', () async {
      final plan = await preparer({'https://h.test/master.m3u8': master, 'https://h.test/720/index.m3u8': media})
          .planStream(MediaStream(url: 'https://h.test/master.m3u8', container: StreamContainer.hls), quality: 720);
      expect(plan.entryPath, 'index.m3u8');
      expect(plan.playlists.keys, containsAll(['index.m3u8', 'v/index.m3u8']));
      expect([for (final r in plan.resources) r.path], ['v/0.ts', 'v/1.ts']);
      expect(plan.resources.first.url, 'https://h.test/720/seg0.ts');
    });

    test('a live stream is refused and the next candidate is tried', () async {
      final p1 = preparer({'https://a.test/live.m3u8': '#EXTM3U\n#EXTINF:4,\nseg.ts\n', 'https://b.test/vod.m3u8': media});
      final plan = await p1.planFirst(
        [MediaStream(url: 'https://a.test/live.m3u8'), MediaStream(url: 'https://b.test/vod.m3u8')],
        quality: null,
        subtitles: false,
      );
      expect(plan.stream.url, 'https://b.test/vod.m3u8');
    });

    test('a single file reads its size from the range answer and saves subtitles up to the limit', () async {
      final plan = await preparer({'https://h.test/v.mp4': 'x'}).planFirst(
        [
          MediaStream(
            url: 'https://h.test/v.mp4',
            subtitles: [for (var i = 0; i < 20; i++) SubtitleRef(url: 'https://h.test/s$i.srt', label: 'S$i')],
          ),
        ],
        quality: null,
        subtitles: true,
      );
      expect(plan.entryPath, 'video.mp4');
      expect(plan.expectedBytes, 5000);
      expect(plan.subtitles, hasLength(DownloadKeys.mediaSubtitleLimit));
      expect(plan.resources.last.path, 'subs/11.srt');
    });

    test('nothing downloadable names the reason', () async {
      await expectLater(
        preparer({}).planFirst([MediaStream(url: 'https://h.test/x.m3u8')], quality: null, subtitles: false),
        throwsA(isA<MediaDownloadFailure>()),
      );
    });
  });

  group('MediaDownloadCenter', () {
    late Directory root;
    late _FakeEngine engine;

    MediaDownloadCenter build({NetworkState network = online, List<MediaStream>? streams}) {
      final store = SettingsStore(MemorySettingsBackend({DownloadKeys.mediaWifiOnly.name: true}));
      final center = MediaDownloadCenter(
        engine: engine,
        preparer: MediaDownloadPreparer(
          health: MirrorHealth(),
          fetch: (url, headers, range) async => FetchResult(data: text(media), statusCode: 200, url: url),
        ),
        settings: () => DownloadSettings(store),
        network: _FixedNetwork(network),
        resolver: (item) async => streams ?? [MediaStream(url: 'https://h.test/vod.m3u8', quality: '720p')],
      );
      return center;
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('yorin_media_test');
      engine = _FakeEngine(root);
    });

    tearDown(() async {
      // The index may still be saving when a test ends.
      for (var i = 0; i < 20 && await root.exists(); i++) {
        try {
          await root.delete(recursive: true);
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 300 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('prepares, downloads every file and plays the local copy', () async {
      final center = build();
      await center.start();
      center.download(item(1));
      await until(() => engine.started.isNotEmpty);
      expect(engine.started, hasLength(1));
      final running = center.queue.items.single;
      expect(running.phase, MediaDownloadPhase.downloading);
      expect(File(p.join(root.path, running.id, 'index.m3u8')).existsSync(), isTrue);
      for (final resource in running.resources) {
        File(p.join(root.path, running.id, resource.path)).createSync(recursive: true);
        engine.emit(MediaFileFinished(running.id, resource.path, 10));
      }
      await until(() => center.queue.items.single.phase == MediaDownloadPhase.downloaded);
      expect(center.downloaded, hasLength(1));
      final local = center.localStream(1)!;
      expect(local.stream.label, MediaDownloadCenter.localLabel);
      expect(local.stream.container, StreamContainer.hls);
      expect(MediaDownloadCenter.isLocal(local.stream), isTrue);
      expect(await File(p.join(root.path, 'index.json')).exists(), isTrue);
    });

    test('Wi-Fi only on a metered network waits instead of downloading', () async {
      final center = build(network: metered);
      await center.start();
      center.download(item(1));
      await until(() => center.queue.items.single.phase == MediaDownloadPhase.waiting);
      expect(center.queue.items.single.waitingForWifi, isTrue);
      expect(engine.started, isEmpty);
      center.networkChanged(online);
      await until(() => engine.started.isNotEmpty);
      expect(engine.started, hasLength(1));
    });

    test('no downloadable stream fails with the reason', () async {
      final center = build(streams: [MediaStream(url: 'magnet:?xt=urn:btih:abc')]);
      await center.start();
      center.download(item(1));
      await until(() => center.queue.items.single.phase == MediaDownloadPhase.failed);
      expect(center.queue.items.single.error, contains('torrents'));
    });

    test('delete after watching only deletes when the setting is on', () async {
      final center = build();
      await center.start();
      center.queue.enqueue(item(1));
      center.queue.complete(center.queue.items.single.id, 1);
      await center.watchedAndLeft(1);
      expect(center.items, hasLength(1));
    });

    test('a download finished elsewhere is adopted, saved, played locally, and not taken twice', () async {
      final center = build();
      await center.start();
      final done = item(7, at: 5)
        ..entryPath = 'video.mp4'
        ..bytes = 10;
      File(p.join(root.path, done.id, 'video.mp4')).createSync(recursive: true);
      expect(await center.adoptFinished(done), isTrue);
      expect(center.downloaded.single.id, done.id);
      expect(center.localStream(7), isNotNull);
      final saved = jsonDecode(await File(p.join(root.path, 'index.json')).readAsString()) as Map;
      expect((saved['items'] as List).single['phase'], 'downloaded');
      expect(await center.adoptFinished(item(7, at: 6)..entryPath = 'video.mp4'), isFalse, reason: 'the episode already has a download');
      await center.dispose();
      final restarted = build();
      await restarted.start();
      expect(restarted.downloaded.single.id, done.id);
    });

    test('a restart reads index.json and puts running items back in line', () async {
      final first = build();
      await first.start();
      first.download(item(1));
      await until(() => engine.started.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final second = build();
      await second.start();
      expect(second.items, hasLength(1));
      expect(second.items.single.phase, anyOf(MediaDownloadPhase.queued, MediaDownloadPhase.downloading));
    });
  });
}

class _FixedNetwork implements DownloadNetwork {
  _FixedNetwork(this.current);
  @override
  final NetworkState current;
  @override
  Stream<NetworkState> get changes => const Stream.empty();
  @override
  Future<bool> isCharging() async => true;
  @override
  Future<bool> allowsAutomatic({required bool onlyOnWifi}) async => true;
}

class _FakeEngine implements MediaDownloadEngine {
  _FakeEngine(this.root);
  @override
  final Directory root;
  final started = <String>[];
  final _events = StreamController<MediaDownloadEvent>.broadcast();

  void emit(MediaDownloadEvent event) => _events.add(event);

  @override
  Directory folder(String itemId) => Directory(p.join(root.path, itemId));
  @override
  Stream<MediaDownloadEvent> get events => _events.stream;
  @override
  void start(MediaDownloadItem item, {required bool wifiOnly}) => started.add(item.id);
  @override
  void stop(String itemId, {bool keepResumeData = true}) {}
  @override
  Future<void> remove(String itemId) async {
    final dir = folder(itemId);
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  void dispose() => _events.close();
}

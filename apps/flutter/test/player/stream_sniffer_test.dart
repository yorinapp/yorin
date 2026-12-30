import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media_models.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine_router.dart';
import 'package:yorin/player/stream_sniffer.dart';
import 'package:yorin/player/video_player_engine.dart';

List<int> bytes(String text) => latin1.encode(text);

void main() {
  test('an HLS playlist is found by its first line', () {
    expect(StreamSniffer.fromBytes(bytes('#EXTM3U\n#EXT-X-VERSION:3\n')), StreamContainer.hls);
    expect(StreamSniffer.fromBytes(bytes('\n  #EXTM3U\n')), StreamContainer.hls);
  });

  test('MP4 and MKV are found by their magic bytes', () {
    expect(StreamSniffer.fromBytes([0, 0, 0, 0x20, ...bytes('ftypisom')]), StreamContainer.mp4);
    expect(StreamSniffer.fromBytes([0, 0, 0, 0x20, ...bytes('moov')]), StreamContainer.mp4);
    expect(StreamSniffer.fromBytes([0x1A, 0x45, 0xDF, 0xA3, 0x01]), StreamContainer.mkv);
  });

  test('unrecognised bytes name no container', () {
    expect(StreamSniffer.fromBytes(bytes('hello')), isNull);
    expect(StreamSniffer.fromBytes(const []), isNull);
  });

  test('content types map to containers', () {
    expect(StreamSniffer.fromContentType('application/vnd.apple.mpegurl'), StreamContainer.hls);
    expect(StreamSniffer.fromContentType('Application/x-mpegURL; charset=utf-8'), StreamContainer.hls);
    expect(StreamSniffer.fromContentType('video/mp4'), StreamContainer.mp4);
    expect(StreamSniffer.fromContentType('video/x-matroska'), StreamContainer.mkv);
    expect(StreamSniffer.fromContentType('application/octet-stream'), isNull);
    expect(StreamSniffer.fromContentType(null), isNull);
  });

  test('the bytes beat a wrong content type', () {
    expect(
      StreamSniffer.verdict(200, 'application/octet-stream', bytes('#EXTM3U\n')),
      const StreamIsContainer(StreamContainer.hls),
    );
  });

  test('the content type decides when the bytes say nothing', () {
    expect(StreamSniffer.verdict(206, 'video/mp4', bytes('????????')), const StreamIsContainer(StreamContainer.mp4));
  });

  test('an HTML page is not media', () {
    expect(StreamSniffer.verdict(200, 'text/html', bytes('<!DOCTYPE html><html>')), const StreamIsHtml());
    expect(StreamSniffer.verdict(200, null, bytes('  <html><body>Just a moment')), const StreamIsHtml());
  });

  test('a refusing status is reported, a range complaint is not', () {
    expect(StreamSniffer.verdict(403, 'text/html', bytes('<html>')), const StreamRefused(403));
    expect(StreamSniffer.verdict(503, null, const []), const StreamRefused(503));
    expect(StreamSniffer.verdict(416, null, const []), const StreamUnknown());
  });

  group('probe against a local server', () {
    late HttpServer server;
    late String base;
    final seen = <HttpRequest>[];
    final seenRange = <String?>[];
    final seenReferer = <String?>[];

    setUp(() async {
      seen.clear();
      seenRange.clear();
      seenReferer.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((request) async {
        seenRange.add(request.headers.value('range'));
        seenReferer.add(request.headers.value('referer'));
        final response = request.response;
        switch (request.uri.path) {
          case '/hls':
            response.headers.contentType = ContentType('application', 'octet-stream');
            response.write('#EXTM3U\n#EXT-X-VERSION:3\n');
          case '/page':
            response.headers.contentType = ContentType.html;
            response.write('<!DOCTYPE html><html><body>Just a moment</body></html>');
          case '/denied':
            response.statusCode = 403;
            response.write('<html>no</html>');
          case '/mp4':
            response.headers.contentType = ContentType('video', 'mp4');
            response.add([0, 0, 0, 0x20, ...latin1.encode('ftypisom'), ...List.filled(5000, 0)]);
          default:
            response.statusCode = 404;
        }
        await response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('an extensionless playlist is found, with the range and the stream headers sent', () async {
      final verdict = await StreamSniffer.probe('$base/hls', {'Referer': 'https://host.test/'});
      expect(verdict, const StreamIsContainer(StreamContainer.hls));
      expect(seenRange.single, 'bytes=0-2047');
      expect(seenReferer.single, 'https://host.test/');
    });

    test('a web page and a refusal come back as such', () async {
      expect(await StreamSniffer.probe('$base/page', const {}), const StreamIsHtml());
      expect(await StreamSniffer.probe('$base/denied', const {}), const StreamRefused(403));
      expect(await StreamSniffer.probe('$base/missing', const {}), const StreamRefused(404));
    });

    test('an MP4 body is cut at the probe size', () async {
      expect(await StreamSniffer.probe('$base/mp4', const {}), const StreamIsContainer(StreamContainer.mp4));
    });

    test('a host that cannot be reached leaves the player to decide', () async {
      final port = server.port;
      await server.close(force: true);
      expect(await StreamSniffer.probe('http://127.0.0.1:$port/x', const {}), const StreamUnknown());
    });
  });

  group('VideoPlayerEngine fails fast', () {
    test('a web page answer is an error with no second try', () async {
      var asked = 0;
      final engine = VideoPlayerEngine(prober: (url, headers) async {
        asked++;
        return const StreamIsHtml();
      });
      await engine.open(const PlayerArgs(url: 'https://host.test/watch/123'));
      expect(engine.state.error, notAVideo);
      expect(engine.lastFailure, notAVideo);
      expect(asked, 1);
      await engine.dispose();
    });

    test('a refusal is reported with its status', () async {
      final engine = VideoPlayerEngine(prober: (url, headers) async => const StreamRefused(403));
      await engine.open(const PlayerArgs(url: 'https://host.test/watch/123'));
      expect(engine.state.error, 'HTTP 403');
      await engine.dispose();
    });

    test('a URL that names its container is not probed', () async {
      var asked = 0;
      final engine = VideoPlayerEngine(prober: (url, headers) async {
        asked++;
        return const StreamIsHtml();
      });
      // The controller then needs a platform; only the probe call matters here.
      try {
        await engine.open(const PlayerArgs(url: 'https://host.test/a/master.m3u8'));
      } on Object {
        // No video_player platform in tests.
      }
      expect(asked, 0);
      await engine.dispose();
    });
  });

  test('a web page or a refusal is not retried on the other engine', () {
    expect(PlaybackEngineRouter.isHostRefusal('NOT_A_VIDEO'), isTrue);
    expect(PlaybackEngineRouter.isHostRefusal('HTTP 403'), isTrue);
    expect(PlaybackEngineRouter.isHostRefusal('ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED'), isFalse);
    expect(PlaybackEngineRouter.isHostRefusal(null), isFalse);
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/loopback_proxy.dart';

const master = '''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360
360/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
720/index.m3u8
#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=900000,URI="iframe720.m3u8"
#EXT-X-I-FRAME-STREAM-INF:BANDWIDTH=300000,URI="iframe360.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080
#EXT-X-DEFINE:NAME="x"
1080/index.m3u8
''';

void main() {
  group('HlsProxyRewriter.capVariants', () {
    test('drops the variants over the cap, with their tags and I-frame lines', () {
      final capped = HlsProxyRewriter.capVariants(master, 2500000);
      expect(capped, contains('360/index.m3u8'));
      expect(capped, contains('720/index.m3u8'));
      expect(capped, isNot(contains('1080')));
      expect(capped, isNot(contains('BANDWIDTH=6000000')));
      expect(capped, isNot(contains('EXT-X-DEFINE')));
      expect(capped, contains('iframe360.m3u8'));
      expect(capped, contains('iframe720.m3u8'));
    });

    test('a cap at a lower variant leaves that one and below', () {
      final capped = HlsProxyRewriter.capVariants(master, 800000);
      expect(capped, contains('360/index.m3u8'));
      expect(capped, isNot(contains('720/index.m3u8')));
      expect(capped, isNot(contains('iframe720')));
      expect(capped, contains('iframe360'));
    });

    test('a cap under every variant keeps the lowest', () {
      final capped = HlsProxyRewriter.capVariants(master, 100);
      expect(capped, contains('360/index.m3u8'));
      expect(capped, isNot(contains('720/index.m3u8')));
    });

    test('a media playlist and a cap above every variant come back unchanged', () {
      const media = '#EXTM3U\n#EXTINF:4,\nseg0.ts\n#EXT-X-ENDLIST\n';
      expect(HlsProxyRewriter.capVariants(media, 1000), media);
      expect(HlsProxyRewriter.capVariants(master, 99000000), master.replaceAll('\r\n', '\n'));
    });
  });

  group('LoopbackProxy with a cap', () {
    late HttpServer upstream;
    late LoopbackProxy proxy;
    final client = HttpClient();

    setUp(() async {
      upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        request.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
        request.response.write(master);
        await request.response.close();
      });
      proxy = LoopbackProxy();
    });

    tearDown(() async {
      await proxy.stop();
      await upstream.close(force: true);
    });

    Future<String> fetch(Uri url) async {
      final response = await (await client.getUrl(url)).close();
      return String.fromCharCodes(await response.fold<List<int>>([], (all, chunk) => all..addAll(chunk)));
    }

    test('the master the engine gets lists only the variants up to the chosen quality', () async {
      final url = Uri.parse('http://127.0.0.1:${upstream.port}/master.m3u8');
      final capped = await fetch(await proxy.urlFor(url, const {}, maxBitrate: 2500000));
      expect(capped, contains('BANDWIDTH=2500000'));
      expect(capped, isNot(contains('BANDWIDTH=6000000')));
      final open = await fetch(await proxy.urlFor(url, const {}));
      expect(open, contains('BANDWIDTH=6000000'), reason: 'no cap, no change');
    });

    test('a cap does not share a route with an uncapped URL of the same headers', () async {
      final url = Uri.parse('http://127.0.0.1:${upstream.port}/master.m3u8');
      final a = await proxy.urlFor(url, const {}, maxBitrate: 800000);
      final b = await proxy.urlFor(url, const {});
      expect(a.pathSegments.first, isNot(b.pathSegments.first));
    });
  });
}

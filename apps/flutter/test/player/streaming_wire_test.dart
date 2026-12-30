// Streaming reliability around the player (`docs/streaming-reliability.md`, Plan): the engine switch both ways, the
// lookup's id budget and timeouts, the loopback proxy's pinned redirects and retry, the add-on User-Agent and the
// subtitle file hints.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_providers/core/stremio_streams.dart';
import 'package:yorin/features/media_sources/stream_lookup.dart';
import 'package:yorin/features/stremio/core/stremio_client.dart';
import 'package:yorin/player/hybrid_player_engine.dart';
import 'package:yorin/player/loopback_proxy.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine.dart';
import 'package:yorin/player/player_engine_router.dart';
import 'package:yorin/player/player_settings.dart';

class _Engine implements PlayerEngine {
  _Engine(this.name);
  final String name;
  final opened = <String>[];
  var disposed = false;
  final _states = StreamController<PlayerState>.broadcast(sync: true);

  @override
  PlayerState get state => const PlayerState();
  @override
  Stream<PlayerState> get states => _states.stream;
  @override
  Future<void> open(PlayerArgs args) async => opened.add(args.url);
  @override
  Future<void> dispose() async => disposed = true;
  @override
  bool get supportsVolumeBoost => false;
  @override
  bool get needsHeaderProxy => false;
  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) => const SizedBox();
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Http extends MediaHttp {
  final asked = <({String url, Map<String, String> headers})>[];

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) async {
    asked.add((url: url, headers: headers));
    return MediaHttpResponse.text(200, '{"streams":[]}');
  }
}

void main() {
  group('engine switch', () {
    test('an mpv start can move to the system engine once, and a rebuild makes a new engine', () async {
      final made = <_Engine>[];
      final engine = HybridPlayerEngine(
        preference: () => PlayerEnginePreference.automatic,
        ios: false,
        hasSystemEngine: true,
        makeMpv: () => (made..add(_Engine('mpv'))).last,
        makeSystem: () => (made..add(_Engine('system'))).last,
      );
      // Styled subtitles start on mpv; Media3 can open the file too.
      const args = PlayerArgs(url: 'https://a.example.org/v.mp4', styledSubtitles: true);
      await engine.open(args);
      expect(engine.activeKind, PlaybackEngineKind.mpv);
      expect(engine.canSwitchEngine, isTrue);
      engine.useOtherEngineNext();
      await engine.open(args);
      expect(engine.activeKind, PlaybackEngineKind.system);
      expect(engine.canSwitchEngine, isFalse, reason: 'once per stream');
      await engine.rebuild();
      expect(made.firstWhere((e) => e.name == 'system').disposed, isTrue);
      await engine.open(args);
      expect(made.where((e) => e.name == 'system').length, 2);
    });

    test('a torrent never moves to the system engine', () async {
      final engine = HybridPlayerEngine(
        preference: () => PlayerEnginePreference.automatic,
        ios: true,
        hasSystemEngine: true,
        makeMpv: () => _Engine('mpv'),
        makeSystem: () => _Engine('system'),
      );
      await engine.open(const PlayerArgs(url: 'http://127.0.0.1:9/t/0/v.mp4', waitsForPeers: true));
      expect(engine.canSwitchEngine, isFalse);
    });
  });

  group('lookup timers', () {
    setUp(StreamLookup.forgetAnswers);

    test("a provider's timer starts after its id lookup", () async {
      final ids = Completer<void>();
      var ran = false;
      final lookup = StreamLookup(
        key: 'ids',
        timeout: const Duration(milliseconds: 60),
        jobs: [
          StreamProviderJob(
            id: '1',
            name: 'One',
            before: () => ids.future,
            run: (_) async {
              ran = true;
              return StremioStreamResult();
            },
          ),
        ],
      );
      lookup.start();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(lookup.rows.single.state.isSearching, isTrue, reason: 'the id lookup is not the provider\'s time');
      ids.complete();
      await lookup.finished();
      expect(ran, isTrue);
      expect(lookup.rows.single.state.phase, LookupPhase.answered);
      lookup.dispose();
    });

    test('add-ons get 25 s, plugins 30 s, the id lookup 8 s', () {
      expect(StreamLookup.providerTimeout, const Duration(seconds: 25));
      expect(StreamLookup.pluginTimeout, const Duration(seconds: 30));
      expect(StreamLookup.beforeTimeout, const Duration(seconds: 8));
      expect(StremioClient(http: _Http()).streamTimeout, const Duration(seconds: 25));
    });
  });

  test('add-on calls send Yorin/<version>', () async {
    final http = _Http();
    final client = StremioClient(http: http, userAgent: 'Yorin/1.2.3');
    await client.streams('https://addon.example.org/manifest.json', type: 'movie', videoId: 'tt1');
    expect(http.asked.single.headers['User-Agent'], 'Yorin/1.2.3');
  });

  group('loopback proxy', () {
    late HttpServer upstream;
    final hits = <String>[];
    var failNext = 0;

    setUp(() async {
      hits.clear();
      failNext = 0;
      upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((request) async {
        hits.add(request.uri.path);
        if (request.uri.path == '/start') {
          await request.response.redirect(Uri.parse('/final.mp4'));
          return;
        }
        if (failNext > 0) {
          failNext--;
          request.response.statusCode = 503;
          await request.response.close();
          return;
        }
        request.response.headers.contentType = ContentType('video', 'mp4');
        request.response.add(List.filled(32, 0x00));
        await request.response.close();
      });
    });

    tearDown(() => upstream.close(force: true));

    Future<HttpClientResponse> get(Uri url, {String? range}) async {
      final client = HttpClient();
      final request = await client.getUrl(url);
      if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
      final response = await request.close();
      await response.drain<void>();
      client.close();
      return response;
    }

    test('a redirect is pinned for the next Range request, and the add-on headers are on the answer', () async {
      final proxy = LoopbackProxy();
      final start = Uri.parse('http://127.0.0.1:${upstream.port}/start');
      final url = await proxy.urlFor(start, const {'Referer': 'https://example.org/'}, responseHeaders: const {'X-Example': '1'});
      final first = await get(url);
      expect(first.statusCode, 200);
      expect(first.headers.value('x-example'), '1');
      expect(proxy.pinnedFor(start)?.path, '/final.mp4');
      await get(url, range: 'bytes=0-15');
      expect(hits, ['/start', '/final.mp4', '/final.mp4']);
      await proxy.stop();
    });

    test('a 5xx upstream answer is asked once more', () async {
      final proxy = LoopbackProxy();
      failNext = 1;
      final url = await proxy.urlFor(Uri.parse('http://127.0.0.1:${upstream.port}/v.mp4'), const {'Referer': 'https://example.org/'});
      final response = await get(url);
      expect(response.statusCode, 200);
      expect(hits, ['/v.mp4', '/v.mp4']);
      await proxy.stop();
    });
  });

  group('subtitle hints', () {
    test('the file name comes from the URL when the add-on gives none', () {
      expect(SubtitleFileHints.filenameFromUrl('https://cdn.example.org/a/Show.S01E02.1080p.mkv?token=x'),
          'Show.S01E02.1080p.mkv');
      expect(SubtitleFileHints.filenameFromUrl('https://cdn.example.org/a/My%20Movie.mp4'), 'My Movie.mp4');
      expect(SubtitleFileHints.filenameFromUrl('https://cdn.example.org/play/12345'), isNull);
    });

    test('OpenSubtitles hash: size plus the first and last 64 KiB as little-endian words, mod 2^64', () {
      final zeros = List.filled(OpenSubtitlesHash.chunk, 0);
      expect(OpenSubtitlesHash.compute(size: 131072, head: zeros, tail: zeros), '0000000000020000');
      // One word of all ones in the head wraps the sum: 0xFFFFFFFFFFFFFFFF + 131072 = 0x1FFFF.
      final ones = [...List.filled(8, 0xFF), ...List.filled(OpenSubtitlesHash.chunk - 8, 0)];
      expect(OpenSubtitlesHash.compute(size: 131072, head: ones, tail: zeros), '000000000001ffff');
      // A carry from the low half into the high half.
      final low = [0xFF, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0, ...List.filled(OpenSubtitlesHash.chunk - 8, 0)];
      expect(OpenSubtitlesHash.compute(size: 131072, head: low, tail: zeros), '000000010001ffff');
      expect(OpenSubtitlesHash.compute(size: 100, head: zeros, tail: zeros), isNull);
    });

    test('the OpenSubtitles request carries the hints', () {
      final url = OpenSubtitlesAddon.url(
        imdbId: 'tt1',
        season: 1,
        episode: 2,
        hints: const SubtitleFileHints(filename: 'Show S01E02.mkv', videoSize: 5, videoHash: 'abc'),
      );
      expect(url, endsWith('/subtitles/series/tt1:1:2/videoHash=abc&videoSize=5&filename=Show%20S01E02.mkv.json'));
      expect(OpenSubtitlesAddon.url(imdbId: 'tt1'), endsWith('/subtitles/movie/tt1.json'));
    });
  });
}

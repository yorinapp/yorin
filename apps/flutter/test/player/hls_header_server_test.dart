import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/hls_header_server.dart';

void main() {
  late HlsHeaderServer server;
  final client = HttpClient();

  setUp(() async {
    server = await HlsHeaderServer.start(playlists: fixturePlaylists(fixturesDirectory()));
  });
  tearDown(() => server.close());

  Future<(int, List<int>)> get(String path, {String? referer, String? userAgent}) async {
    final request = await client.getUrl(server.base.resolve(path));
    request.headers.removeAll(HttpHeaders.userAgentHeader);
    if (referer != null) request.headers.set(HttpHeaders.refererHeader, referer);
    if (userAgent != null) request.headers.set(HttpHeaders.userAgentHeader, userAgent);
    final response = await request.close();
    final body = await response.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
    return (response.statusCode, body);
  }

  test('the embedded playlist equals contracts/fixtures/hls/media.m3u8', () {
    expect(fixtureMediaPlaylist, File('${fixturesDirectory().path}/media.m3u8').readAsStringSync());
  });

  test('403 unless both Referer and User-Agent match', () async {
    expect((await get('media.m3u8')).$1, 403);
    expect((await get('media.m3u8', referer: defaultReferer)).$1, 403);
    expect((await get('media.m3u8', userAgent: defaultUserAgent)).$1, 403);
    expect((await get('seg0.ts', referer: 'https://other.example/', userAgent: defaultUserAgent)).$1, 403);
    expect(server.requests.every((r) => r.status == 403), isTrue);
  });

  test('serves the fixture playlists and a segment with the headers', () async {
    final media = await get('media.m3u8', referer: defaultReferer, userAgent: defaultUserAgent);
    expect(media.$1, 200);
    expect(String.fromCharCodes(media.$2), fixtureMediaPlaylist);
    final master = await get('master.m3u8', referer: defaultReferer, userAgent: defaultUserAgent);
    expect(String.fromCharCodes(master.$2), startsWith('#EXTM3U'));
    final variant = await get('1080/index.m3u8', referer: defaultReferer, userAgent: defaultUserAgent);
    expect(String.fromCharCodes(variant.$2), fixtureMediaPlaylist);
    final segment = await get('seg0.ts', referer: defaultReferer, userAgent: defaultUserAgent);
    expect(segment.$1, 200);
    expect(segment.$2.length % 188, 0);
    expect((await get('nope.mp4', referer: defaultReferer, userAgent: defaultUserAgent)).$1, 404);
  });

  group('silentAacTransportStream', () {
    final ts = silentAacTransportStream(const Duration(seconds: 10));

    test('188-byte packets, each with the sync byte', () {
      expect(ts.length % 188, 0);
      for (var i = 0; i < ts.length; i += 188) {
        expect(ts[i], 0x47, reason: 'packet ${i ~/ 188}');
      }
    });

    test('PAT and PMT first, with valid CRCs', () {
      int pid(int packet) => ((ts[packet * 188 + 1] & 0x1F) << 8) | ts[packet * 188 + 2];
      expect(pid(0), 0x0000);
      expect(pid(1), 0x1000);
      for (final packet in [0, 1]) {
        final start = packet * 188 + 5;
        final length = ((ts[start + 1] & 0x0F) << 8) | ts[start + 2];
        // The CRC over a section including its own CRC is 0.
        expect(mpegCrc32(ts.sublist(start, start + 3 + length)), 0);
      }
    });

    test('carries 10 s of ADTS frames in PES packets, continuity counters in order', () {
      // Demux the audio PID: payloads after header and adaptation field, then PES headers stripped.
      final stream = <int>[];
      var expected = 0;
      for (var i = 2 * 188; i < ts.length; i += 188) {
        expect(((ts[i + 1] & 0x1F) << 8) | ts[i + 2], 0x0101);
        expect(ts[i + 3] & 0x0F, expected);
        expected = (expected + 1) & 0x0F;
        final hasAdaptation = ts[i + 3] & 0x20 != 0;
        final payload = i + 4 + (hasAdaptation ? 1 + ts[i + 4] : 0);
        stream.addAll(ts.sublist(payload, i + 188));
      }
      final audio = <int>[];
      var at = 0;
      while (at < stream.length) {
        expect(stream.sublist(at, at + 4), [0, 0, 1, 0xC0]);
        final pesLength = (stream[at + 4] << 8) | stream[at + 5];
        final headerLength = stream[at + 8];
        audio.addAll(stream.sublist(at + 9 + headerLength, at + 6 + pesLength));
        at += 6 + pesLength;
      }
      final frames = (10 * 44100 / 1024).ceil();
      expect(audio.length, frames * silentAdtsFrame.length);
      for (var f = 0; f < frames; f++) {
        expect(audio.sublist(f * 11, f * 11 + 11), silentAdtsFrame);
      }
    });

    test('the ADTS header declares an 11-byte AAC-LC mono 44.1 kHz frame', () {
      expect(silentAdtsFrame.length, 11);
      expect(silentAdtsFrame[0], 0xFF);
      expect(silentAdtsFrame[1] & 0xF6, 0xF0); // sync, layer 0
      expect((silentAdtsFrame[2] >> 6) + 1, 2); // audio object type 2: AAC-LC
      expect((silentAdtsFrame[2] >> 2) & 0x0F, 4); // 44100 Hz
      final channels = ((silentAdtsFrame[2] & 1) << 2) | (silentAdtsFrame[3] >> 6);
      expect(channels, 1);
      final length = ((silentAdtsFrame[3] & 3) << 11) | (silentAdtsFrame[4] << 3) | (silentAdtsFrame[5] >> 5);
      expect(length, 11);
    });
  });
}

// A local HLS server that answers 403 unless the request carries the expected Referer AND User-Agent: the proof
// that the player sends a stream's headers on every playlist and segment request (docs/flutter-rewrite.md section 4).
//
//   dart run tool/hls_header_server.dart [--port 8089] [--referer URL] [--user-agent UA]
//
// It serves contracts/fixtures/hls/master.m3u8 and media.m3u8. The fixture's segment (`seg0.ts`, 10 s) is not
// committed: it is generated at runtime in memory as a valid MPEG-TS stream of silent AAC-LC audio, so no ffmpeg and
// no binary in the repo are needed. The integration test runs the same server inside the app (on the device's
// loopback), with the embedded copy of media.m3u8 below.
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

const defaultReferer = 'https://player.yorin.test/watch/1';
const defaultUserAgent = 'YorinHlsProbe/1.0 (KHTML, like Gecko)';

/// contracts/fixtures/hls/media.m3u8, embedded for the on-device test (a host test keeps it equal to the file).
/// The fixture has CRLF line ends on purpose (playlist parsers must take them), so this copy does too.
const fixtureMediaPlaylist = '#EXTM3U\r\n#EXT-X-TARGETDURATION:10\r\n#EXTINF:10.0,\r\nseg0.ts\r\n#EXT-X-ENDLIST\r\n';

/// One request the server answered.
typedef ServedRequest = ({String path, int status, String? referer, String? userAgent});

class HlsHeaderServer {
  HlsHeaderServer._(this._server, this.requests);

  final HttpServer _server;

  /// Every request answered, in order.
  final List<ServedRequest> requests;

  Uri get base => Uri.parse('http://${_server.address.address}:${_server.port}');

  /// Serves [playlists] (path without the leading slash → text) and a generated segment for any `*.ts` path.
  /// A `*/index.m3u8` path with no playlist of its own gets `media.m3u8`, so the fixture's master resolves.
  static Future<HlsHeaderServer> start({
    required Map<String, String> playlists,
    String referer = defaultReferer,
    String userAgent = defaultUserAgent,
    Object? address,
    int port = 0,
    Duration segmentLength = const Duration(seconds: 10),
  }) async {
    final segment = silentAacTransportStream(segmentLength);
    final requests = <ServedRequest>[];
    Response handle(Request request) {
      final path = request.url.path;
      final gotReferer = request.headers['referer'];
      final gotAgent = request.headers['user-agent'];
      Response respond(Response response) {
        requests.add((path: path, status: response.statusCode, referer: gotReferer, userAgent: gotAgent));
        return response;
      }

      if (gotReferer != referer || gotAgent != userAgent) {
        return respond(Response.forbidden('Referer and User-Agent required'));
      }
      final playlist = playlists[path] ?? (path.endsWith('index.m3u8') ? playlists['media.m3u8'] : null);
      if (playlist != null) {
        return respond(Response.ok(playlist, headers: {'content-type': 'application/vnd.apple.mpegurl'}));
      }
      if (path.endsWith('.ts')) {
        return respond(Response.ok(segment, headers: {'content-type': 'video/mp2t'}));
      }
      return respond(Response.notFound('No $path'));
    }

    final server = await shelf_io.serve(handle, address ?? InternetAddress.loopbackIPv4, port);
    return HlsHeaderServer._(server, requests);
  }

  Future<void> close() => _server.close(force: true);
}

// MARK: MPEG-TS of silent AAC

const _sampleRate = 44100;
const _samplesPerFrame = 1024;
const _framesPerPes = 8;
const _pmtPid = 0x1000;
const _audioPid = 0x0101;
const _startPts = 126000; // 1.4 s, where ffmpeg's muxer starts too.

/// [length] of silent mono AAC-LC at 44.1 kHz in ADTS, muxed as MPEG-TS (PAT, PMT, then PES packets with PTS and
/// a PCR). Every packet is 188 bytes and starts with the 0x47 sync byte.
Uint8List silentAacTransportStream(Duration length) {
  final frames = (length.inMicroseconds * _sampleRate / 1000000 / _samplesPerFrame).ceil();
  final out = BytesBuilder(copy: false);
  final counters = <int, int>{};
  int next(int pid) => counters[pid] = ((counters[pid] ?? -1) + 1) & 0x0F;

  out.add(_psiPacket(0x0000, next(0), _pat()));
  out.add(_psiPacket(_pmtPid, next(_pmtPid), _pmt()));
  for (var first = 0; first < frames; first += _framesPerPes) {
    final count = (frames - first).clamp(0, _framesPerPes);
    final pts = _startPts + first * _samplesPerFrame * 90000 ~/ _sampleRate;
    final payload = BytesBuilder(copy: false);
    for (var i = 0; i < count; i++) {
      payload.add(silentAdtsFrame);
    }
    for (final packet in _pesPackets(_pes(payload.takeBytes(), pts), pcr: pts - 9000, next: () => next(_audioPid))) {
      out.add(packet);
    }
  }
  return out.takeBytes();
}

/// One ADTS frame (7-byte header, no CRC) holding one AAC-LC raw data block of silence: a single channel element
/// with max_sfb 0 (no spectral data), then ID_END.
final Uint8List silentAdtsFrame = () {
  const payload = [0x00, 0xC8, 0x00, 0x07];
  const length = 7 + 4;
  return Uint8List.fromList([
    0xFF, 0xF1, // sync, MPEG-4, layer 0, no CRC
    (1 << 6) | (4 << 2), // AAC-LC, 44.1 kHz, channel config high bit 0
    (1 << 6) | (length >> 11), // channel config 1 (mono)
    (length >> 3) & 0xFF,
    ((length & 7) << 5) | 0x1F, // buffer fullness 0x7FF (VBR)
    0xFC, // one raw data block
    ...payload,
  ]);
}();

List<int> _pat() => _section(0x00, 0x0001, [0x00, 0x01, 0xE0 | (_pmtPid >> 8), _pmtPid & 0xFF]);

List<int> _pmt() => _section(0x02, 0x0001, [
      0xE0 | (_audioPid >> 8), _audioPid & 0xFF, // PCR PID
      0xF0, 0x00, // no program descriptors
      0x0F, 0xE0 | (_audioPid >> 8), _audioPid & 0xFF, 0xF0, 0x00, // AAC in ADTS
    ]);

/// A PSI section with the long header and its CRC.
List<int> _section(int tableId, int idExtension, List<int> body) {
  final length = 5 + body.length + 4;
  final section = [
    tableId,
    0xB0 | (length >> 8),
    length & 0xFF,
    idExtension >> 8,
    idExtension & 0xFF,
    0xC1, // version 0, current
    0x00,
    0x00,
    ...body,
  ];
  final crc = mpegCrc32(section);
  return [...section, crc >> 24, (crc >> 16) & 0xFF, (crc >> 8) & 0xFF, crc & 0xFF];
}

Uint8List _psiPacket(int pid, int counter, List<int> section) {
  final packet = Uint8List(188)..fillRange(0, 188, 0xFF);
  packet.setAll(0, [0x47, 0x40 | (pid >> 8), pid & 0xFF, 0x10 | counter, 0x00]);
  packet.setAll(5, section);
  return packet;
}

List<int> _pes(List<int> data, int pts) {
  final length = 3 + 5 + data.length;
  return [
    0x00, 0x00, 0x01, 0xC0, // audio stream 0
    length >> 8, length & 0xFF,
    0x80, 0x80, 0x05, // PTS only
    0x21 | ((pts >> 29) & 0x0E),
    (pts >> 22) & 0xFF,
    ((pts >> 14) & 0xFE) | 1,
    (pts >> 7) & 0xFF,
    ((pts << 1) & 0xFE) | 1,
    ...data,
  ];
}

/// Splits one PES into 188-byte packets; the first carries a PCR, the last is padded with adaptation stuffing.
Iterable<Uint8List> _pesPackets(List<int> pes, {required int pcr, required int Function() next}) sync* {
  var offset = 0;
  var first = true;
  while (offset < pes.length) {
    final remaining = pes.length - offset;
    // The adaptation field's body (after its length byte), or null for none.
    List<int>? adaptation = first ? [0x50, ..._pcr(pcr)] : null; // random access, PCR
    var room = 184 - (adaptation == null ? 0 : 1 + adaptation.length);
    if (remaining < room) {
      // Stuff the adaptation field so the payload ends the packet exactly.
      if (adaptation != null) {
        adaptation.addAll(List.filled(room - remaining, 0xFF));
      } else {
        final size = 184 - remaining; // length byte included
        adaptation = size == 1 ? <int>[] : [0x00, ...List.filled(size - 2, 0xFF)];
      }
      room = remaining;
    }
    final packet = BytesBuilder(copy: false)
      ..add([
        0x47,
        (first ? 0x40 : 0x00) | (_audioPid >> 8),
        _audioPid & 0xFF,
        (adaptation == null ? 0x10 : 0x30) | next(),
      ]);
    if (adaptation != null) packet.add([adaptation.length, ...adaptation]);
    packet.add(pes.sublist(offset, offset + room));
    final bytes = packet.takeBytes();
    assert(bytes.length == 188, 'TS packet is ${bytes.length} bytes');
    yield bytes;
    offset += room;
    first = false;
  }
}

/// A 6-byte PCR field: 33-bit base, 6 reserved bits, 9-bit extension 0.
List<int> _pcr(int base) => [
      (base >> 25) & 0xFF,
      (base >> 17) & 0xFF,
      (base >> 9) & 0xFF,
      (base >> 1) & 0xFF,
      ((base & 1) << 7) | 0x7E,
      0x00,
    ];

/// CRC-32/MPEG-2 (polynomial 0x04C11DB7, initial 0xFFFFFFFF, no reflection, no final xor).
int mpegCrc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte << 24;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 0x80000000) != 0 ? ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF : (crc << 1) & 0xFFFFFFFF;
    }
  }
  return crc;
}

// MARK: CLI

/// contracts/fixtures/hls, found from the working directory upwards.
Directory fixturesDirectory([Directory? from]) {
  var dir = (from ?? Directory.current).absolute;
  while (true) {
    final candidate = Directory('${dir.path}/contracts/fixtures/hls');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('contracts/fixtures/hls not found above ${Directory.current.path}');
    dir = parent;
  }
}

Map<String, String> fixturePlaylists(Directory fixtures) => {
      for (final name in const ['master.m3u8', 'media.m3u8'])
        name: File('${fixtures.path}/$name').readAsStringSync(),
    };

Future<void> main(List<String> args) async {
  String option(String name, String fallback) {
    final at = args.indexOf('--$name');
    return at >= 0 && at + 1 < args.length ? args[at + 1] : fallback;
  }

  final server = await HlsHeaderServer.start(
    playlists: fixturePlaylists(fixturesDirectory()),
    referer: option('referer', defaultReferer),
    userAgent: option('user-agent', defaultUserAgent),
    address: InternetAddress.anyIPv4,
    port: int.parse(option('port', '8089')),
  );
  stdout
    ..writeln('HLS header server on ${server.base} (emulator: http://10.0.2.2:${server.base.port})')
    ..writeln('  media:  /media.m3u8   master: /master.m3u8')
    ..writeln('  needs Referer: ${option('referer', defaultReferer)}')
    ..writeln('  needs User-Agent: ${option('user-agent', defaultUserAgent)}');
  ProcessSignal.sigint.watch().listen((_) async {
    await server.close();
    exit(0);
  });
}

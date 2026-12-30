import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/servers/jellyfin_resolver.dart';
import 'package:yorin/features/servers/lan_crypto.dart';
import 'package:yorin/features/servers/lan_discovery.dart';
import 'package:yorin/features/servers/smb2_client.dart';
import 'package:yorin/features/servers/smb_dart_backend.dart';
import 'package:yorin/features/servers/tv_transfer.dart';

String hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('crypto', () {
    test('md4 vectors', () {
      expect(hex(md4([])), '31d6cfe0d16ae931b73c59d7e0c089c0');
      expect(hex(md4(ascii.encode('abc'))), 'a448017aaf21d8525fc10ae87aa6729d');
    });

    test('aes-256-gcm matches NIST and CryptoKit', () {
      expect(hex(AesGcm(Uint8List(32)).seal(Uint8List(16), nonce: Uint8List(12))),
          'cea7403d4d606b6e074ec5d3baf39d18d0d1c8a799996bf0265b98b5d48ab919');
      final key = Uint8List.fromList(List.generate(32, (i) => i));
      final plain = Uint8List.fromList(List.generate(37, (i) => (i * 7) & 255));
      final nonce = List.generate(12, (i) => i + 1);
      final sealed = AesGcm(key).seal(plain, nonce: nonce, aad: ascii.encode('hello'));
      expect(hex(sealed),
          '05ed54c0f0b7dab7749d250a4448884132349f7b1bfeca6409f04f995a7da41c6403752a92cffe0ddb6a9b2bf8c40bdbff9a89a14c');
      expect(AesGcm(key).open(sealed, nonce: nonce, aad: ascii.encode('hello')), plain);
      sealed[0] ^= 1;
      expect(AesGcm(key).open(sealed, nonce: nonce, aad: ascii.encode('hello')), isNull);
    });
  });

  group('ntlm', () {
    test('NTLMv2 proof for the MS-NLMP test vector', () {
      // MS-NLMP 4.2.4: user "User", domain "Domain", password "Password".
      final ntowf = Ntlm.hmacMd5(md4(Ntlm.utf16le('Password')), Ntlm.utf16le('USERDomain'));
      expect(hex(ntowf), '0c868a403bfd7a93a3001ef22ef02e3f');
    });

    test('type 1 and spnego wrapping', () {
      final type1 = Ntlm.negotiate();
      expect(ascii.decode(type1.sublist(0, 7)), 'NTLMSSP');
      final token = Spnego.init(type1);
      expect(token.first, 0x60);
      expect(Spnego.unwrap(token), type1);
      expect(Spnego.response(type1).first, 0xa1);
    });
  });

  group('smb', () {
    test('directory entries parse', () {
      // One FileBothDirectoryInformation entry named "a.mkv" (94 byte header + name).
      final name = Ntlm.utf16le('a.mkv');
      final entry = ByteData(94 + name.length);
      entry.setUint32(0, 0, Endian.little);
      entry.setUint64(40, 1234, Endian.little);
      entry.setUint32(56, 0x20, Endian.little);
      entry.setUint32(60, name.length, Endian.little);
      final bytes = entry.buffer.asUint8List()..setRange(94, 94 + name.length, name);
      final body = Uint8List(8 + bytes.length);
      final view = ByteData.sublistView(body);
      view.setUint16(0, 9, Endian.little);
      view.setUint16(2, 72, Endian.little);
      view.setUint32(4, bytes.length, Endian.little);
      body.setRange(8, body.length, bytes);
      final entries = Smb2Connection.parseDirectory(body);
      expect(entries.single.name, 'a.mkv');
      expect(entries.single.size, 1234);
      expect(entries.single.folder, isFalse);
    });

    test('range header', () {
      expect(DartSmbBackend.parseRange('bytes=0-99', 1000), (0, 99));
      expect(DartSmbBackend.parseRange('bytes=900-', 1000), (900, 999));
      expect(DartSmbBackend.parseRange('bytes=-100', 1000), (900, 999));
      expect(DartSmbBackend.parseRange('bytes=2000-', 1000), isNull);
      expect(DartSmbBackend.parseRange(null, 1000), isNull);
    });
  });

  group('mdns', () {
    test('parses a PTR, SRV and A answer with compressed names', () {
      final out = BytesBuilder();
      void name(List<String> labels) {
        for (final l in labels) {
          out
            ..addByte(l.length)
            ..add(ascii.encode(l));
        }
        out.addByte(0);
      }

      out.add([0, 0, 0x84, 0, 0, 0, 0, 3, 0, 0, 0, 0]);
      // PTR _yorin._tcp.local -> Nas._yorin._tcp.local
      name(['_yorin', '_tcp', 'local']);
      out.add([0, 12, 0, 1, 0, 0, 0x0e, 0x10]);
      final inst = [3, ...ascii.encode('Nas'), 0xC0, 12];
      out.add([0, inst.length, ...inst]);
      // SRV Nas._yorin._tcp.local -> nas.local:8080 (name = pointer to the PTR's rdata)
      final rdataOffset = 12 + 1 + 6 + 1 + 4 + 1 + 5 + 1 + 4 + 4 + 2;
      out.add([0xC0, rdataOffset, 0, 33, 0, 1, 0, 0, 0x0e, 0x10]);
      final host = [3, ...ascii.encode('nas'), 5, ...ascii.encode('local'), 0];
      out.add([0, 6 + host.length, 0, 0, 0, 0, 0x1F, 0x90, ...host]);
      // A nas.local -> 192.168.1.20
      out.add([...host, 0, 1, 0, 1, 0, 0, 0x0e, 0x10, 0, 4, 192, 168, 1, 20]);
      final records = Dns.parse(out.toBytes());
      final book = MdnsBook();
      expect(book.apply(records), isTrue);
      expect(book.instances.single, 'Nas._yorin._tcp.local');
      expect(MdnsBook.label('Nas._yorin._tcp.local'), 'Nas');
      expect(book.addressOf('Nas._yorin._tcp.local'), 'http://192.168.1.20:8080');
    });
  });

  group('send to tv', () {
    final key = base64Url.encode(List.generate(32, (i) => i)).replaceAll('=', '');

    test('invite parsing', () {
      final invite = TvTransferInvite.parse('yorin-transfer://192.168.1.50:8765?t=abc&k=$key&v=1');
      expect(invite, isNotNull);
      expect(invite!.host, '192.168.1.50');
      expect(invite.port, 8765);
      expect(invite.token, 'abc');
      expect(invite.key.length, 32);
      expect(invite.endpoint.toString(), 'http://192.168.1.50:8765/transfer');
      expect(TvTransferInvite.parse('yorin-transfer://192.168.1.50:8765?t=abc&k=$key&v=2'), isNull);
      expect(TvTransferInvite.parse('https://example.com'), isNull);
      expect(TvTransferInvite.parse('yorin-transfer://host:1?t=abc&k=AAAA&v=1'), isNull);
    });

    test('seal opens with the same key and token only', () {
      final invite = TvTransferInvite.parse('yorin-transfer://h:1?t=tok&k=$key&v=1')!;
      final sealed = invite.seal(utf8.encode('{"v":1}'));
      expect(TvTransferCrypto.open(sealed, key: invite.key, token: 'tok'), utf8.encode('{"v":1}'));
      expect(TvTransferCrypto.open(sealed, key: invite.key, token: 'other'), isNull);
    });

    test('payload JSON uses the Android names', () {
      final payload = TvTransferPayload(
        from: 'flutter',
        device: 'Phone',
        backup: Uint8List.fromList([1, 2, 3]),
        trackers: const [TvTransferTracker(id: 'anilist', accessToken: 't', userId: '5')],
        addons: const [TvTransferAddon(url: 'u', manifest: '{}', enabled: true)],
        needsLogin: const ['MyAnimeList'],
      );
      final json = jsonDecode(utf8.decode(payload.encoded())) as Map<String, Object?>;
      expect(json['v'], 1);
      expect(json['from'], 'flutter');
      expect(json['backup'], base64.encode([1, 2, 3]));
      expect((json['trackers']! as List).single, {'id': 'anilist', 'accessToken': 't', 'userId': '5'});
      expect(json['needsLogin'], ['MyAnimeList']);
      expect(json.keys, containsAll(['mangaSources', 'mediaSourceRepos', 'mediaSources', 'skipped', 'settings']));
    });
  });

  group('jellyfin resolver', () {
    final answer = {
      'PlaySessionId': 'ps1',
      'MediaSources': [
        {
          'Id': 'a',
          'Container': 'mkv',
          'Name': 'Movie 1080p',
          'SupportsDirectPlay': true,
          'SupportsTranscoding': true,
          'MediaStreams': [
            {'Type': 'Video', 'Width': 1920, 'Height': 1080},
          ],
        },
        {
          'Id': 'b',
          'Container': 'mkv',
          'SupportsDirectPlay': false,
          'SupportsTranscoding': true,
          'TranscodingUrl': '/videos/x/master.m3u8?MediaSourceId=b&TranscodeReasons=VideoCodecNotSupported',
          'MediaStreams': [
            {'Type': 'Video', 'Width': 3840, 'Height': 2160},
          ],
        },
      ],
    };

    test('direct first, server transcode when direct play is off', () {
      final resolved = JellyfinResolver.resolve(
        base: 'https://j.example/jf',
        item: 'x',
        json: answer,
        headers: const {'Authorization': 'MediaBrowser Token="t"'},
        prefs: const JellyfinPlayPrefs(),
      );
      expect(resolved.playSessionId, 'ps1');
      final urls = resolved.streams.map((s) => s.stream.url).toList();
      expect(urls[0], contains('/Videos/x/stream.mkv?static=true&mediaSourceId=a'));
      expect(resolved.streams[0].direct, isTrue);
      expect(urls[1], 'https://j.example/jf/videos/x/master.m3u8?MediaSourceId=b&TranscodeReasons=VideoCodecNotSupported');
      expect(resolved.streams[1].direct, isFalse);
      expect(resolved.streams[1].reasons, ['VideoCodecNotSupported']);
      expect(resolved.streams[1].stream.headers['Authorization'], isNotNull);
      expect(urls.any((u) => u.contains('Token')), isFalse);
    });

    test('transcode only builds an HLS url when the server gave none', () {
      final resolved = JellyfinResolver.resolve(
        base: 'https://j.example',
        item: 'x',
        json: answer,
        headers: const {},
        prefs: const JellyfinPlayPrefs(mode: JellyfinPlayMode.transcodeOnly, maxBitrate: 4000000),
      );
      expect(resolved.streams.every((s) => !s.direct), isTrue);
      expect(resolved.streams.first.stream.url, startsWith('https://j.example/Videos/x/master.m3u8?MediaSourceId=a'));
      expect(resolved.streams.first.stream.url, contains('VideoBitrate=3600000'));
    });

    test('direct only never transcodes', () {
      final resolved = JellyfinResolver.resolve(
        base: 'https://j.example',
        item: 'x',
        json: answer,
        headers: const {},
        prefs: const JellyfinPlayPrefs(mode: JellyfinPlayMode.directOnly),
      );
      expect(resolved.streams.every((s) => s.direct), isTrue);
      expect(resolved.streams.length, 2);
    });
  });
}

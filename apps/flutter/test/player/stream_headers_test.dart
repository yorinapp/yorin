import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/stream_headers.dart';

void main() {
  group('StreamHeaders.normalise (Android StreamHeaders.build)', () {
    test('derives Origin from the Referer', () {
      expect(
        StreamHeaders.normalise({'Referer': 'https://Host.Example:8443/watch/1?x=y'}),
        {'Referer': 'https://Host.Example:8443/watch/1?x=y', 'Origin': 'https://host.example:8443'},
      );
    });

    test('keeps a given Origin', () {
      final headers = StreamHeaders.normalise({'referer': 'https://a.example/x', 'origin': 'https://b.example'});
      expect(headers, {'Referer': 'https://a.example/x', 'Origin': 'https://b.example'});
    });

    test('canonical casing for well-known names, others kept as given', () {
      final headers = StreamHeaders.normalise({
        'user-agent': 'UA',
        'COOKIE': 'a=1',
        'accept': '*/*',
        'accept-language': 'ja',
        'X-Custom': 'v',
      });
      expect(headers.keys, ['User-Agent', 'Cookie', 'Accept', 'Accept-Language', 'X-Custom']);
    });

    test('a later duplicate in another case wins and moves to the end', () {
      final headers = StreamHeaders.normalise({'User-Agent': 'first', 'X-A': '1', 'user-agent': 'second'});
      expect(headers, {'X-A': '1', 'User-Agent': 'second'});
      expect(headers.keys, ['X-A', 'User-Agent']);
      final custom = StreamHeaders.normalise({'X-Token': 'a', 'x-token': 'b'});
      expect(custom, {'x-token': 'b'});
    });

    test('drops blank names and values and hop-by-hop headers, trims the rest', () {
      final headers = StreamHeaders.normalise({
        ' Referer ': '  https://a.example/  ',
        '': 'x',
        'X-Empty': '   ',
        'Host': 'a.example',
        'content-length': '3',
        'Connection': 'keep-alive',
        'Range': 'bytes=0-',
        'Accept-Encoding': 'gzip',
      });
      expect(headers, {'Referer': 'https://a.example/', 'Origin': 'https://a.example'});
    });

    test('no Origin when the Referer has no scheme or host', () {
      expect(StreamHeaders.normalise({'Referer': 'a.example/x'}), {'Referer': 'a.example/x'});
    });
  });

  group('StreamHeaders.origin', () {
    test('scheme and authority, lower-cased', () {
      expect(StreamHeaders.origin('HTTPS://CDN.Example.com/a/b'), 'https://cdn.example.com');
      expect(StreamHeaders.origin('http://h.example:8080'), 'http://h.example:8080');
      expect(StreamHeaders.origin('https://h.example?q=1'), 'https://h.example');
      expect(StreamHeaders.origin('https://h.example#frag'), 'https://h.example');
      expect(StreamHeaders.origin('git+ssh://h.example/x'), 'git+ssh://h.example');
    });

    test('drops user info', () {
      expect(StreamHeaders.origin('https://user:pw@h.example/x'), 'https://h.example');
    });

    test('null without a scheme, with a bad scheme, or without a host', () {
      expect(StreamHeaders.origin('h.example/x'), isNull);
      expect(StreamHeaders.origin('://h.example'), isNull);
      expect(StreamHeaders.origin('ht tp://h.example'), isNull);
      expect(StreamHeaders.origin('https:///path'), isNull);
      expect(StreamHeaders.origin('https://'), isNull);
    });
  });

  group('MpvHeaders (iOS MPVEngine.applyHeaders)', () {
    test('User-Agent and Referer become properties, the rest header fields', () {
      final mpv = MpvHeaders.from(StreamHeaders.normalise({
        'Referer': 'https://a.example/w',
        'User-Agent': 'Mozilla/5.0 (KHTML, like Gecko)',
        'Cookie': 'cf=1; b=2',
      }));
      expect(mpv.userAgent, 'Mozilla/5.0 (KHTML, like Gecko)');
      expect(mpv.referrer, 'https://a.example/w');
      expect(mpv.fields, ['Cookie: cf=1; b=2', 'Origin: https://a.example']);
    });

    test('nothing set without headers', () {
      final mpv = MpvHeaders.from(const {});
      expect(mpv.userAgent, isNull);
      expect(mpv.referrer, isNull);
      expect(mpv.fields, isEmpty);
    });
  });
}

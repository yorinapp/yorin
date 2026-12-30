import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/stream_opener.dart';

/// Records the opener's mpv calls in order.
class RecordingTarget implements MpvTarget {
  final calls = <String>[];
  Media? opened;

  @override
  Future<void> setProperty(String name, String value) async => calls.add('set $name=$value');

  @override
  Future<void> command(List<String> args) async => calls.add('cmd ${args.join('|')}');

  @override
  Future<void> openMedia(Media media) async {
    opened = media;
    calls.add('open ${media.uri}');
  }
}

void main() {
  const opener = StreamOpener();
  const args = PlayerArgs(
    url: 'https://cdn.example/show/master.m3u8',
    headers: {
      'referer': 'https://site.example/watch/9',
      'user-agent': 'Mozilla/5.0 (X11, Linux)',
      'Cookie': 'cf_clearance=abc',
      'Host': 'ignored.example',
    },
    start: Duration(seconds: 90),
    subtitles: [PlayerSubtitle(url: 'https://cdn.example/en.vtt', title: 'English', language: 'en', selected: true)],
  );

  test('sets the header properties, then the fields, then opens, then adds subtitles', () async {
    final target = RecordingTarget();
    await opener.open(args, target);
    expect(target.calls, [
      'set http-header-fields=',
      'set user-agent=Mozilla/5.0 (X11, Linux)',
      'set referrer=https://site.example/watch/9',
      'cmd change-list|http-header-fields|append|Cookie: cf_clearance=abc',
      'cmd change-list|http-header-fields|append|Origin: https://site.example',
      'open https://cdn.example/show/master.m3u8',
      'cmd sub-add|https://cdn.example/en.vtt|select|English|en',
    ]);
  });

  test('the Media carries the header fields (not User-Agent or Referer) and the start position', () async {
    final target = RecordingTarget();
    await opener.open(args, target);
    final media = target.opened!;
    // Referer and User-Agent go only through the properties: FFmpeg would send a second Referer otherwise.
    expect(media.httpHeaders, {'Cookie': 'cf_clearance=abc', 'Origin': 'https://site.example'});
    expect(media.start, const Duration(seconds: 90));
  });

  test('a stream without headers still resets the previous stream\'s', () async {
    final target = RecordingTarget();
    await opener.open(const PlayerArgs(url: 'https://cdn.example/plain.mp4'), target);
    expect(target.calls, [
      'set http-header-fields=',
      'set user-agent=${StreamOpener.defaultUserAgent}',
      'set referrer=',
      'open https://cdn.example/plain.mp4',
    ]);
    expect(target.opened!.start, isNull);
    expect(target.opened!.httpHeaders, isEmpty);
  });

  test('a URL opened with headers before is not reopened with them (media_kit caches Media by URL)', () {
    const url = 'https://cdn.example/cached.m3u8';
    opener.media(const PlayerArgs(url: url, headers: {'Referer': 'https://a.example/'}));
    expect(opener.media(const PlayerArgs(url: url)).httpHeaders, isEmpty);
  });

  test('local files are opened without headers', () {
    const local = PlayerArgs(url: '/data/user/0/app/files/ep1.mkv', headers: {'Referer': 'https://a.example/'});
    expect(opener.headersFor(local), isEmpty);
    expect(opener.properties(local).map((p) => p.$1), ['http-header-fields', 'user-agent', 'referrer']);
    expect(StreamOpener.isRemote('HTTPS://a.example/x'), isTrue);
    expect(StreamOpener.isRemote('content://media/1'), isFalse);
  });

  test('an unselected subtitle lets mpv choose', () {
    expect(StreamOpener.subAdd(const PlayerSubtitle(url: 'u')), ['sub-add', 'u', 'auto', '', '']);
  });
}

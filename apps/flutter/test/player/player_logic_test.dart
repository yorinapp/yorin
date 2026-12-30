import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/loopback_proxy.dart';
import 'package:yorin/player/player_logic.dart';

void main() {
  group('PlayerGestureMath', () {
    test('a drag of three quarters of the height covers the whole range', () {
      expect(PlayerGestureMath.level(start: 0, dy: -75, height: 100), 1);
      expect(PlayerGestureMath.level(start: 1, dy: 75, height: 100), 0);
      expect(PlayerGestureMath.level(start: 1, dy: -75, height: 100, upper: 2), 2);
    });

    test('scrubbing stays inside the episode', () {
      expect(PlayerGestureMath.scrubTarget(startMs: 5000, dx: -1000, width: 400, durationMs: 60000), 0);
      expect(PlayerGestureMath.scrubTarget(startMs: 50000, dx: 400, width: 400, durationMs: 60000), 60000);
      expect(PlayerGestureMath.scrubTarget(startMs: 0, dx: 200, width: 400, durationMs: 3600000), 60000);
    });

    test('formats times, rates and runtimes', () {
      expect(PlayerGestureMath.time(245000), '4:05');
      expect(PlayerGestureMath.time(3723000), '1:02:03');
      expect(PlayerGestureMath.rate(1.25), '1.25×');
      expect(PlayerGestureMath.rate(1), '1×');
      expect(PlayerGestureMath.runtime(65 * 60000), '1h 5m');
      expect(PlayerGestureMath.runtime(24 * 60000), '24m');
    });

    test('zoom is clamped and pans are classified', () {
      expect(PlayerGestureMath.clampZoom(0.5), 1);
      expect(PlayerGestureMath.clampZoom(9), 4);
      expect(PlayerGestureMath.settledZoom(1.05), 1, reason: 'a slight pinch snaps back');
      expect(PlayerGestureMath.settledZoom(1.08), 1.08);
      expect(PlayerGestureMath.settledZoom(2.5), 2.5);
      expect(PlayerGestureMath.isHorizontal(10, 2), isTrue);
      expect(PlayerGestureMath.isHorizontal(2, 10), isFalse);
    });
  });

  group('PlayerTapZone', () {
    test('splits the width into thirds', () {
      expect(PlayerTapZone.zone(x: 10, width: 300), PlayerTapZone.left);
      expect(PlayerTapZone.zone(x: 150, width: 300), PlayerTapZone.center);
      expect(PlayerTapZone.zone(x: 290, width: 300), PlayerTapZone.right);
    });
  });

  group('LoopbackProxyUrl', () {
    test('round-trips an upstream URL and keeps the file name', () {
      final upstream = Uri.parse('https://cdn.example/a/b/master.m3u8?token=1');
      final url = LoopbackProxyUrl.make(upstream: upstream, route: 'r1', port: 4000);
      expect(url.host, '127.0.0.1');
      expect(url.pathSegments.last, 'master.m3u8');
      final parsed = LoopbackProxyUrl.parse(url.path);
      expect(parsed?.route, 'r1');
      expect(parsed?.upstream, upstream);
    });

    test('rejects paths that are not ours', () {
      expect(LoopbackProxyUrl.parse('/'), isNull);
      expect(LoopbackProxyUrl.parse('/r/%%%/x'), isNull);
    });
  });

  group('HlsProxyRewriter', () {
    test('rewrites segment lines and URI attributes through the proxy', () {
      const playlist = '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n#EXTINF:4,\nseg1.ts\n';
      final out = HlsProxyRewriter.rewrite(
        playlist,
        playlistUrl: Uri.parse('https://cdn.example/v/index.m3u8'),
        proxy: (u) => Uri.parse('http://127.0.0.1:1/p/${u.pathSegments.last}'),
      );
      expect(out, contains('http://127.0.0.1:1/p/seg1.ts'));
      expect(out, contains('URI="http://127.0.0.1:1/p/key.bin"'));
      expect(out, contains('#EXTINF:4,'));
    });

    test('recognises playlists by their first line', () {
      expect(HlsProxyRewriter.isPlaylist('#EXTM3U\n'.codeUnits), isTrue);
      expect(HlsProxyRewriter.isPlaylist([0, 1, 2]), isFalse);
      expect(HlsProxyRewriter.cannotBePlaylist([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42]), isTrue);
      expect(HlsProxyRewriter.cannotBePlaylist([0, 0, 0, 0x20, ...'ftypisom'.codeUnits]), isTrue);
      expect(HlsProxyRewriter.cannotBePlaylist([0x9C, 0x3B, 0x7E, 0x12, 0xC4]), isTrue);
      expect(HlsProxyRewriter.cannotBePlaylist([0xEF, 0xBB, 0xBF, ...'#EXTM3U\n'.codeUnits]), isFalse);
      expect(HlsProxyRewriter.cannotBePlaylist('  <?xml version="1.0"?><MPD'.codeUnits), isFalse);
      expect(HlsProxyRewriter.cannotBePlaylist('\r\n'.codeUnits), isFalse);
    });
  });

  group('DoubleTapSeekTracker', () {
    test('a second tap on a side starts a streak that adds up', () {
      final tracker = DoubleTapSeekTracker(step: 10);
      expect(tracker.tap(PlayerTapZone.right, Duration.zero), isA<PendingSingle>());
      final second = tracker.tap(PlayerTapZone.right, const Duration(milliseconds: 150));
      expect(second, isA<SeekStreak>());
      expect((second as SeekStreak).totalSeconds, 10);
      final third = tracker.tap(PlayerTapZone.right, const Duration(milliseconds: 300));
      expect((third as SeekStreak).totalSeconds, 20);
    });

    test('a tap in the middle toggles the controls', () {
      final tracker = DoubleTapSeekTracker(step: 10);
      expect(tracker.tap(PlayerTapZone.center, Duration.zero), isA<ToggleControls>());
    });
  });
}

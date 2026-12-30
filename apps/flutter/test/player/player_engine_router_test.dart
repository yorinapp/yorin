import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine_router.dart';
import 'package:yorin/player/player_settings.dart';

PlaybackEngineKind route(PlayerArgs a, {PlayerEnginePreference p = PlayerEnginePreference.automatic, bool ios = true}) =>
    PlaybackEngineRouter.engine(a, preference: p, ios: ios);

void main() {
  test('automatic: HLS and MP4 on the system engine', () {
    expect(route(const PlayerArgs(url: 'https://a/b.m3u8')), PlaybackEngineKind.system);
    expect(route(const PlayerArgs(url: 'https://a/b.mp4?x=1')), PlaybackEngineKind.system);
  });

  test('automatic: MKV, WebM, styled subtitles and torrents go to mpv on iOS', () {
    expect(route(const PlayerArgs(url: 'https://a/b', isMkv: true)), PlaybackEngineKind.mpv);
    expect(route(const PlayerArgs(url: 'https://a/b.webm')), PlaybackEngineKind.mpv);
    expect(route(const PlayerArgs(url: 'http://127.0.0.1/p', originalUrl: 'https://a/b.avi')), PlaybackEngineKind.mpv);
    expect(route(const PlayerArgs(url: 'https://a/b.mp4', styledSubtitles: true)), PlaybackEngineKind.mpv);
    expect(route(const PlayerArgs(url: 'https://a/b.mp4', waitsForPeers: true)), PlaybackEngineKind.mpv);
  });

  test('Android keeps MKV and WebM on Media3', () {
    expect(route(const PlayerArgs(url: 'https://a/b.mkv', isMkv: true), ios: false), PlaybackEngineKind.system);
    expect(route(const PlayerArgs(url: 'https://a/b.webm'), ios: false), PlaybackEngineKind.system);
    expect(route(const PlayerArgs(url: 'https://a/b.flv'), ios: false), PlaybackEngineKind.mpv);
  });

  test('forced choices ignore the stream; no system engine means mpv', () {
    const mkv = PlayerArgs(url: 'https://a/b.mkv', isMkv: true);
    expect(route(mkv, p: PlayerEnginePreference.avPlayer), PlaybackEngineKind.system);
    expect(route(const PlayerArgs(url: 'https://a/b.m3u8'), p: PlayerEnginePreference.mpv), PlaybackEngineKind.mpv);
    expect(
      PlaybackEngineRouter.engine(const PlayerArgs(url: 'https://a/b.m3u8'),
          preference: PlayerEnginePreference.avPlayer, ios: false, hasSystemEngine: false),
      PlaybackEngineKind.mpv,
    );
  });

  test('fallback: automatic, before ready, not the network', () {
    bool f(PlayerEnginePreference p, bool ready, bool net) =>
        PlaybackEngineRouter.fallsBackToMpv(preference: p, failedBeforeReady: !ready, networkError: net);
    expect(f(PlayerEnginePreference.automatic, false, false), isTrue);
    expect(f(PlayerEnginePreference.automatic, false, true), isFalse);
    expect(f(PlayerEnginePreference.automatic, true, false), isFalse);
    expect(f(PlayerEnginePreference.avPlayer, false, false), isFalse);
    expect(PlaybackEngineRouter.isNetworkError('The Internet connection appears to be offline'), isTrue);
    expect(PlaybackEngineRouter.isNetworkError('Cannot Open'), isFalse);
  });
}

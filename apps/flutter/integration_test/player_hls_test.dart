// Spike B: media_kit plays HLS only with the stream's headers (docs/flutter-rewrite.md section 4).
//
//   flutter test integration_test/player_hls_test.dart -d emulator-5554   (needs integration_test in dev_dependencies)
//   flutter run -t integration_test/player_hls_test.dart -d emulator-5554  (works today; prints "All tests passed!")
//
// By default the header-checking server from tool/hls_header_server.dart runs inside the app, on the device's
// loopback. To use the host's copy instead (`dart run tool/hls_header_server.dart`), pass
// `--dart-define=HLS_BASE=http://10.0.2.2:8089`.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:yorin/player/media_kit_engine.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine.dart';

import '../tool/hls_header_server.dart';

const _hostBase = String.fromEnvironment('HLS_BASE');

void main() {
  // `flutter test` installs IntegrationTestWidgetsFlutterBinding before main; under `flutter run -t` (no
  // integration_test dependency needed) this is the plain binding and flutter_test prints the results.
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  late Uri base;
  HlsHeaderServer? server;

  setUpAll(() async {
    if (_hostBase.isNotEmpty) {
      base = Uri.parse(_hostBase);
    } else {
      server = await HlsHeaderServer.start(playlists: {'media.m3u8': fixtureMediaPlaylist});
      base = server!.base;
    }
  });
  tearDownAll(() async => server?.close());

  /// An engine without video output (the check is about the network) and with mpv's null audio output, so the
  /// clock runs on an emulator started with -no-audio.
  Future<MediaKitEngine> engine() async {
    final engine = MediaKitEngine(withVideo: false);
    await (engine.player.platform as NativePlayer).setProperty('ao', 'null');
    return engine;
  }

  /// The first state matching [test], or null after [timeout].
  Future<PlayerState?> waitFor(PlayerEngine engine, bool Function(PlayerState) test, Duration timeout) async {
    if (test(engine.state)) return engine.state;
    try {
      return await engine.states.firstWhere(test).timeout(timeout);
    } on TimeoutException {
      return null;
    }
  }

  test('plays the fixture stream with Referer and User-Agent', () async {
    final player = await engine();
    addTearDown(player.dispose);
    await player.open(PlayerArgs(
      url: base.resolve('media.m3u8').toString(),
      headers: const {'referer': defaultReferer, 'User-Agent': defaultUserAgent},
    ));
    final advanced = await waitFor(
      player,
      (s) => s.position >= const Duration(seconds: 2),
      const Duration(seconds: 30),
    );
    expect(
      advanced,
      isNotNull,
      reason: 'position stayed at ${player.state.position}; error: ${player.state.error}; '
          'requests: ${server?.requests}',
    );
    if (server != null) {
      final segments = server!.requests.where((r) => r.path.endsWith('.ts')).toList();
      expect(segments, isNotEmpty);
      expect(segments.every((r) => r.status == 200 && r.referer == defaultReferer), isTrue);
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  test("mpv runs with iOS MPVEngine's options: 2x volume, 20 s network timeout, its buffers", () async {
    final player = await engine();
    addTearDown(player.dispose);
    await player.open(PlayerArgs(
      url: base.resolve('media.m3u8').toString(),
      headers: const {'referer': defaultReferer, 'User-Agent': defaultUserAgent},
    ));
    final native = player.player.platform as NativePlayer;
    expect(double.parse(await native.getProperty('volume-max')), 200);
    expect(double.parse(await native.getProperty('network-timeout')), 20);
    expect(await native.getProperty('sub-auto'), 'no');
    expect(int.parse(await native.getProperty('demuxer-max-bytes')), 96 * 1024 * 1024);
    await player.setVolume(200);
    expect(double.parse(await native.getProperty('volume')), 200, reason: 'the boost is not capped at 130');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('without the headers the server answers 403 and nothing plays', () async {
    final before = server?.requests.length ?? 0;
    final player = await engine();
    addTearDown(player.dispose);
    await player.open(PlayerArgs(url: base.resolve('media.m3u8').toString()));
    final failed = await waitFor(player, (s) => s.error != null || s.completed, const Duration(seconds: 20));
    // Give a wrongly sent request time to start playback, so a missing error alone cannot pass.
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(player.state.position, Duration.zero, reason: 'requests: ${server?.requests.skip(before).toList()}');
    expect(failed, isNotNull, reason: 'no error and no end of file reported');
    if (server != null) {
      final refused = server!.requests.skip(before).toList();
      expect(refused, isNotEmpty);
      expect(refused.every((r) => r.status == 403), isTrue);
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/player/hybrid_player_engine.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine.dart';
import 'package:yorin/player/player_engine_router.dart';
import 'package:yorin/player/player_settings.dart';

class _Fake implements PlayerEngine {
  _Fake(this.name, {this.failOpen = false, this.error = 'Cannot Open'});
  final String error;
  final String name;
  final bool failOpen;
  final opened = <String>[];
  final volumes = <double>[];
  Duration? lastStart;
  void emitState(PlayerState next) {
    _state = next;
    _states.add(next);
  }

  final _states = StreamController<PlayerState>.broadcast(sync: true);
  PlayerState _state = const PlayerState();
  bool stopped = false;

  @override
  PlayerState get state => _state;
  @override
  Stream<PlayerState> get states => _states.stream;
  @override
  Future<void> open(PlayerArgs args) async {
    opened.add(args.url);
    lastStart = args.start;
    if (failOpen) {
      _state = PlayerState(error: error);
      _states.add(_state);
    }
  }

  @override
  Future<void> stop() async => stopped = true;
  @override
  Future<void> setVolume(double percent) async => volumes.add(percent);
  @override
  Future<void> dispose() async {}
  @override
  bool get supportsVolumeBoost => name == 'mpv';
  @override
  bool get needsHeaderProxy => false;
  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) => Text(name, textDirection: TextDirection.ltr);
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  HybridPlayerEngine make(PlayerEnginePreference pref, _Fake mpv, _Fake system) => HybridPlayerEngine(
        preference: () => pref,
        ios: true,
        hasSystemEngine: true,
        makeMpv: () => mpv,
        makeSystem: () => system,
      );

  test('automatic: MP4 plays on the system engine, MKV on mpv', () async {
    final mpv = _Fake('mpv'), system = _Fake('system');
    final engine = make(PlayerEnginePreference.automatic, mpv, system);
    await engine.open(const PlayerArgs(url: 'https://a/b.mp4'));
    expect(engine.activeKind, PlaybackEngineKind.system);
    await engine.open(const PlayerArgs(url: 'https://a/b.mkv', isMkv: true));
    expect(engine.activeKind, PlaybackEngineKind.mpv);
    expect(system.stopped, isTrue);
    expect(mpv.opened, ['https://a/b.mkv']);
  });

  test('automatic: a system failure that is not the network retries on mpv, and remembers', () async {
    final mpv = _Fake('mpv'), system = _Fake('system', failOpen: true);
    final engine = make(PlayerEnginePreference.automatic, mpv, system);
    final states = <PlayerState>[];
    engine.states.listen(states.add);
    await engine.open(const PlayerArgs(url: 'https://a/b.mp4'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(mpv.opened, ['https://a/b.mp4']);
    expect(engine.activeKind, PlaybackEngineKind.mpv);
    expect(states.any((s) => s.error != null), isFalse, reason: 'the first failure is not shown');
    await engine.open(const PlayerArgs(url: 'https://a/b.mp4'));
    expect(system.opened.length, 1, reason: 'the stream goes straight to mpv next time');
  });

  test('automatic: a web page or a refusal from the probe is not retried on mpv', () async {
    for (final reason in ['NOT_A_VIDEO', 'HTTP 403']) {
      final mpv = _Fake('mpv'), system = _Fake('system', failOpen: true, error: reason);
      final engine = make(PlayerEnginePreference.automatic, mpv, system);
      final states = <PlayerState>[];
      engine.states.listen(states.add);
      await engine.open(const PlayerArgs(url: 'https://a/watch'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(mpv.opened, isEmpty, reason: reason);
      expect(states.last.error, reason);
    }
  });

  test('automatic: a boost above 100% moves the stream to mpv at the same position, paused stays paused', () async {
    final mpv = _Fake('mpv'), system = _Fake('system');
    final engine = make(PlayerEnginePreference.automatic, mpv, system);
    await engine.open(const PlayerArgs(url: 'https://a/b.mp4'));
    system.emitState(const PlayerState(playing: true, position: Duration(seconds: 42), duration: Duration(minutes: 20)));
    expect(engine.supportsVolumeBoost, isTrue, reason: 'the hand-over makes it available');
    await engine.setVolume(80);
    expect(engine.activeKind, PlaybackEngineKind.system, reason: 'no boost, no hand-over');
    await engine.setVolume(150);
    expect(engine.activeKind, PlaybackEngineKind.mpv);
    expect(mpv.opened, ['https://a/b.mp4']);
    expect(mpv.lastStart, const Duration(seconds: 42));
    expect(mpv.volumes, [150]);
    expect(system.stopped, isTrue);
  });

  test('always AVPlayer has no boost and keeps its engine', () async {
    final mpv = _Fake('mpv'), system = _Fake('system');
    final engine = make(PlayerEnginePreference.avPlayer, mpv, system);
    await engine.open(const PlayerArgs(url: 'https://a/b.mp4'));
    expect(engine.supportsVolumeBoost, isFalse);
    await engine.setVolume(150);
    expect(engine.activeKind, PlaybackEngineKind.system);
    expect(mpv.opened, isEmpty);
  });

  test('always AVPlayer does not fall back', () async {
    final mpv = _Fake('mpv'), system = _Fake('system', failOpen: true);
    final engine = make(PlayerEnginePreference.avPlayer, mpv, system);
    final states = <PlayerState>[];
    engine.states.listen(states.add);
    await engine.open(const PlayerArgs(url: 'https://a/b.mp4'));
    await Future<void>.delayed(Duration.zero);
    expect(mpv.opened, isEmpty);
    expect(states.last.error, 'Cannot Open');
  });

  test('always mpv opens everything on mpv', () async {
    final mpv = _Fake('mpv'), system = _Fake('system');
    final engine = make(PlayerEnginePreference.mpv, mpv, system);
    await engine.open(const PlayerArgs(url: 'https://a/b.m3u8'));
    expect(engine.activeKind, PlaybackEngineKind.mpv);
    expect(system.opened, isEmpty);
  });
}

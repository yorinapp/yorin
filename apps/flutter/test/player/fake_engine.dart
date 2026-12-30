import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine.dart';
import 'package:yorin/player/player_settings.dart';

class FakeEngine implements PlayerEngine {
  FakeEngine({this.startsOnOpen = true});

  /// Opening reports playing with a duration (the stream starts); false leaves it loading.
  final bool startsOnOpen;
  final calls = <String>[];
  final _states = StreamController<PlayerState>.broadcast();
  PlayerState _state = const PlayerState();
  PlayerArgs? opened;
  bool disposed = false;

  /// Emits [next]; the stream delivers it in a microtask, so a test pumps twice (deliver, then rebuild).
  void emit(PlayerState next) {
    _state = next;
    _states.add(next);
  }

  @override
  PlayerState get state => _state;

  @override
  Stream<PlayerState> get states => _states.stream;

  @override
  Future<void> open(PlayerArgs args) async {
    opened = args;
    // As MediaKitEngine: the reset first, so the model drops the previous stream's states.
    emit(const PlayerState());
    if (startsOnOpen) emit(_state.copyWith(playing: true, duration: const Duration(minutes: 24)));
  }

  @override
  Future<void> play() async {
    calls.add('play');
    if (!_state.playing) emit(_state.copyWith(playing: true));
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (_state.playing) emit(_state.copyWith(playing: false));
  }

  @override
  Future<void> playOrPause() async {
    calls.add('playOrPause');
    emit(_state.copyWith(playing: !_state.playing));
  }

  @override
  Future<void> seek(Duration position) async => calls.add('seek ${position.inSeconds}');

  @override
  Future<void> addSubtitle(PlayerSubtitle subtitle) async {}

  @override
  Future<void> selectTrack(PlayerTrack track) async {}

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> setRate(double rate) async => calls.add('rate $rate');

  @override
  Future<void> setVolume(double percent) async {}

  @override
  bool get supportsVolumeBoost => false;

  @override
  Future<void> setSubtitleTiming({required int delayMs, required double skew}) async {}

  @override
  Future<void> setSubtitleStyle(SubtitleStyle style) async {}

  @override
  Future<void> setSubtitleVisible(bool visible) async {}

  @override
  bool get needsHeaderProxy => false;
  @override
  bool get capsHlsItself => true;

  @override
  Widget buildVideo(BuildContext context, {BoxFit fit = BoxFit.contain}) => const SizedBox.expand();

  @override
  Future<void> dispose() async => disposed = true;
}

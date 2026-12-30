/// The remote in the player (Android `TvPlayerControls`): with the controls hidden Left and Right scrub the video
/// (10 s a press, 30 s and then 60 s while the key is held, committed when the key rests or on OK), Up and Down show
/// the controls, OK pauses; the media keys always work. With the controls shown the arrows move between their buttons.
///
/// The player calls [TvPlayerKeyController.handle] from its key handler on a TV, ahead of its keyboard shortcuts
/// (docs: wiring in the build report).
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'tv_rules.dart';

/// What the key handling needs from the player.
abstract interface class TvPlayerHost {
  bool get controlsVisible;
  int get positionMs;
  int get durationMs;
  void togglePlay();
  void play();
  void pause();
  void seekTo(int ms);
  void showControls();
  void next();
  void previous();
}

/// A held Left or Right moves a preview point shown over the bar; the player seeks there once the keys rest.
class TvSeekScrubber extends ChangeNotifier {
  TvSeekScrubber({required this.host, this.commitDelay = const Duration(milliseconds: 700)});

  final TvPlayerHost host;
  final Duration commitDelay;
  Timer? _timer;
  int _repeats = 0;
  int? _target;

  /// Where the seek will land, null when not scrubbing.
  int? get target => _target;
  bool get scrubbing => _target != null;

  /// A press (or repeat) of Left (-1) or Right (+1).
  void press(int direction, {required bool repeat}) {
    if (host.durationMs <= 0) return;
    _repeats = repeat ? _repeats + 1 : 1;
    _target = TvPlayerKeys.scrubTarget(
      from: _target ?? host.positionMs,
      direction: direction,
      repeats: _repeats,
      durationMs: host.durationMs,
    );
    _timer?.cancel();
    _timer = Timer(commitDelay, commit);
    notifyListeners();
  }

  /// Seeks to the preview point now.
  void commit() {
    _timer?.cancel();
    _timer = null;
    final target = _target;
    _target = null;
    _repeats = 0;
    if (target != null) host.seekTo(target);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class TvPlayerKeyController {
  TvPlayerKeyController(this.host, {TvSeekScrubber? scrubber}) : scrubber = scrubber ?? TvSeekScrubber(host: host);

  final TvPlayerHost host;
  final TvSeekScrubber scrubber;

  void dispose() => scrubber.dispose();

  /// Handles a key; ignored keys go on to the player's own handling and to the controls' focus.
  KeyEventResult handle(KeyEvent event) {
    if (event is KeyUpEvent) {
      // OK released while a scrub is pending commits it.
      if (scrubber.scrubbing && _isSelect(event.logicalKey)) {
        scrubber.commit();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // A scrub shows the controls (its preview sits over their bar); the arrows keep scrubbing until it commits,
    // instead of moving focus between the buttons that just appeared.
    final command = TvPlayerKeys.command(
      event.logicalKey,
      controlsVisible: host.controlsVisible && !scrubber.scrubbing,
    );
    final repeat = event is KeyRepeatEvent;
    switch (command) {
      case TvPlayerCommand.none:
        return KeyEventResult.ignored;
      case TvPlayerCommand.togglePlay:
        if (scrubber.scrubbing) {
          // OK lands the scrub; the controls are already up from it.
          scrubber.commit();
          return KeyEventResult.handled;
        } else if (!repeat) {
          host.togglePlay();
        }
      case TvPlayerCommand.play:
        host.play();
      case TvPlayerCommand.pause:
        host.pause();
      case TvPlayerCommand.seekBack:
        scrubber.press(-1, repeat: repeat);
      case TvPlayerCommand.seekForward:
        scrubber.press(1, repeat: repeat);
      case TvPlayerCommand.showControls:
        break; // Shown below, once.
      case TvPlayerCommand.next:
        host.next();
      case TvPlayerCommand.previous:
        host.previous();
      case TvPlayerCommand.hideControls:
        break;
    }
    if (command != TvPlayerCommand.play && command != TvPlayerCommand.pause) host.showControls();
    return KeyEventResult.handled;
  }

  static bool _isSelect(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
}

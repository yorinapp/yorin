import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:flutter/services.dart';

import '../../design/haptics.dart';

import '../../design/widgets/ios_type.dart';
import '../../player/player_logic.dart';
import '../../player/player_model.dart';
import 'player_episodes.dart';
import 'player_glass.dart';
import 'player_widgets.dart';

/// A brightness or volume level shown while the finger drags.
sealed class GestureLevel {
  const GestureLevel(this.value);
  final double value;
}

class BrightnessLevel extends GestureLevel {
  const BrightnessLevel(super.value);
}

class VolumeLevel extends GestureLevel {
  const VolumeLevel(super.value);
}

/// A seek ripple on one side of the video.
class SeekRipple {
  const SeekRipple({required this.side, required this.seconds, required this.id});
  final PlayerTapZone side;
  final int seconds;
  final int id;
}

/// What the gestures show while they act: the seek ripple, the brightness or volume level, the scrub bubble and the
/// 2x badge (iOS `PlayerGestureHUD`).
class PlayerGestureHud extends ChangeNotifier {
  SeekRipple? ripple;
  GestureLevel? level;
  int? scrubTargetMs;
  bool boosted = false;

  /// While locked, a tap shows the unlock button for a moment.
  bool lockHint = false;

  void update(void Function() change) {
    change();
    notifyListeners();
  }
}

enum _PanMode { brightness, volume, scrub }

/// All of the player's touch handling in one layer: tap zones with stacked double-tap seek, vertical
/// brightness/volume, horizontal scrub, long-press 2x and pinch zoom (iOS `PlayerGestureView`).
class PlayerGestureLayer extends StatefulWidget {
  const PlayerGestureLayer({super.key, required this.model, required this.hud});

  final PlayerModel model;
  final PlayerGestureHud hud;

  @override
  State<PlayerGestureLayer> createState() => _PlayerGestureLayerState();
}

class _PlayerGestureLayerState extends State<PlayerGestureLayer> {
  late final DoubleTapSeekTracker _tracker = DoubleTapSeekTracker(step: widget.model.settings.doubleTapStep);
  final Stopwatch _clock = Stopwatch()..start();
  Timer? _commit;
  Timer? _single;
  Timer? _hudHide;
  Timer? _rippleHide;
  _PanMode? _mode;
  Offset _panStart = Offset.zero;
  Offset _lastFocal = Offset.zero;
  double _startLevel = 0;
  int _startMs = 0;
  double _zoomStart = 1;
  double _rateBefore = 1;
  int _rippleId = 0;
  Size _size = Size.zero;
  bool _scaling = false;
  bool _beginning = false;

  PlayerModel get _model => widget.model;
  PlayerGestureHud get _hud => widget.hud;

  @override
  void dispose() {
    _commit?.cancel();
    _single?.cancel();
    _hudHide?.cancel();
    _rippleHide?.cancel();
    super.dispose();
  }

  // MARK: Taps

  void _tapped(TapUpDetails details) {
    if (_model.locked) {
      _showLockHint();
      return;
    }
    _tracker.step = _model.settings.doubleTapStep;
    final now = _clock.elapsed;
    final zone = PlayerTapZone.zone(x: details.localPosition.dx, width: _size.width);
    switch (_tracker.tap(zone, now)) {
      case ToggleControls():
        _single?.cancel();
        _model.toggleControls();
      case PendingSingle():
        _single?.cancel();
        _single = Timer(DoubleTapSeekTracker.doubleTapWindow, () {
          if (!_tracker.isAlone(tapTime: now, at: _clock.elapsed)) return;
          _tracker.reset();
          _model.toggleControls();
        });
      case SeekStreak(:final totalSeconds):
        _single?.cancel();
        _seekStreak(zone, totalSeconds);
    }
  }

  void _seekStreak(PlayerTapZone side, int total) {
    _rippleId += 1;
    _hud.update(() => _hud.ripple = SeekRipple(side: side, seconds: total, id: _rippleId));
    HapticFeedback.selectionClick();
    _commit?.cancel();
    _commit = Timer(const Duration(milliseconds: 500), () {
      _model.seekBy(total * 1000);
      _tracker.reset();
      final id = _rippleId;
      _rippleHide?.cancel();
      _rippleHide = Timer(const Duration(milliseconds: 350), () {
        if (_hud.ripple?.id == id) _hud.update(() => _hud.ripple = null);
      });
    });
  }

  void _showLockHint() {
    _hud.update(() => _hud.lockHint = true);
    _hudHide?.cancel();
    _hudHide = Timer(const Duration(milliseconds: 2500), () => _hud.update(() => _hud.lockHint = false));
  }

  // MARK: Pans and pinch

  void _scaleStart(ScaleStartDetails details) {
    if (_model.locked) return;
    _scaling = details.pointerCount >= 2;
    _zoomStart = _model.zoom;
    _panStart = details.localFocalPoint;
    _lastFocal = details.localFocalPoint;
    _mode = null;
  }

  Future<void> _beginPan(Offset translation) async {
    final start = _panStart;
    if (start.dy <= 30 || start.dy >= _size.height - 30) return;
    if (PlayerGestureMath.isHorizontal(translation.dx, translation.dy)) {
      _mode = _PanMode.scrub;
      _startMs = _model.enginePositionMs;
      _model.setScrubbing(true);
      return;
    }
    final levels = _model.platform.levels;
    if (start.dx < _size.width / 2) {
      _mode = _PanMode.brightness;
      _startLevel = await levels.brightness();
    } else {
      _mode = _PanMode.volume;
      _startLevel = (await levels.volume()) + (_model.volumeBoost - 1);
    }
  }

  void _scaleUpdate(ScaleUpdateDetails details) {
    if (_model.locked) return;
    if (details.pointerCount >= 2 || _scaling) {
      _scaling = true;
      final zoom = PlayerGestureMath.clampZoom(_zoomStart * details.scale);
      if (zoom != _model.zoom) {
        _model.zoom = zoom;
        _model.changed();
      }
      return;
    }
    final translation = details.localFocalPoint - _panStart;
    _lastFocal = details.localFocalPoint;
    if (_mode == null) {
      if (_beginning || translation.distance < 12) return;
      _beginning = true;
      unawaited(_beginPan(translation).then((_) {
        _beginning = false;
        _applyPan(_lastFocal - _panStart);
      }));
      return;
    }
    _applyPan(translation);
  }

  void _applyPan(Offset translation) {
    final mode = _mode;
    if (mode == null) return;
    final height = _size.height;
    switch (mode) {
      case _PanMode.scrub:
        final target = PlayerGestureMath.scrubTarget(
          startMs: _startMs,
          dx: translation.dx,
          width: _size.width,
          durationMs: _model.durationMs,
        );
        _hud.update(() => _hud.scrubTargetMs = target);
      case _PanMode.brightness:
        final value = PlayerGestureMath.level(start: _startLevel, dy: translation.dy, height: height);
        unawaited(_model.platform.levels.setBrightness(value));
        _hud.update(() => _hud.level = BrightnessLevel(value));
      case _PanMode.volume:
        final upper = _model.canBoostVolume ? 2.0 : 1.0;
        final value = PlayerGestureMath.level(start: _startLevel, dy: translation.dy, height: height, upper: upper);
        unawaited(_model.platform.levels.setVolume(value > 1 ? 1 : value));
        _model.setVolumeBoost(value > 1 ? value : 1);
        _hud.update(() => _hud.level = VolumeLevel(value));
    }
  }

  void _scaleEnd(ScaleEndDetails details) {
    if (_scaling) {
      final settled = PlayerGestureMath.settledZoom(_model.zoom);
      if (settled != _model.zoom) {
        _model.zoom = settled;
        _model.changed();
      }
    }
    if (_mode == _PanMode.scrub) {
      final target = _hud.scrubTargetMs;
      _model.setScrubbing(false);
      if (target != null) _model.seek(target);
    }
    _mode = null;
    _scaling = false;
    _beginning = false;
    _hud.update(() => _hud.scrubTargetMs = null);
    _hudHide?.cancel();
    _hudHide = Timer(const Duration(milliseconds: 600), () => _hud.update(() => _hud.level = null));
  }

  // MARK: Long press

  /// 2× while held, only while playing (iOS `pressed(_:)`, after 0.45 s).
  void _pressStart(LongPressStartDetails details) {
    if (_model.locked || !_model.isPlaying) return;
    _rateBefore = _model.rate;
    _model.setRate(2);
    _hud.update(() => _hud.boosted = true);
    Haptics.play(HapticEvent.press);
  }

  void _pressEnd() {
    if (!_hud.boosted) return;
    _model.setRate(_rateBefore);
    _hud.update(() => _hud.boosted = false);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      _size = constraints.biggest;
      return RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          // UIKit's long press here waits 0.45 s, not Flutter's 0.5 s.
          LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 450)),
            (recognizer) => recognizer
              ..onLongPressStart = _pressStart
              ..onLongPressEnd = ((_) => _pressEnd())
              ..onLongPressCancel = _pressEnd,
          ),
        },
        child: GestureDetector(
          key: const Key('player.surface'),
          behavior: HitTestBehavior.opaque,
          onTapUp: _tapped,
          onScaleStart: _scaleStart,
          onScaleUpdate: _scaleUpdate,
          onScaleEnd: _scaleEnd,
        ),
      );
    });
  }
}

/// The double-tap ripple, the brightness/volume level, the scrub bubble and the 2x badge.
class PlayerGestureHudView extends StatelessWidget {
  const PlayerGestureHudView({super.key, required this.model, required this.hud});

  final PlayerModel model;
  final PlayerGestureHud hud;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: hud,
        builder: (context, _) => Stack(fit: StackFit.expand, children: [
          if (hud.ripple case final ripple?) _ripple(ripple),
          if (hud.level case final level?) Center(child: _level(level)),
          if (hud.scrubTargetMs case final target?) Center(child: _scrubBubble(target)),
          if (hud.boosted)
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: PlayerGlass(
                  tint: 0.5,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
                    const Icon(CupertinoIcons.forward_fill, size: 12, color: playerWhite),
                    Text('2×', style: playerText(IosType.footnote, weight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _ripple(SeekRipple ripple) {
    final left = ripple.side == PlayerTapZone.left;
    return LayoutBuilder(builder: (context, box) {
      return ClipRect(
        child: Stack(children: [
          Positioned(
            left: left ? -box.maxWidth * 0.2 - box.maxWidth * 0.0 : box.maxWidth * 0.5,
            top: -box.maxHeight * 0.2,
            width: box.maxWidth * 0.7,
            height: box.maxHeight * 1.4,
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: playerWhite.withValues(alpha: 0.12)),
            ),
          ),
          Align(
            alignment: Alignment(left ? -0.6 : 0.6, 0),
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
              Icon(left ? CupertinoIcons.gobackward : CupertinoIcons.goforward, size: 26, color: playerWhite),
              Text(PlayerGestureMath.seekLabel(ripple.seconds), style: playerText(IosType.subheadline, weight: FontWeight.w700, tabular: true)),
            ]),
          ),
        ]),
      );
    });
  }

  Widget _level(GestureLevel level) {
    final value = level.value;
    final boosted = value > 1.001;
    final icon = switch (level) {
      BrightnessLevel() => CupertinoIcons.sun_max_fill,
      VolumeLevel() => boosted
          ? CupertinoIcons.speaker_3_fill
          : value == 0
              ? CupertinoIcons.speaker_slash_fill
              : CupertinoIcons.speaker_2_fill,
    };
    return PlayerGlass(
      tint: 0.5,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
        SizedBox(width: 22, child: Icon(icon, size: 18, color: playerWhite)),
        SizedBox(
          width: 120,
          height: 4,
          child: Stack(children: [
            DecoratedBox(
              decoration: BoxDecoration(color: playerWhite.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(2)),
              child: const SizedBox.expand(),
            ),
            FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: DecoratedBox(decoration: BoxDecoration(color: playerWhite, borderRadius: BorderRadius.circular(2)), child: const SizedBox.expand()),
            ),
            if (boosted)
              FractionallySizedBox(
                widthFactor: (value - 1).clamp(0.0, 1.0),
                child: DecoratedBox(decoration: BoxDecoration(color: const Color(0xFFFF9500), borderRadius: BorderRadius.circular(2)), child: const SizedBox.expand()),
              ),
          ]),
        ),
        SizedBox(
          width: 38,
          child: Text('${(value * 100).round()}%', textAlign: TextAlign.right, style: playerText(IosType.caption, weight: FontWeight.w600, tabular: true)),
        ),
      ]),
    );
  }

  Widget _scrubBubble(int target) {
    final delta = target - model.positionMs;
    final sign = delta < 0 ? '−' : '+';
    return PlayerGlass(
      tint: 0.5,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
        PlayerEpisodeStill(episode: model.episode, width: 160, artwork: model.session.artworkUrl),
        Text(PlayerGestureMath.time(target), style: playerText(IosType.title2, weight: FontWeight.w700, tabular: true)),
        Text('$sign${PlayerGestureMath.time(delta.abs())}', style: playerText(IosType.caption, opacity: 0.75, tabular: true)),
      ]),
    );
  }
}

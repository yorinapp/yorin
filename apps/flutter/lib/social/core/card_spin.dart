/// The 3D card viewer's pose and physics as plain math (iOS `Cards/CardSpin.swift`): a drag turns the card around the
/// screen's axes, a release coasts on with friction, and after a short rest the card springs back upright to the face
/// it shows. A double tap flips it with a livelier spring. Angles are radians, velocities radians per second around
/// screen axes: x to the right, y up, z toward the viewer. No Flutter imports.
library;

import 'dart:math' as math;

import 'package:vector_math/vector_math_64.dart';

/// Which face of the card looks at the viewer.
enum CardSide {
  front,
  back;

  CardSide get other => this == front ? back : front;
}

sealed class SpinPhase {
  const SpinPhase();
}

/// Still at a rest pose (or held where it was left).
class Resting extends SpinPhase {
  const Resting();
}

/// Under the finger.
class Dragging extends SpinPhase {
  const Dragging();
}

/// Let go with speed: turning on, slowing down.
class Coasting extends SpinPhase {
  const Coasting();
}

/// Stopped off its rest pose since [since], waiting to settle.
class Waiting extends SpinPhase {
  const Waiting(this.since);
  final double since;
}

/// Springing toward the target's rest pose.
class Settling extends SpinPhase {
  const Settling();
}

/// What a step did that deserves a haptic tick.
sealed class SpinEvent {
  const SpinEvent();
}

/// The card passed edge-on (90 degrees): now [side] faces the viewer.
class CrossedEdge extends SpinEvent {
  const CrossedEdge(this.side);
  final CardSide side;
}

/// A settle or a flip came to rest.
class Snapped extends SpinEvent {
  const Snapped();
}

/// A damped spring on the angle to the rest pose, set by its response (seconds per oscillation) and damping ratio.
class SpinSpring {
  const SpinSpring(this.stiffness, this.damping);

  factory SpinSpring.response(double response, {required double dampingRatio}) {
    final omega = 2 * math.pi / math.max(response, 0.05);
    return SpinSpring(omega * omega, 2 * dampingRatio * omega);
  }

  final double stiffness;
  final double damping;

  /// Back upright after a rest: slow and soft, barely overshooting.
  static final settle = SpinSpring.response(0.9, dampingRatio: 0.85);

  /// A double-tap flip: quicker, with a little bounce at the end.
  static final flip = SpinSpring.response(0.55, dampingRatio: 0.7);

  /// Reduce Motion: no overshoot.
  static final calm = SpinSpring.response(0.6, dampingRatio: 1);
}

class CardSpin {
  CardSpin({CardSide side = CardSide.front})
      : orientation = rest(side),
        target = side,
        facing = side;

  /// A pose turned [yaw] around the vertical axis then [pitch] around the horizontal one, held there.
  factory CardSpin.posed({required double yaw, required double pitch}) {
    final spin = CardSpin();
    spin.orientation = (rotation(x: pitch, y: 0) * rotation(x: 0, y: yaw))..normalize();
    spin.facing = sideOf(spin.orientation);
    spin.target = spin.facing;
    spin.settleDelay = null;
    return spin;
  }

  /// Friction while coasting (1/s): the speed falls to 1/e in about 0.4 s.
  static const friction = 2.6;

  /// The fastest a fling may spin (two turns a second).
  static const maxSpeed = 4 * math.pi;

  /// Below this a coast stops.
  static const stopSpeed = 0.12;

  /// Steps longer than this (a dropped frame) are cut, so the physics never jumps.
  static const maxStep = 1 / 20;

  /// How long the card stays where it was left before settling back.
  static const defaultSettleDelay = 1.6;

  /// A settle or flip this large (or larger) ends with a tick.
  static const snapTickAngle = 0.2;

  Quaternion orientation;
  Vector3 velocity = Vector3.zero();
  SpinPhase phase = const Resting();

  /// The face the current settle (or flip) turns to.
  CardSide target;

  /// The face toward the viewer now.
  CardSide facing;
  SpinSpring spring = SpinSpring.settle;

  /// Seconds left still before settling back; null keeps the card where it was left.
  double? settleDelay = defaultSettleDelay;

  /// Reduce Motion: settles and flips without overshoot.
  bool reduceMotion = false;
  double _settleFrom = 0;

  // Geometry.

  /// The upright pose showing [side]: the front as is, the back turned half over sideways.
  static Quaternion rest(CardSide side) =>
      side == CardSide.front ? Quaternion.identity() : Quaternion.axisAngle(Vector3(0, 1, 0), math.pi);

  /// The face toward the viewer in [orientation]: the front's normal pointing at the camera.
  static CardSide sideOf(Quaternion orientation) => orientation.rotated(Vector3(0, 0, 1)).z >= 0 ? CardSide.front : CardSide.back;

  /// A turn of [x] radians around the screen's horizontal axis and [y] around its vertical one.
  static Quaternion rotation({required double x, required double y}) =>
      Quaternion.axisAngle(Vector3(0, 1, 0), y) * Quaternion.axisAngle(Vector3(1, 0, 0), x);

  /// Radians per point of drag: a drag across the whole card turns it half over.
  static double radiansPerPoint(double cardWidth) => cardWidth > 0 ? math.pi / cardWidth : 0;

  /// The rotation (axis times angle, the short way round, at most pi) taking [from] to [to]. Exactly half a turn
  /// apart, it goes round the vertical axis to the right, so a flip always turns the same way.
  static Vector3 error(Quaternion from, Quaternion to) {
    var delta = to * from.inverted();
    final tie = delta.w.abs() < 1e-4;
    if (tie ? delta.y < 0 : delta.w < 0) {
      delta = Quaternion(-delta.x, -delta.y, -delta.z, -delta.w);
    }
    final imag = Vector3(delta.x, delta.y, delta.z);
    final sine = imag.length;
    if (sine <= 1e-7) return Vector3.zero();
    final angle = 2 * math.atan2(sine, delta.w);
    return imag / sine * angle;
  }

  /// [orientation] turned by [velocity] for [dt] seconds.
  static Quaternion integrate(Quaternion orientation, Vector3 velocity, double dt) {
    final speed = velocity.length;
    if (speed * dt <= 1e-7) return orientation;
    return (Quaternion.axisAngle(velocity / speed, speed * dt) * orientation)..normalize();
  }

  /// A velocity no faster than [maxSpeed].
  static Vector3 clamped(Vector3 velocity) {
    final speed = velocity.length;
    return speed > maxSpeed ? velocity / speed * maxSpeed : velocity;
  }

  /// A screen drag (points) as a turn: right turns around y, down around x.
  static Vector3 turn(double dx, double dy, double radiansPerPoint) => Vector3(dy * radiansPerPoint, dx * radiansPerPoint, 0);

  // Gestures.

  void beginDrag() {
    phase = const Dragging();
    velocity = Vector3.zero();
  }

  /// Turns the card by a drag's movement since the last call.
  List<SpinEvent> drag(double dx, double dy, double radiansPerPoint) {
    if (phase is! Dragging) beginDrag();
    orientation = integrate(orientation, turn(dx, dy, radiansPerPoint), 1);
    return _updateFacing();
  }

  /// Lets go with the finger's velocity (points per second): coasts on if it was moving.
  void release(double vx, double vy, double radiansPerPoint, double now) {
    velocity = clamped(turn(vx, vy, radiansPerPoint));
    phase = velocity.length > stopSpeed ? const Coasting() : Waiting(now);
  }

  /// Flips to the other face with a spring, from wherever the card is (mid-flip: back again).
  void flip() {
    final from = phase is Settling ? target : facing;
    _startSettle(from.other, reduceMotion ? SpinSpring.calm : SpinSpring.flip);
  }

  // Time.

  /// Moves the physics on by [dtSeconds]; [now] is the clock the waiting rest is measured on.
  List<SpinEvent> step(double dtSeconds, double now) {
    final dt = math.min(math.max(dtSeconds, 0), maxStep).toDouble();
    final events = <SpinEvent>[];
    switch (phase) {
      case Resting() || Dragging():
        return events;
      case Coasting():
        velocity.scale(math.exp(-friction * dt));
        orientation = integrate(orientation, velocity, dt);
        if (velocity.length < stopSpeed) {
          velocity = Vector3.zero();
          phase = Waiting(now);
        }
      case Waiting(:final since):
        final delay = settleDelay;
        if (delay != null && now - since >= delay) {
          _startSettle(sideOf(orientation), reduceMotion ? SpinSpring.calm : SpinSpring.settle);
        }
      case Settling():
        final err = error(orientation, rest(target));
        velocity += (err * spring.stiffness - velocity * spring.damping) * dt;
        orientation = integrate(orientation, velocity, dt);
        if (err.length < 0.003 && velocity.length < 0.03) {
          orientation = rest(target);
          velocity = Vector3.zero();
          phase = const Resting();
          if (_settleFrom >= snapTickAngle) events.add(const Snapped());
        }
    }
    return [..._updateFacing(), ...events];
  }

  /// Whether the card still moves on its own (the ticker can pause otherwise).
  bool get isMoving => switch (phase) {
        Coasting() || Settling() => true,
        Waiting() => settleDelay != null,
        Resting() || Dragging() => false,
      };

  void _startSettle(CardSide side, SpinSpring spring) {
    target = side;
    this.spring = spring;
    _settleFrom = error(orientation, rest(side)).length;
    phase = const Settling();
  }

  List<SpinEvent> _updateFacing() {
    final now = sideOf(orientation);
    if (now == facing) return const [];
    facing = now;
    return [CrossedEdge(now)];
  }
}

/// The viewer's pinch zoom: rubber-banded past its limits while pinching, easing back inside them after.
class CardZoom {
  static const min = 0.75;
  static const max = 2.2;

  /// How much of a pinch past a limit still shows.
  static const give = 0.25;

  double scale = 1;
  double _base = 1;
  bool pinching = false;

  static double rubberBand(double value) {
    if (value > max) return max + (value - max) * give;
    if (value < min) return min - (min - value) * give;
    return value;
  }

  static double clamp(double value) => value < min ? min : (value > max ? max : value);

  /// A pinch's magnification since it began.
  void pinch(double magnification) {
    if (!pinching) {
      _base = scale;
      pinching = true;
    }
    scale = rubberBand(_base * (magnification < 0.01 ? 0.01 : magnification));
  }

  void endPinch() => pinching = false;

  /// Eases a rubber-banded scale back inside the limits.
  void step(double dt) {
    if (pinching) return;
    final target = clamp(scale);
    final blend = 1 - math.exp(-12 * dt.clamp(0, CardSpin.maxStep));
    scale += (target - scale) * blend;
    if ((target - scale).abs() < 0.001) scale = target;
  }

  bool get isMoving => !pinching && scale != clamp(scale);
}

/// The viewer's camera and device-motion parallax (iOS `CardViewerLayout`).
abstract final class CardViewerLayout {
  static const cardWidth = 1.0;
  static const cardHeight = 1.4;

  /// The camera's vertical field of view, degrees.
  static const fieldOfView = 30.0;

  /// How much of the view the resting card fills at most, across and down.
  static const fillWidth = 0.8;
  static const fillHeight = 0.66;

  /// The parallax's largest turn (radians), at full device tilt.
  static const maxParallax = 6 * math.pi / 180;

  /// How far back the camera sits so the card fits a view [aspect] (width / height) wide.
  static double cameraDistance(double aspect) {
    final span = 2 * math.tan(fieldOfView / 2 * math.pi / 180);
    final a = math.max(aspect, 0.1);
    final forHeight = cardHeight / (fillHeight * span);
    final forWidth = cardWidth / (fillWidth * span * a);
    return math.max(forHeight, forWidth);
  }

  /// The resting card's width on screen (points) in a view of this size.
  static double cardPoints(double width, double height) {
    if (width <= 0 || height <= 0) return 0;
    final distance = cameraDistance(width / height);
    final span = 2 * distance * math.tan(fieldOfView / 2 * math.pi / 180);
    return height * cardWidth / span;
  }

  /// The small turn the device's tilt (each axis -1..1) adds while the card isn't touched, [amount] 0..1 fading it.
  static Quaternion parallax({required double tiltX, required double tiltY, required double amount}) {
    final a = amount.clamp(0, 1) * maxParallax;
    return CardSpin.rotation(x: -tiltY.clamp(-1, 1) * a, y: tiltX.clamp(-1, 1) * a);
  }
}

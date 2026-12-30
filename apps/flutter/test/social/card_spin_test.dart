import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/core/card_spin.dart';

void main() {
  test('a double tap flips to the back with a spring and comes to rest there, once', () {
    final spin = CardSpin()..flip();
    final events = <SpinEvent>[];
    var now = 0.0;
    for (var i = 0; i < 200 && spin.phase is! Resting; i++) {
      now += 1 / 60;
      events.addAll(spin.step(1 / 60, now));
    }
    expect(spin.phase, isA<Resting>());
    expect(spin.facing, CardSide.back);
    expect(events.whereType<Snapped>(), hasLength(1));
    expect(events.whereType<CrossedEdge>().first.side, CardSide.back);
  });

  test('a fling coasts, waits, then springs back upright to the face it shows', () {
    final spin = CardSpin();
    final rpp = CardSpin.radiansPerPoint(280);
    spin.drag(160, 0, rpp);
    expect(spin.facing, CardSide.back);
    spin.release(60, 0, rpp, 0);
    expect(spin.phase, isA<Coasting>());
    var now = 0.0;
    for (var i = 0; i < 600 && spin.phase is! Resting; i++) {
      now += 1 / 60;
      spin.step(1 / 60, now);
    }
    expect(spin.phase, isA<Resting>());
    expect(spin.orientation.w.abs(), lessThan(0.01)); // upright on the back: a half turn about y
    expect(spin.isMoving, isFalse);
  });

  test('pinch zoom rubber-bands past its limits and eases back', () {
    final zoom = CardZoom()..pinch(3);
    expect(zoom.scale, greaterThan(CardZoom.max));
    expect(zoom.scale, lessThan(3));
    zoom.endPinch();
    for (var i = 0; i < 200; i++) {
      zoom.step(1 / 60);
    }
    expect(zoom.scale, CardZoom.max);
  });

  test('the camera fits the card in a tall view and a wide one', () {
    expect(CardViewerLayout.cardPoints(390, 700), greaterThan(0));
    expect(CardViewerLayout.cardPoints(390, 700), lessThanOrEqualTo(390 * 0.8 + 0.5));
    expect(CardViewerLayout.cardPoints(900, 400), lessThanOrEqualTo(400 * 0.66 / 1.4 * 1.4 + 1));
  });
}

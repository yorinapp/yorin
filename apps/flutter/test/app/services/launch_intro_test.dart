import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/launch_intro.dart';

void main() {
  test('curve endpoints and monotonic ease', () {
    const curve = IntroCurve(0.2, 0.8, 0.2, 1);
    expect(curve.value(0), 0);
    expect(curve.value(1), 1);
    var last = 0.0;
    for (var x = 0.0; x <= 1; x += 0.05) {
      final y = curve.value(x);
      expect(y, greaterThanOrEqualTo(last - 1e-9));
      last = y;
    }
    // CSS ease-out, cubic-bezier(0, 0, 0.58, 1), at 0.5 is about 0.684 (x(t) = 0.5 at t of about 0.627).
    expect(IntroCurve.easeOut.value(0.5), closeTo(0.684, 0.01));
  });

  test('full intro: starts dark and blank, ends invisible', () {
    final start = IntroFrame.full(0);
    expect(start.turn, closeTo(-28, 1e-9));
    expect(start.sweep, 0);
    expect(start.star, 0);
    expect(start.logo, 1);
    expect(start.background, 1);

    final mid = IntroFrame.full(0.5);
    expect(mid.sweep, greaterThan(0.5));
    expect(mid.star, greaterThan(0));

    final end = IntroFrame.full(IntroFrame.total(reduceMotion: false));
    expect(end.logo, closeTo(0, 0.01));
    expect(end.background, closeTo(0, 0.01));
    expect(end.logoScale, closeTo(1.14, 0.01));
  });

  test('the total is 640 ms plus the 340 ms exit; reduced motion is shorter', () {
    expect(IntroFrame.total(reduceMotion: false), closeTo(0.98, 1e-9));
    expect(IntroFrame.total(reduceMotion: true), closeTo(0.38, 1e-9));
  });

  test('reduced motion shows the finished logo, then only fades', () {
    final shown = IntroFrame.reduced(0);
    expect(shown.sweep, 1);
    expect(shown.star, 1);
    expect(shown.logo, 1);
    final gone = IntroFrame.reduced(1);
    expect(gone.logo, 0);
    expect(gone.background, 0);
  });

  test('the clock advances at most 50 ms a frame', () {
    final clock = IntroClock();
    expect(clock.elapsed(const Duration(seconds: 3)), 0);
    expect(clock.elapsed(const Duration(seconds: 4)), closeTo(0.05, 1e-9));
    expect(clock.elapsed(const Duration(seconds: 4, milliseconds: 16)), closeTo(0.066, 1e-9));
  });

  test('the gate claims once per process', () {
    LaunchIntroGate.reset();
    expect(LaunchIntroGate.claim(), isTrue);
    expect(LaunchIntroGate.claim(), isFalse);
    LaunchIntroGate.reset();
  });
}

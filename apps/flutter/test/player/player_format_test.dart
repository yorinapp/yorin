import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/player/player_format.dart';

void main() {
  test('time labels like iOS PlayerGestureMath.time', () {
    expect(PlayerFormat.time(Duration.zero), '0:00');
    expect(PlayerFormat.time(const Duration(seconds: 245)), '4:05');
    expect(PlayerFormat.time(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(PlayerFormat.time(const Duration(seconds: -5)), '0:00');
    expect(PlayerFormat.time(const Duration(milliseconds: 59999)), '0:59');
  });

  test('seek labels', () {
    expect(PlayerFormat.seekLabel(10), '+10s');
    expect(PlayerFormat.seekLabel(-20), '−20s');
  });

  test('fraction is clamped and 0 without a duration', () {
    expect(PlayerFormat.fraction(const Duration(seconds: 5), Duration.zero), 0);
    expect(PlayerFormat.fraction(const Duration(seconds: 5), const Duration(seconds: 10)), 0.5);
    expect(PlayerFormat.fraction(const Duration(seconds: 15), const Duration(seconds: 10)), 1);
  });

  test('scrim stops like iOS PlayerScrim', () {
    expect(PlayerScrim.stops(height: 0, landscape: true), [
      (opacity: PlayerScrim.middle, location: 0.0),
      (opacity: PlayerScrim.middle, location: 1.0),
    ]);
    final landscape = PlayerScrim.stops(height: 400, landscape: true);
    expect(landscape.map((s) => s.opacity), [0.7, 0.18, 0.18, 0.8]);
    expect(landscape[1].location, closeTo(0.375, 1e-9));
    expect(landscape[2].location, closeTo(0.525, 1e-9));
    // A short view caps the top band at 0.45 and never puts the bottom band above it.
    final short = PlayerScrim.stops(height: 200, landscape: true);
    expect(short[1].location, 0.45);
    expect(short[2].location, 0.45);
  });
}

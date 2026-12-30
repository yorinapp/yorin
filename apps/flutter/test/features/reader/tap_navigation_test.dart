import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/reader/tap_navigation.dart';

void main() {
  test('horizontal pagers use right-and-left, others L shaped (J2K defaults)', () {
    expect(TapNavigation.defaultFor(ReadingMode.rightToLeft), TapNavigation.rightAndLeft);
    expect(TapNavigation.defaultFor(ReadingMode.leftToRight), TapNavigation.rightAndLeft);
    expect(TapNavigation.defaultFor(ReadingMode.vertical), TapNavigation.lShaped);
    expect(TapNavigation.defaultFor(ReadingMode.webtoon), TapNavigation.lShaped);
  });

  test('left and right are physical: in right to left, left is forward', () {
    const nav = TapNavigation.rightAndLeft;
    expect(nav.regionAt(0.1, 0.5), TapRegion.left);
    expect(nav.regionAt(0.9, 0.5), TapRegion.right);
    expect(nav.regionAt(0.5, 0.5), TapRegion.menu);
    expect(TapNavigation.step(TapRegion.left, ReadingMode.rightToLeft), 1);
    expect(TapNavigation.step(TapRegion.left, ReadingMode.leftToRight), -1);
    expect(TapNavigation.step(TapRegion.right, ReadingMode.rightToLeft), -1);
    expect(TapNavigation.step(TapRegion.menu, ReadingMode.webtoon), 0);
  });

  test('L shaped: top and left back, right and bottom forward, centre menu', () {
    const nav = TapNavigation.lShaped;
    expect(nav.regionAt(0.5, 0.1), TapRegion.previous);
    expect(nav.regionAt(0.1, 0.5), TapRegion.previous);
    expect(nav.regionAt(0.9, 0.5), TapRegion.next);
    expect(nav.regionAt(0.5, 0.9), TapRegion.next);
    expect(nav.regionAt(0.5, 0.5), TapRegion.menu);
  });

  test('kindle-ish, edge and disabled', () {
    expect(TapNavigation.kindlish.regionAt(0.5, 0.8), TapRegion.next);
    expect(TapNavigation.kindlish.regionAt(0.1, 0.8), TapRegion.previous);
    expect(TapNavigation.kindlish.regionAt(0.5, 0.1), TapRegion.menu);
    expect(TapNavigation.edge.regionAt(0.1, 0.1), TapRegion.next);
    expect(TapNavigation.edge.regionAt(0.5, 0.9), TapRegion.previous);
    expect(TapNavigation.disabled.regionAt(0.1, 0.1), TapRegion.menu);
  });

  test('reading modes keep J2K preference codes', () {
    expect(ReadingMode.fromCode(4), ReadingMode.webtoon);
    expect(ReadingMode.fromCode(0), ReadingMode.rightToLeft);
  });

  test('inversion mirrors the tap point, as iOS region(at:inversion:)', () {
    // L shaped: the middle-left zone is previous, the middle-right next.
    const nav = TapNavigation.lShaped;
    expect(nav.regionAt(0.1, 0.5, invert: 'HORIZONTAL'), TapRegion.next);
    expect(nav.regionAt(0.9, 0.5, invert: 'HORIZONTAL'), TapRegion.previous);
    // Vertical flips top and bottom bands, and leaves the middle sides alone.
    expect(nav.regionAt(0.5, 0.1, invert: 'VERTICAL'), TapRegion.next);
    expect(nav.regionAt(0.1, 0.5, invert: 'VERTICAL'), TapRegion.previous);
    expect(nav.regionAt(0.9, 0.5, invert: 'VERTICAL'), TapRegion.next);
    expect(nav.regionAt(0.5, 0.9, invert: 'BOTH'), TapRegion.previous);
    // Right and left: Horizontal swaps the sides.
    expect(TapNavigation.rightAndLeft.regionAt(0.1, 0.5, invert: 'HORIZONTAL'), TapRegion.right);
  });

  test('the overlay draws the mirrored zones', () {
    final zones = TapNavigation.rightAndLeft.overlayRegions(ReadingMode.leftToRight, invert: 'HORIZONTAL');
    // The left zone (back) is drawn on the right.
    expect(zones.first.$1.x, closeTo(0.67, 0.001));
    expect(zones.first.$2, -1);
    final kindle = TapNavigation.kindlish.overlayRegions(ReadingMode.webtoon, invert: 'VERTICAL');
    expect(kindle.first.$1.y, closeTo(0, 0.001));
  });
}

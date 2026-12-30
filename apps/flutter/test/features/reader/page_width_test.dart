import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/page_width.dart';

void main() {
  test('the choices are Full, 90, 80, 70, 60 and 50', () {
    expect(PageWidth.choices, [100, 90, 80, 70, 60, 50]);
  });

  test('migration: p percent per side becomes 100 - 2p, rounded to a choice; same as phone is Full', () {
    expect(PageWidth.fromWidePadding(-1), 100);
    expect(PageWidth.fromWidePadding(0), 100);
    expect(PageWidth.fromWidePadding(5), 90);
    expect(PageWidth.fromWidePadding(10), 80);
    expect(PageWidth.fromWidePadding(15), 70);
    expect(PageWidth.fromWidePadding(20), 60);
    expect(PageWidth.fromWidePadding(25), 50);
    expect(PageWidth.fromWidePadding(30), 50); // 40 is nearest to 50
    expect(PageWidth.fromWidePadding(35), 50);
  });

  test('a stored page width wins over the old padding; nothing stored is Full', () {
    expect(PageWidth.resolve(stored: 70, legacyWidePadding: 5), 70);
    expect(PageWidth.resolve(stored: null, legacyWidePadding: 15), 70);
    expect(PageWidth.resolve(stored: null, legacyWidePadding: null), 100);
    expect(PageWidth.resolve(stored: 77, legacyWidePadding: null), 80);
  });

  test('the width applies on wide screens only', () {
    expect(PageWidth.factor(percent: 60, width: 1366, height: 1024, pad: true), 0.6);
    expect(PageWidth.factor(percent: 60, width: 820, height: 1180, pad: true), 0.6);
    expect(PageWidth.factor(percent: 60, width: 900, height: 400, pad: false), 0.6);
    expect(PageWidth.factor(percent: 60, width: 400, height: 900, pad: false), 1);
    expect(PageWidth.boxWidth(percent: 50, total: 1000, height: 800, pad: true), 500);
  });

  test('the strip keeps the phone padding on a phone in portrait and centres the box on wide screens', () {
    expect(PageWidth.stripSidePadding(percent: 60, phonePadding: 5, width: 400, height: 900, pad: false), 5);
    expect(PageWidth.stripSidePadding(percent: 60, phonePadding: 5, width: 1366, height: 1024, pad: true), 20);
    expect(PageWidth.stripSidePadding(percent: 100, phonePadding: 5, width: 1366, height: 1024, pad: true), 0);
  });
}

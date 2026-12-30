import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/novels/pdf_reading.dart';

void main() {
  test('pages stay in range and progress is page over total', () {
    expect(PdfReading.clampPage(-3, total: 10), 0);
    expect(PdfReading.clampPage(30, total: 10), 9);
    expect(PdfReading.clampPage(3, total: 0), 0);
    expect(PdfReading.progress(0, total: 4), 0.25);
    expect(PdfReading.progress(9, total: 4), 1);
    expect(PdfReading.progress(0, total: 0), 0);
    expect(PdfReading.pageFromLocator('{"chapter":1,"page":7.9}', total: 10), 7);
    expect(PdfReading.pageFromLocator('{"page":70}', total: 10), 9);
    expect(PdfReading.pageFromLocator('garbage', total: 10), 0);
    expect(PdfReading.pageFromLocator(null, total: 10), 0);
  });

  test('fit and zoom', () {
    const page = PdfSize(600, 800);
    const box = PdfSize(300, 800);
    expect(PdfReading.fitScale(PdfFit.width, zoom: 1, page: page, box: box), 0.5);
    expect(PdfReading.fitScale(PdfFit.page, zoom: 1, page: page, box: const PdfSize(900, 400)), 0.5);
    expect(PdfReading.fitScale(PdfFit.custom, zoom: 9, page: page, box: box), 5);
    expect(PdfReading.fitScale(PdfFit.page, zoom: 1, page: const PdfSize(0, 0), box: box), 1);
    expect(PdfReading.zoomStep(1, direction: 1), 1.25);
    expect(PdfReading.zoomStep(1, direction: -1), 0.8);
    expect(PdfReading.zoomStep(5, direction: 1), 5);
    expect(PdfReading.fitLabel(PdfFit.width, scale: 1), 'Fit width');
    expect(PdfReading.fitLabel(PdfFit.custom, scale: 1.256), '126%');
  });

  test('preferences decode whatever was saved', () {
    expect(PdfBookPrefs.decode(null), PdfBookPrefs());
    expect(PdfBookPrefs.decode('{"fit":"width","zoom":99}'), PdfBookPrefs(fit: PdfFit.width, zoom: 5));
    expect(PdfBookPrefs.decode('{"fit":"x"}').fit, PdfFit.page);
    final prefs = PdfBookPrefs(fit: PdfFit.custom, zoom: 2);
    expect(PdfBookPrefs.decode(prefs.json), prefs);

    expect(PdfViewPrefs.decode('nope'), const PdfViewPrefs());
    final view = PdfViewPrefs.decode('{"layout":"scroll","spread":"on","coverAlone":false,"theme":"night","brightness":9,"crop":true}');
    expect(view.layout, PdfLayout.scroll);
    expect(view.spread, PdfSpread.on);
    expect(view.coverAlone, isFalse);
    expect(view.theme, PdfTheme.night);
    expect(view.brightness, 1.2);
    expect(view.crop, isTrue);
    expect(PdfViewPrefs.decode(view.json), view);
    expect(PdfTheme.night.inverts && PdfTheme.black.inverts && !PdfTheme.paper.inverts, isTrue);
    expect(PdfTheme.sepia.warmth, 0.38);
  });

  test('spreads', () {
    expect(PdfReading.usesSpread(PdfSpread.on, boxW: 100, boxH: 100, total: 5), isTrue);
    expect(PdfReading.usesSpread(PdfSpread.off, boxW: 2000, boxH: 100, total: 5), isFalse);
    expect(PdfReading.usesSpread(PdfSpread.on, boxW: 2000, boxH: 100, total: 1), isFalse);
    expect(PdfReading.usesSpread(PdfSpread.auto, boxW: 1000, boxH: 700, total: 5), isTrue);
    expect(PdfReading.usesSpread(PdfSpread.auto, boxW: 500, boxH: 200, total: 5), isFalse);
    expect(PdfReading.usesSpread(PdfSpread.auto, boxW: 1000, boxH: 900, total: 5), isFalse);
  });

  test('crop finds the inked area and ignores blank pages', () {
    Uint8List page(int w, int h, void Function(Uint8List, int, int) ink) {
      final data = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
      ink(data, w, h);
      return data;
    }

    void dark(Uint8List d, int w, int x, int y) {
      final b = (y * w + x) * 4;
      d[b] = d[b + 1] = d[b + 2] = 0;
    }

    final blank = page(100, 100, (d, w, h) {});
    expect(PdfReading.cropRect(blank, width: 100, height: 100), PdfRect.full);
    final text = page(100, 100, (d, w, h) {
      for (var y = 30; y < 60; y++) {
        for (var x = 20; x < 70; x++) {
          dark(d, w, x, y);
        }
      }
    });
    final rect = PdfReading.cropRect(text, width: 100, height: 100);
    expect(rect.x0, closeTo(0.185, 0.001));
    expect(rect.x1, closeTo(0.715, 0.001));
    expect(rect.y0, closeTo(0.285, 0.001));
    expect(rect.y1, closeTo(0.615, 0.001));
    final speck = page(100, 100, (d, w, h) {
      dark(d, w, 5, 5);
    });
    expect(PdfReading.cropRect(speck, width: 100, height: 100), PdfRect.full);
    expect(PdfReading.cropRect(Uint8List(4), width: 100, height: 100), PdfRect.full);
    final box = PdfReading.croppedBox(x: 0, y: 0, width: 200, height: 100, rect: const PdfRect(0.1, 0.2, 0.6, 0.7));
    expect(box.x, closeTo(20, 1e-9));
    expect(box.y, closeTo(30, 1e-9));
    expect(box.width, closeTo(100, 1e-9));
    expect(box.height, closeTo(50, 1e-9));
  });

  test('status line', () {
    expect(PdfReading.statusLine([11], total: 340), 'p. 12 / 340 · 3%');
    expect(PdfReading.statusLine([12, 11], total: 340), 'pp. 12–13 / 340 · 3%');
    expect(PdfReading.statusLine([], total: 340), '');
    expect(PdfReading.statusLine([0], total: 0), '');
  });

  test('outline flattens, drops pages outside, and keeps children', () {
    final entries = PdfReading.outlineEntries(const [
      PdfRawOutline(title: '  Part   One ', page: 0, children: [
        PdfRawOutline(title: 'A', page: 2),
        PdfRawOutline(title: 'Lost', page: 99, children: [PdfRawOutline(title: 'B', page: 4)]),
      ]),
      PdfRawOutline(title: '', page: 5),
      PdfRawOutline(title: 'End', page: 9),
    ], total: 10);
    expect(entries.map((e) => '${e.depth}|${e.title}|${e.page}'), ['0|Part One|0', '1|A|2', '1|B|4', '0|End|9']);
    expect(entries.map((e) => e.id), ['o0', 'o1', 'o2', 'o3']);
    expect(PdfReading.currentEntry(entries, page: 3)!.title, 'A');
    expect(PdfReading.currentEntry(entries, page: 0)!.title, 'Part One');
    expect(PdfReading.filter(entries, 'ÉND').map((e) => e.title), ['End']);
    expect(PdfReading.filter(entries, ' ').length, 4);
  });

  test('search stepping wraps', () {
    expect(PdfReading.stepHit(count: 0, current: -1, direction: 1), -1);
    expect(PdfReading.stepHit(count: 3, current: -1, direction: 1), 0);
    expect(PdfReading.stepHit(count: 3, current: -1, direction: -1), 2);
    expect(PdfReading.stepHit(count: 3, current: 2, direction: 1), 0);
    expect(PdfReading.stepHit(count: 3, current: 0, direction: -1), 2);
    expect(PdfReading.firstHit([2, 5, 9], from: 4), 1);
    expect(PdfReading.firstHit([2, 5, 9], from: 10), 0);
    expect(PdfReading.firstHit([], from: 0), -1);
  });
}

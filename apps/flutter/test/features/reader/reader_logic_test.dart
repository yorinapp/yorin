import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/auto_scroll.dart';
import 'package:yorin/features/reader/progress_throttle.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/reader/sleep_timer.dart';
import 'package:yorin/features/reader/spreads.dart';
import 'package:yorin/features/reader/strip_slicing.dart';
import 'package:yorin/features/reader/zoom_math.dart';

void main() {
  group('strip slicing', () {
    test('a page up to 3.5 viewports stays whole', () {
      expect(StripSlicing.slices(pageHeight: 2000, viewport: 800), [const Band(0, 2000)]);
    });

    test('a tall page is cut into viewport-sized pieces that cover it exactly', () {
      final bands = StripSlicing.slices(pageHeight: 10000, viewport: 800);
      expect(bands.length, greaterThan(1));
      expect(bands.first.top, 0);
      expect(bands.last.bottom, 10000);
      for (var i = 1; i < bands.length; i++) {
        expect(bands[i].top, bands[i - 1].bottom);
      }
    });

    test('the GPU texture limit also forces slicing at high pixel ratios', () {
      final bands = StripSlicing.slices(pageHeight: 3000, viewport: 2000, devicePixelRatio: 3);
      expect(bands.length, greaterThan(1));
      for (final b in bands) {
        expect(b.height * 3, lessThanOrEqualTo(StripSlicing.maxPieceDevicePixels + 3));
      }
    });

    test('pixel rows follow the bands', () {
      expect(StripSlicing.pixelRows(band: const Band(0, 500), pageHeight: 1000, pixelHeight: 2000), (0, 1000));
      expect(StripSlicing.pixelRows(band: const Band(500, 1000), pageHeight: 1000, pixelHeight: 2000), (1000, 2000));
      expect(StripSlicing.pixelRows(band: const Band(0, 10), pageHeight: 0, pixelHeight: 2000), (0, 0));
    });
  });

  group('spreads', () {
    List<SpreadUnit> units(int n, {Set<int> wide = const {}}) =>
        [for (var i = 0; i < n; i++) SpreadUnit(index: i, chapter: 1, wide: wide.contains(i))];

    test('pages pair in twos and a wide page stands alone', () {
      final spreads = SpreadLayout.pair(units(5, wide: {2}), shift: false);
      expect([for (final s in spreads) s.pages], [[0, 1], [2], [3, 4]]);
    });

    test('shifting leaves the first page alone', () {
      final spreads = SpreadLayout.pair(units(4), shift: true);
      expect([for (final s in spreads) s.pages], [[0], [1, 2], [3]]);
    });

    test('transition pages are never paired', () {
      final spreads = SpreadLayout.pair([
        const SpreadUnit(index: 0, chapter: 1),
        const SpreadUnit(index: 1),
        const SpreadUnit(index: 2, chapter: 2),
      ], shift: false);
      expect([for (final s in spreads) s.pages], [[0], [1], [2]]);
    });

    test('a page finds its spread', () {
      final spreads = SpreadLayout.pair(units(4), shift: false);
      expect(SpreadLayout.indexOf(3, spreads), 1);
      expect(SpreadLayout.indexOf(9, spreads), isNull);
    });
  });

  group('border crop', () {
    test('a white margin around dark content is found', () {
      const w = 20, h = 20;
      final gray = Uint8List(w * h)..fillRange(0, w * h, 255);
      for (var y = 5; y < 15; y++) {
        for (var x = 4; x < 16; x++) {
          gray[y * w + x] = 90;
        }
      }
      final rect = BorderCrop.contentRect(gray, w, h)!;
      expect((rect.left, rect.top, rect.right, rect.bottom), (4.0, 5.0, 16.0, 15.0));
    });

    test('an image without margins is not cropped', () {
      final gray = Uint8List(400)..fillRange(0, 400, 120);
      expect(BorderCrop.contentRect(gray, 20, 20), isNull);
    });

    test('cropping away most of the page is refused', () {
      final gray = Uint8List(400)..fillRange(0, 400, 255);
      gray[210] = 0;
      expect(BorderCrop.contentRect(gray, 20, 20), isNull);
    });
  });

  group('zoom', () {
    test('a double tap zooms about the tapped point inside the page', () {
      final rect = ZoomMath.zoomRect(point: const Offset(100, 100), viewport: const Size(400, 800), scale: 2);
      expect(rect.width, 200);
      expect(rect.height, 400);
    });
  });

  group('progress writes', () {
    test('the first write goes now, quick ones wait, forced ones go', () {
      final throttle = ProgressWriteThrottle();
      final t = DateTime(2026, 1, 1);
      expect(throttle.decide(t), isA<WriteNow>());
      final later = throttle.decide(t.add(const Duration(seconds: 1)));
      expect(later, isA<WriteLater>());
      expect((later as WriteLater).delay, const Duration(seconds: 2));
      expect(throttle.decide(t.add(const Duration(seconds: 1)), force: true), isA<WriteNow>());
      expect(throttle.decide(t.add(const Duration(seconds: 5))), isA<WriteNow>());
    });
  });

  group('sleep timer', () {
    final now = DateTime(2026, 1, 1, 22);

    test('a timer fires once at its deadline and can be resumed', () {
      final state = const SleepTimerState().setMinutes(15, now);
      expect(state.isOn, isTrue);
      expect(state.isDue(now.add(const Duration(minutes: 14))), isFalse);
      final fired = state.fire(now.add(const Duration(minutes: 15)))!;
      expect(fired.fired, isTrue);
      expect(fired.fire(now.add(const Duration(minutes: 20))), isNull);
      final resumed = fired.resume(now.add(const Duration(minutes: 16)));
      expect(resumed.deadline, now.add(const Duration(minutes: 31)));
    });

    test('after this chapter fires at the chapter end only', () {
      final state = const SleepTimerState().setMinutes(SleepTimerState.chapterEnd, now);
      expect(state.untilChapterEnd, isTrue);
      expect(state.isDue(now.add(const Duration(hours: 5))), isFalse);
      expect(state.fireAtChapterEnd()?.fired, isTrue);
      expect(state.status(now), 'Stops after this chapter');
    });

    test('off clears the deadline', () {
      final state = const SleepTimerState().setMinutes(30, now).setMinutes(0, now);
      expect(state.isOn, isFalse);
      expect(state.deadline, isNull);
    });
  });

  group('auto scroll', () {
    test('faster levels cover more distance, and a hitch does not jump', () {
      final slow = autoScrollDistance(level: 1, duration: const Duration(milliseconds: 16));
      final fast = autoScrollDistance(level: 10, duration: const Duration(milliseconds: 16));
      expect(fast, greaterThan(slow));
      expect(autoScrollDistance(level: 4, duration: const Duration(seconds: 5)),
          autoScrollDistance(level: 4, duration: const Duration(milliseconds: 100)));
      expect(autoScrollDistance(level: 4, duration: Duration.zero), 0);
    });

    test('scroll steps are whole device pixels and the rest carries over', () {
      final split = autoScrollStep(1.6, 2);
      expect(split.step, 1.5);
      expect(split.rest, closeTo(0.1, 1e-9));
      expect(autoScrollStep(0.2, 2).step, 0);
    });
  });

  group('series reader flags', () {
    test('round trip through the viewer flags and keep foreign bits', () {
      const flags = SeriesReaderFlags(
        readingMode: ReadingMode.webtoon,
        scaleType: PageScaleType.fitWidth,
        zoomStart: ZoomStart.left,
        cropBorders: true,
        panelByPanel: true,
      );
      const foreign = 1 << 30;
      final stored = flags.applyTo(foreign);
      expect(stored & foreign, foreign);
      final read = SeriesReaderFlags.fromViewerFlags(stored);
      expect(read.readingMode, ReadingMode.webtoon);
      expect(read.scaleType, PageScaleType.fitWidth);
      expect(read.zoomStart, ZoomStart.left);
      expect(read.cropBorders, true);
      expect(read.panelByPanel, isTrue);
    });

    test('J2K\'s never-set -1 reads as defaults', () {
      final read = SeriesReaderFlags.fromViewerFlags(-1);
      expect(read.cropBorders, isNull);
      expect(read.panelByPanel, isFalse);
    });
  });

  group('strip width and speeds', () {
    test('levels are clamped and speed rises with the level', () {
      expect(AutoScrollSpeed.clampedLevel(0), 1);
      expect(AutoScrollSpeed.clampedLevel(99), 10);
      expect(AutoScrollSpeed.pointsPerSecond(5), greaterThan(AutoScrollSpeed.pointsPerSecond(4)));
    });
  });

  group('reading modes', () {
    test('both strip modes are webtoons, and the codes round trip', () {
      expect(ReadingMode.webtoon.isWebtoon, isTrue);
      expect(ReadingMode.continuousVertical.isWebtoon, isTrue);
      expect(ReadingMode.rightToLeft.isPaged, isTrue);
      expect(ReadingMode.fromCode(5), ReadingMode.continuousVertical);
    });
  });
}

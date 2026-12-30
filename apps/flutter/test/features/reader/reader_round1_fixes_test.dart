import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/reader/image_export.dart';
import 'package:yorin/features/reader/page_enhance.dart';
import 'package:yorin/features/reader/paged_viewer.dart';
import 'package:yorin/features/reader/reader_platform.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/spreads.dart';
import 'package:yorin/features/reader/zoom_math.dart';

void main() {
  group('ZoomMath.pagerHandoff (paged pages hand drags past their edge to the pager)', () {
    test('a page that took the whole drag keeps it', () {
      expect(ZoomMath.pagerHandoff(delta: -30, moved: -30), 0);
      expect(ZoomMath.pagerHandoff(delta: 12, moved: 12), 0);
    });

    test('a page at its edge passes the rest on, in the drag direction', () {
      expect(ZoomMath.pagerHandoff(delta: -30, moved: 0), -30);
      expect(ZoomMath.pagerHandoff(delta: -30, moved: -10), -20);
      expect(ZoomMath.pagerHandoff(delta: 25, moved: 5), 20);
    });

    test('rounding and opposite moves are not handed on', () {
      expect(ZoomMath.pagerHandoff(delta: -30, moved: -29.6), 0);
      expect(ZoomMath.pagerHandoff(delta: 10, moved: 14), 0);
      expect(ZoomMath.pagerHandoff(delta: 0, moved: 0), 0);
    });
  });

  group('ZoomMath.handoff (iOS StripZoomView: zoomed strip ends move the zoom frame)', () {
    test('within the strip nothing changes', () {
      final r = ZoomMath.handoff(inner: 500, innerMin: 0, innerMax: 1000, outer: 100, outerMax: 800, scale: 2);
      expect(r.inner, 500);
      expect(r.outer, 100);
    });

    test('past the start the zoom frame moves up, as far as it can', () {
      final r = ZoomMath.handoff(inner: -20, innerMin: 0, innerMax: 1000, outer: 100, outerMax: 800, scale: 2);
      expect(r.outer, 60);
      expect(r.inner, 0);
      final capped = ZoomMath.handoff(inner: -100, innerMin: 0, innerMax: 1000, outer: 100, outerMax: 800, scale: 2);
      expect(capped.outer, 0);
      expect(capped.inner, -50);
    });

    test('past the end the zoom frame moves down, as far as it can', () {
      final r = ZoomMath.handoff(inner: 1010, innerMin: 0, innerMax: 1000, outer: 700, outerMax: 800, scale: 2);
      expect(r.outer, 720);
      expect(r.inner, 1000);
      final atMax = ZoomMath.handoff(inner: 1010, innerMin: 0, innerMax: 1000, outer: 800, outerMax: 800, scale: 2);
      expect(atMax.outer, 800);
      expect(atMax.inner, 1010);
    });
  });

  group('orientationMask (iOS ReaderOrientation.mask(current:isPad:))', () {
    List<DeviceOrientation> mask(ReaderOrientation o, DeviceOrientation current, {bool pad = false}) =>
        orientationMask(o, current: current, isPad: pad);

    test('locked landscape keeps the side held', () {
      expect(mask(ReaderOrientation.lockedLandscape, DeviceOrientation.landscapeLeft), [DeviceOrientation.landscapeLeft]);
      expect(mask(ReaderOrientation.lockedLandscape, DeviceOrientation.landscapeRight), [DeviceOrientation.landscapeRight]);
      expect(mask(ReaderOrientation.lockedLandscape, DeviceOrientation.portraitUp), [DeviceOrientation.landscapeRight]);
    });

    test('locked to current keeps the exact side, upside down only on iPad', () {
      expect(mask(ReaderOrientation.lockedCurrent, DeviceOrientation.landscapeLeft), [DeviceOrientation.landscapeLeft]);
      expect(mask(ReaderOrientation.lockedCurrent, DeviceOrientation.landscapeRight), [DeviceOrientation.landscapeRight]);
      expect(mask(ReaderOrientation.lockedCurrent, DeviceOrientation.portraitDown), [DeviceOrientation.portraitUp]);
      expect(mask(ReaderOrientation.lockedCurrent, DeviceOrientation.portraitDown, pad: true), [DeviceOrientation.portraitDown]);
    });

    test('portrait is upright only on a phone', () {
      expect(mask(ReaderOrientation.portrait, DeviceOrientation.portraitUp), [DeviceOrientation.portraitUp]);
      expect(mask(ReaderOrientation.portrait, DeviceOrientation.portraitUp, pad: true),
          [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
      expect(mask(ReaderOrientation.free, DeviceOrientation.portraitUp), isEmpty);
      expect(mask(ReaderOrientation.landscape, DeviceOrientation.portraitUp),
          [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    });
  });

  group('PageEnhance (iOS PageEnhance)', () {
    test('only pages narrower than the screen are enhanced', () {
      expect(PageEnhance.parameters(imagePixelWidth: 1170, displayPixelWidth: 1170), isNull);
      expect(PageEnhance.parameters(imagePixelWidth: 1169, displayPixelWidth: 1170), isNull, reason: 'within tolerance');
      expect(PageEnhance.parameters(imagePixelWidth: 1400, displayPixelWidth: 1170), isNull);
      expect(PageEnhance.parameters(imagePixelWidth: 600, displayPixelWidth: 1170, sourcePixelWidth: 2000), isNull,
          reason: 'judged by the source page width');
    });

    test('scale is capped at 4 and sharpening grows with it', () {
      final mild = PageEnhance.parameters(imagePixelWidth: 1000, displayPixelWidth: 1100)!;
      expect(mild.scale, closeTo(1.1, 1e-9));
      expect(mild.sharpness, closeTo(0.2 + 0.25 * 0.05, 1e-9));
      expect(mild.sharpenRadius, 1.5);
      final strong = PageEnhance.parameters(imagePixelWidth: 200, displayPixelWidth: 1170)!;
      expect(strong.scale, 4);
      expect(strong.sharpness, closeTo(0.45, 1e-9));
      expect(strong.unsharpRadius, closeTo(2, 1e-9));
      expect(strong.unsharpIntensity, closeTo(0.35, 1e-9));
    });

    test('render upscales to the output size in bands and keeps flat colour flat', () {
      const w = 10, h = 7;
      final rgba = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        rgba.setAll(i * 4, [120, 60, 200, 255]);
      }
      final p = PageEnhance.parameters(imagePixelWidth: w, displayPixelWidth: 25)!;
      final bands = PageEnhance.render(rgba, w, h, p, bandHeight: 8);
      final (outW, outH) = PageEnhance.outputSize(width: w, height: h, scale: p.scale);
      expect(outW, 25);
      expect(bands.length, (outH / 8).ceil());
      expect(bands.fold<int>(0, (sum, b) => sum + b.length), outW * outH * 4);
      for (final band in bands) {
        for (var i = 0; i < band.length; i += 4) {
          expect(band.sublist(i, i + 4), [120, 60, 200, 255]);
        }
      }
    });

    test('render sharpens an edge (overshoot on both sides)', () {
      const w = 8, h = 4;
      final rgba = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final v = x < w / 2 ? 60 : 180;
          rgba.setAll((y * w + x) * 4, [v, v, v, 255]);
        }
      }
      final p = PageEnhance.parameters(imagePixelWidth: w, displayPixelWidth: 24)!;
      final row = PageEnhance.render(rgba, w, h, p).first.sublist(0, 24 * 4);
      final reds = [for (var i = 0; i < row.length; i += 4) row[i]];
      expect(reds.reduce((a, b) => a < b ? a : b), lessThan(60));
      expect(reds.reduce((a, b) => a > b ? a : b), greaterThan(180));
    });
  });

  group('ImageExport (iOS ImageExport)', () {
    test('file names drop reserved characters and keep 60 characters', () {
      expect(ImageExport.fileName('One/Piece: "Wano"', suffix: 'Ch. 1 p3'), 'One Piece Wano - Ch. 1 p3');
      expect(ImageExport.fileName('', suffix: 'Ch. 1 p3'), 'Yorin - Ch. 1 p3');
      expect(ImageExport.fileName('a' * 80, suffix: 'x'), '${'a' * 60} - x');
    });

    test('PNG up to eight million pixels, JPEG past it', () {
      expect(ImageExport.encodesAsPng(2000, 4000), isTrue);
      expect(ImageExport.encodesAsPng(2000, 4001), isFalse);
    });
  });

  group('Minimal buttons of a reader who never chose (iOS ReaderMinimalButton.migrated)', () {
    test('the old toggles carry over, no rotation lock where it cannot lock', () {
      expect(MinimalButtonKind.migrated(showRotationLock: true, showCropBorders: false, rotationLockSupported: true),
          [MinimalButtonKind.rotationLock]);
      expect(MinimalButtonKind.migrated(showRotationLock: true, showCropBorders: true, rotationLockSupported: false),
          [MinimalButtonKind.cropBorders]);
      expect(MinimalButtonKind.migrated(showRotationLock: false, showCropBorders: false, rotationLockSupported: true), isEmpty);
    });

    test('read from the store: stored list wins, else the old toggles', () {
      final fresh = SettingsStore(MemorySettingsBackend({'reader_show_crop_button': true}));
      expect(ReaderSettings.minimalButtonsIn(fresh, rotationLockSupported: true),
          [MinimalButtonKind.rotationLock, MinimalButtonKind.cropBorders]);
      final chosen = SettingsStore(MemorySettingsBackend({
        'reader_show_crop_button': true,
        'reader_minimal_buttons': ['bookmarkChapter'],
      }));
      expect(ReaderSettings.minimalButtonsIn(chosen, rotationLockSupported: true), [MinimalButtonKind.bookmarkChapter]);
    });
  });

  group('ReaderPanelLayout (iOS iPad side panel)', () {
    test('widths stay between 260 and 420, leaving the pages 55%', () {
      expect(ReaderPanelLayout.widest(1180), 420);
      expect(ReaderPanelLayout.widest(820), 368, reason: '820 x (1 - 0.55) is just under 369 in doubles, as on iOS');
      expect(ReaderPanelLayout.fits(820), isTrue);
      expect(ReaderPanelLayout.fits(500), isFalse);
      expect(ReaderPanelLayout.clampedWidth(500, 1180), 420);
      expect(ReaderPanelLayout.clampedWidth(100, 1180), 260);
      expect(ReaderPanelLayout.clampedWidth(320.4, 1180), 320);
    });

    test('shows only when on, on an iPad, open and with room', () {
      expect(ReaderPanelLayout.shows(enabled: true, pad: true, open: true, total: 1180), isTrue);
      expect(ReaderPanelLayout.shows(enabled: true, pad: true, open: false, total: 1180), isFalse);
      expect(ReaderPanelLayout.shows(enabled: true, pad: false, open: true, total: 1180), isFalse);
      expect(ReaderPanelLayout.available(enabled: true, pad: true, total: 400), isFalse);
      expect(ReaderPanelLayout.available(enabled: false, pad: true, total: 1180), isFalse);
    });

    test('the side panel keys: on is synced, open and width are this device', () {
      expect(ReaderKeys.synced, contains(ReaderKeys.sidePanel));
      expect(ReaderKeys.sidePanelOpen.defaultValue, isTrue);
      expect(ReaderKeys.sidePanelWidth.defaultValue, 320);
      expect(ReaderKeys.sidePanelOpen.synced, isFalse);
    });
  });

  test('a re-paired spread on screen keeps its place (so its zoom is kept)', () {
    const shown = ReaderSpread([2, 3]);
    expect(PagedSpreads.keptIndex(shown, const [ReaderSpread([0]), ReaderSpread([1]), ReaderSpread([2, 3])]), 2);
    expect(PagedSpreads.keptIndex(shown, const [ReaderSpread([0, 1]), ReaderSpread([2]), ReaderSpread([3])]), isNull);
    expect(PagedSpreads.keptIndex(null, const [ReaderSpread([0])]), isNull);
  });
}

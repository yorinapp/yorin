// iPhone feedback of 17 Dec: long strip pages came out squashed. Impeller clamps a decode to the GPU's largest
// texture on each axis on its own, so a page taller than that lost height; tall pages now decode in Dart and keep
// their aspect. Slots use the viewport as their placeholder (iOS `StripScrolling.pageHeight`), and a tap that stops
// a drag or fling is told apart from one on still pages.
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/image_header.dart';
import 'package:yorin/features/reader/page_decoder.dart';
import 'package:yorin/features/reader/page_loader.dart';
import 'package:yorin/features/reader/reader_page_image.dart';
import 'package:yorin/features/reader/viewer_handle.dart';
import 'package:yorin/sources/demo/demo_source.dart';

Uint8List _png(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(200, 40, 40));
  return img.encodePng(image);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a page taller than the engine may decode is decoded in Dart at its own aspect', () async {
    final bytes = _png(40, 9000);
    expect(engineDecodeKeepsAspect(bytes, targetWidth: 40), isFalse);
    expect(engineDecodeKeepsAspect(_png(40, 800), targetWidth: 40), isTrue);
    // Narrower than the page: the rows shrink with it, and fit again.
    expect(engineDecodeKeepsAspect(bytes, targetWidth: 20), isTrue);
    // Never upscaled: a wider target decodes at the page's own 40 pixels, 9000 rows.
    expect(engineDecodeKeepsAspect(bytes, targetWidth: 1170), isFalse);

    final pixels = decodeRgbaInDart(bytes, width: 20)!;
    expect((pixels.width, pixels.height), (20, 4500));
    expect(pixels.bytes.length, 20 * 4500 * 4);
    expect(pixels.bytes.sublist(0, 4), [200, 40, 40, 255]);
  });

  test('decodeSliced keeps a very tall page at its aspect, in pieces', () async {
    final page = await decodeSliced(_png(40, 9000), targetWidth: 40, maxPieceHeight: 2000);
    try {
      expect(page.width, 40);
      expect(page.height, 9000);
      expect(page.pieces.length, 5);
      expect(page.pieces.every((p) => p.height <= 2000), isTrue);
    } finally {
      page.dispose();
    }
  });

  test('engineDecodeSize never upscales', () {
    expect(engineDecodeSize(const ImageSize(800, 16000), 1170), (800, 16000));
    expect(engineDecodeSize(const ImageSize(800, 16000), 400), (400, 8000));
  });

  test('a strip slot is the page shape once known, else the viewport high', () async {
    final loader = PageLoader(source: DemoSource(), fetch: (url, headers) async => _png(300, 900));
    const page = ReaderPage(index: 0, url: 'p0', imageUrl: 'https://example.invalid/p0.png');
    expect(ReaderPageImage.slotHeight(loader, page, width: 390, placeholder: 844), 844);
    expect(ReaderPageImage.slotHeight(loader, page, width: 390, placeholder: 0), 390 * ReaderPageImage.placeholderAspect);
  });

  test('measurePage reads the header, and gives up quietly on bytes it cannot read', () async {
    expect(await measurePage(_png(12, 34)), const ImageSize(12, 34));
    expect(await measurePage(Uint8List.fromList(List.filled(64, 7))), isNull);
  });

  group('ScrollStopTracker', () {
    final metrics = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 100,
      pixels: 0,
      viewportDimension: 10,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 1,
    );

    testWidgets('a drag or fling counts while under way and for the event that stops it', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final tracker = ScrollStopTracker();
      expect(tracker.scrolling, isFalse);
      tracker.notice(ScrollStartNotification(metrics: metrics, context: context, dragDetails: DragStartDetails()));
      expect(tracker.scrolling, isTrue);
      tracker.notice(ScrollEndNotification(metrics: metrics, context: context));
      expect(tracker.scrolling, isTrue, reason: 'the touch being handled is what stopped it');
      await tester.pump();
      expect(tracker.scrolling, isFalse);
    });

    testWidgets('scrolls the reader drives itself never count', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final tracker = ScrollStopTracker();
      tracker.notice(ScrollStartNotification(metrics: metrics, context: context));
      expect(tracker.scrolling, isFalse);
      tracker.notice(ScrollEndNotification(metrics: metrics, context: context));
      expect(tracker.scrolling, isFalse);
    });
  });
}

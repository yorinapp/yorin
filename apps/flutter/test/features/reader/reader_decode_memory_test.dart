// Review of the tall-page fixes: the engine path never upscales a narrow page (instantiateImageCodec does by default,
// which pushed narrow strip pages past the engine's row limit and squashed them, and cost the square of the upscale
// in memory), and Dart decodes of whole pages run one at a time.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:yorin/features/reader/page_decoder.dart';

Uint8List _png(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(10, 120, 200));
  return img.encodePng(image);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decodeSliced keeps a page narrower than the target at its own width', () async {
    // 40 x 7000 fits the engine at its own width; upscaled to 100 it would be 17500 rows, past the limit.
    final page = await decodeSliced(_png(40, 7000), targetWidth: 100, maxPieceHeight: 4000);
    try {
      expect(page.width, 40);
      expect(page.height, 7000);
      expect(page.pieces.every((p) => p.height <= 4000), isTrue);
    } finally {
      page.dispose();
    }
  });

  test('decodeRgba never upscales on the engine path', () async {
    final pixels = (await decodeRgba(_png(30, 60), targetWidth: 90))!;
    expect((pixels.width, pixels.height), (30, 60));
    expect(pixels.bytes.length, 30 * 60 * 4);
  });

  test('heavy decodes run one at a time, and a failure does not block the next', () async {
    var running = 0;
    var most = 0;
    Future<int> job(int value, {bool fail = false}) async {
      running++;
      most = running > most ? running : most;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      running--;
      if (fail) throw StateError('decode failed');
      return value;
    }

    final first = runHeavyDecode(() => job(1));
    final failing = runHeavyDecode(() => job(2, fail: true));
    final third = runHeavyDecode(() => job(3));
    expect(await first, 1);
    await expectLater(failing, throwsStateError);
    expect(await third, 3);
    expect(most, 1);
  });
}

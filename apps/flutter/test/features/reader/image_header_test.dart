import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/reader/image_header.dart';
import 'package:yorin/sources/demo/demo_images.dart';

Uint8List _bytes(List<int> head, [int pad = 32]) => Uint8List.fromList([...head, ...List.filled(pad, 0)]);

void main() {
  test('PNG width and height from IHDR', () {
    final png = _bytes([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52,
      0, 0, 0x03, 0x20, 0, 0, 0x04, 0xB0, // 800 x 1200
    ]);
    expect(readImageSize(png), const ImageSize(800, 1200));
  });

  test('JPEG skips segments to the frame header', () {
    final jpeg = _bytes([
      0xFF, 0xD8, //
      0xFF, 0xE0, 0, 4, 0, 0, // APP0, length 4
      0xFF, 0xC0, 0, 17, 8, 0x05, 0xDC, 0x02, 0xBC, // SOF0: 8 bits, height 1500, width 700
    ]);
    expect(readImageSize(jpeg), const ImageSize(700, 1500));
  });

  test('GIF and BMP', () {
    expect(readImageSize(_bytes([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x40, 0x01, 0xF0, 0x00])),
        const ImageSize(320, 240));
    expect(readImageSize(encodeBmp(7, 9, (x, y) => 0)), const ImageSize(7, 9));
  });

  test('WebP lossy, lossless and extended', () {
    Uint8List webp(String chunk, List<int> body) =>
        _bytes([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits, ...chunk.codeUnits, ...body]);
    // VP8X: canvas width-1 and height-1 as 24-bit at 24 and 27.
    expect(readImageSize(webp('VP8X', [0, 0, 0, 0, 0, 0, 0, 0, 0x1F, 0x03, 0, 0x57, 0x04, 0])),
        const ImageSize(800, 1112));
    // VP8L: signature 0x2f at 20, then 14-bit width-1 and height-1.
    final bits = (99) | (199 << 14);
    expect(
      readImageSize(webp('VP8L', [0, 0, 0, 0, 0x2F, bits & 0xFF, (bits >> 8) & 0xFF, (bits >> 16) & 0xFF, bits >> 24])),
      const ImageSize(100, 200),
    );
    // VP8: frame tag and start code, then 14-bit width and height at 26 and 28.
    expect(readImageSize(webp('VP8 ', [0, 0, 0, 0, 0, 0, 0, 0x9D, 0x01, 0x2A, 0x90, 0x01, 0x2C, 0x01])),
        const ImageSize(400, 300));
    expect(const ImageSize(400, 300).aspect, 0.75);
  });

  test('unknown or short data has no size', () {
    expect(readImageSize(Uint8List(4)), isNull);
    expect(readImageSize(_bytes([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])), isNull);
  });
}

/// Offline images for the demo source, drawn in pure Dart as uncompressed 24-bit BMPs and handed out as `data:`
/// URIs, so covers and pages work in widget tests and on a device without network or assets.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A colour as 0xRRGGBB.
typedef Rgb = int;

/// Encodes [width] x [height] pixels from [pixel] (0xRRGGBB at x, y; y = 0 is the top row) as a BMP file.
Uint8List encodeBmp(int width, int height, Rgb Function(int x, int y) pixel) {
  final rowSize = (width * 3 + 3) & ~3;
  final imageSize = rowSize * height;
  const headerSize = 14 + 40;
  final bytes = Uint8List(headerSize + imageSize);
  final data = ByteData.sublistView(bytes);
  bytes[0] = 0x42; // 'B'
  bytes[1] = 0x4D; // 'M'
  data.setUint32(2, bytes.length, Endian.little);
  data.setUint32(10, headerSize, Endian.little);
  data.setUint32(14, 40, Endian.little);
  data.setInt32(18, width, Endian.little);
  data.setInt32(22, height, Endian.little); // positive: rows stored bottom-up
  data.setUint16(26, 1, Endian.little);
  data.setUint16(28, 24, Endian.little);
  data.setUint32(34, imageSize, Endian.little);
  for (var y = 0; y < height; y++) {
    final row = headerSize + (height - 1 - y) * rowSize;
    for (var x = 0; x < width; x++) {
      final rgb = pixel(x, y);
      final offset = row + x * 3;
      bytes[offset] = rgb & 0xFF;
      bytes[offset + 1] = (rgb >> 8) & 0xFF;
      bytes[offset + 2] = (rgb >> 16) & 0xFF;
    }
  }
  return bytes;
}

String bmpDataUri(Uint8List bmp) => 'data:image/bmp;base64,${base64Encode(bmp)}';

/// A saturated colour for [hue] in degrees, at [value] brightness (HSV with full-ish saturation).
Rgb hueColor(double hue, {double saturation = 0.55, double value = 0.85}) {
  final h = (hue % 360) / 60;
  final c = value * saturation;
  final x = c * (1 - ((h % 2) - 1).abs());
  final m = value - c;
  final (r, g, b) = switch (h.floor()) {
    0 => (c, x, 0.0),
    1 => (x, c, 0.0),
    2 => (0.0, c, x),
    3 => (0.0, x, c),
    4 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  int channel(double v) => ((v + m) * 255).round().clamp(0, 255);
  return channel(r) << 16 | channel(g) << 8 | channel(b);
}

Rgb _mix(Rgb a, Rgb b, double t) {
  int lerp(int shift) {
    final from = (a >> shift) & 0xFF;
    final to = (b >> shift) & 0xFF;
    return (from + (to - from) * t).round().clamp(0, 255);
  }

  return lerp(16) << 16 | lerp(8) << 8 | lerp(0);
}

/// A 3x5 pixel font for digits, one row per string.
const _digits = <List<String>>[
  ['111', '101', '101', '101', '111'],
  ['010', '110', '010', '010', '111'],
  ['111', '001', '111', '100', '111'],
  ['111', '001', '111', '001', '111'],
  ['101', '101', '111', '001', '001'],
  ['111', '100', '111', '001', '111'],
  ['111', '100', '111', '101', '111'],
  ['111', '001', '001', '001', '001'],
  ['111', '101', '111', '101', '111'],
  ['111', '101', '111', '001', '111'],
];

/// Whether the pixel at [x], [y] is ink when [number] is drawn centred in a [width] x [height] box with [scale]
/// pixels per font dot.
bool _numberInk(int number, int x, int y, int width, int height, int scale) {
  final text = '$number';
  final textWidth = (text.length * 4 - 1) * scale;
  final left = (width - textWidth) ~/ 2;
  final top = (height - 5 * scale) ~/ 2;
  final dx = x - left;
  final dy = y - top;
  if (dx < 0 || dy < 0 || dx >= textWidth || dy >= 5 * scale) return false;
  final cell = dx ~/ scale;
  final glyph = cell ~/ 4;
  final column = cell % 4;
  if (column == 3) return false;
  return _digits[text.codeUnitAt(glyph) - 48][dy ~/ scale][column] == '1';
}

/// A 2:3 cover for title [index]: a diagonal two-tone gradient with the title's number.
Uint8List demoCover(int index, {int width = 90, int height = 135}) {
  final hue = (index * 47) % 360.0;
  final top = hueColor(hue, value: 0.9);
  final bottom = hueColor(hue + 40, value: 0.45);
  return encodeBmp(width, height, (x, y) {
    if (_numberInk(index + 1, x, y, width, height, 6)) return 0xFFFFFF;
    return _mix(top, bottom, (x / width + y / height) / 2);
  });
}

/// A reader page: a light paper colour, a frame, horizontal "panel" bands and the page number in large digits.
Uint8List demoPage(int seed, int pageNumber, {int width = 160, int height = 240}) {
  final paper = _mix(0xFFFFFF, hueColor(seed * 47.0), 0.12);
  final ink = hueColor(seed * 47.0 + 180, value: 0.35);
  final panel = _mix(paper, ink, 0.18);
  final scale = (width ~/ 16).clamp(2, 16);
  return encodeBmp(width, height, (x, y) {
    if (x < 3 || y < 3 || x >= width - 3 || y >= height - 3) return ink;
    if (_numberInk(pageNumber, x, y, width, height, scale)) return ink;
    // Three panel bands with gutters, as a stand-in for a manga page layout.
    final band = (y * 3) ~/ height;
    final inBand = (y * 3) % height;
    if (inBand < height ~/ 30 || x < 8 || x >= width - 8) return paper;
    return band.isEven ? panel : paper;
  });
}

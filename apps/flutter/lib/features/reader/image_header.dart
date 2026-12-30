/// Reads an image's pixel size from the first bytes of its file, without decoding it, so the reader can reserve a
/// page's slot before the image is decoded (docs/flutter-rewrite.md section 10). PNG, JPEG, GIF, WebP and BMP.
library;

import 'dart:typed_data';

class ImageSize {
  const ImageSize(this.width, this.height);
  final int width;
  final int height;

  /// Height over width; 0 when unknown.
  double get aspect => width == 0 ? 0 : height / width;

  @override
  bool operator ==(Object other) => other is ImageSize && other.width == width && other.height == height;
  @override
  int get hashCode => Object.hash(width, height);
  @override
  String toString() => 'ImageSize($width x $height)';
}

ImageSize? readImageSize(Uint8List b) {
  if (b.length < 10) return null;
  final data = ByteData.sublistView(b);
  // PNG: signature, then the IHDR chunk's width and height.
  if (b.length >= 24 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    return ImageSize(data.getUint32(16), data.getUint32(20));
  }
  // GIF87a / GIF89a: logical screen size.
  if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return ImageSize(data.getUint16(6, Endian.little), data.getUint16(8, Endian.little));
  }
  // BMP: BITMAPINFOHEADER width and height (negative height means top-down rows).
  if (b.length >= 26 && b[0] == 0x42 && b[1] == 0x4D) {
    return ImageSize(data.getInt32(18, Endian.little).abs(), data.getInt32(22, Endian.little).abs());
  }
  // WebP: RIFF....WEBP and one of VP8, VP8L, VP8X.
  if (b.length >= 30 && _ascii(b, 0, 'RIFF') && _ascii(b, 8, 'WEBP')) return _webp(b, data);
  // JPEG: walk the segments to the first start-of-frame.
  if (b[0] == 0xFF && b[1] == 0xD8) return _jpeg(b, data);
  return null;
}

bool _ascii(Uint8List b, int at, String text) {
  for (var i = 0; i < text.length; i++) {
    if (b[at + i] != text.codeUnitAt(i)) return false;
  }
  return true;
}

ImageSize? _webp(Uint8List b, ByteData data) {
  if (_ascii(b, 12, 'VP8X')) {
    int u24(int at) => b[at] | b[at + 1] << 8 | b[at + 2] << 16;
    return ImageSize(u24(24) + 1, u24(27) + 1);
  }
  if (_ascii(b, 12, 'VP8L')) {
    final bits = data.getUint32(21, Endian.little);
    return ImageSize((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
  }
  if (_ascii(b, 12, 'VP8 ')) {
    return ImageSize(data.getUint16(26, Endian.little) & 0x3FFF, data.getUint16(28, Endian.little) & 0x3FFF);
  }
  return null;
}

ImageSize? _jpeg(Uint8List b, ByteData data) {
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) return null;
    final marker = b[i + 1];
    if (marker == 0xFF) {
      i++;
      continue;
    }
    // Markers without a length.
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      i += 2;
      continue;
    }
    final length = data.getUint16(i + 2);
    // SOF0…SOF15 except DHT (C4), JPG (C8) and DAC (CC).
    if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
      return ImageSize(data.getUint16(i + 7), data.getUint16(i + 5));
    }
    i += 2 + length;
  }
  return null;
}

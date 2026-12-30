/// Getting a page out of the reader (iOS `ImageExport`): the decoded image encoded to PNG, or JPEG past
/// [ImageExport.pngPixelLimit], under a file name made from the series title.
library;

import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

abstract final class ImageExport {
  /// Up to this many pixels an image is PNG (crisp text on cards); past it, JPEG keeps tall screenshots to a size
  /// messaging apps accept.
  static const pngPixelLimit = 8000000;

  /// The app's name, for a title that leaves nothing (iOS `Brand.name`).
  static const brandName = 'Yorin';

  static final _reserved = RegExp(r'[/\\:?%*|"<>\n\r\t]');

  /// A file name from a manga title: no path separators or reserved characters, not too long, then " - " and
  /// [suffix] (iOS `ImageExport.fileName(_:suffix:)`).
  static String fileName(String title, {required String suffix}) {
    final cleaned = title.replaceAll(_reserved, ' ').split(' ').where((p) => p.isNotEmpty).join(' ');
    final base = String.fromCharCodes(cleaned.runes.take(60)).trim();
    return [base.isEmpty ? brandName : base, suffix].where((p) => p.isNotEmpty).join(' - ');
  }

  /// Whether an image of [width] x [height] pixels is shared as PNG.
  static bool encodesAsPng(int width, int height) => width * height <= pngPixelLimit;

  /// The page's bytes decoded and encoded again as PNG (or JPEG at 0.9 past [pngPixelLimit]), with the file
  /// extension; null when they cannot be decoded (iOS `ImageExport.encoded` of the page's `fullImage`).
  static Future<({Uint8List data, String extension})?> encoded(Uint8List bytes) async {
    final ui.Image image;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
    try {
      if (encodesAsPng(image.width, image.height)) {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        return png == null ? null : (data: png.buffer.asUint8List(), extension: 'png');
      }
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (raw == null) return null;
      final width = image.width, height = image.height;
      final rgba = raw.buffer.asUint8List();
      final jpg = await Isolate.run(() => img.encodeJpg(
            img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4),
            quality: 90,
          ));
      return (data: jpg, extension: 'jpg');
    } finally {
      image.dispose();
    }
  }
}

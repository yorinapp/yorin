/// [SocialImageCodec] on package `image` (pure Dart); `friendsSocialOverrides` installs it as
/// `socialImageCodecProvider`.
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import '../social_platform.dart';

class ImagePackageCodec implements SocialImageCodec {
  const ImagePackageCodec();

  @override
  bool get isAvailable => true;

  @override
  Future<Uint8List?> jpeg(Uint8List image, {required int maxWidth, int? maxHeight, required int quality}) =>
      compute(_jpeg, (image, maxWidth, maxHeight, quality));

  @override
  Future<Uint8List?> cardArt(Uint8List image, {required ({double left, double top, double width, double height}) crop,
          required int width, required int height, required int quality}) =>
      compute(_cardArt, (image, crop, width, height, quality));
}

Uint8List? _jpeg((Uint8List, int, int?, int) args) {
  final (bytes, maxWidth, maxHeight, quality) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null || decoded.width == 0 || decoded.height == 0) return null;
  var scale = maxWidth / decoded.width;
  if (maxHeight != null) scale = scale < maxHeight / decoded.height ? scale : maxHeight / decoded.height;
  final resized = scale >= 1
      ? decoded
      : img.copyResize(decoded,
          width: (decoded.width * scale).round(), height: (decoded.height * scale).round(), interpolation: img.Interpolation.average);
  return Uint8List.fromList(img.encodeJpg(resized, quality: quality));
}

Uint8List? _cardArt((Uint8List, ({double left, double top, double width, double height}), int, int, int) args) {
  final (bytes, crop, width, height, quality) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null || crop.width <= 0 || crop.height <= 0) return null;
  final canvas = img.Image(width: width, height: height)..clear(img.ColorRgb8(0x80, 0x80, 0x80));
  // The image's rectangle on the canvas: the crop maps onto the whole canvas.
  final scaleX = width / (crop.width * decoded.width);
  final scaleY = height / (crop.height * decoded.height);
  final drawW = (decoded.width * scaleX).round();
  final drawH = (decoded.height * scaleY).round();
  final x = (-crop.left * decoded.width * scaleX).round();
  final y = (-crop.top * decoded.height * scaleY).round();
  final scaled = img.copyResize(decoded, width: drawW, height: drawH, interpolation: img.Interpolation.average);
  img.compositeImage(canvas, scaled, dstX: x, dstY: y);
  return Uint8List.fromList(img.encodeJpg(canvas, quality: quality));
}

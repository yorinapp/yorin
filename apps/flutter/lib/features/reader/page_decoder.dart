/// Decoding a reader page when the plain image widget is not enough: a tall strip page is cut into slices so no
/// texture is taller than the GPU allows, and a page with "crop borders" is cut to its content. Everything else is
/// decoded by Flutter's own image pipeline at display width (reader_page_image.dart).
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'image_header.dart';
import 'strip_slicing.dart';
import 'zoom_math.dart';

/// A decoded page as one or more images stacked top to bottom, all [width] pixels wide.
class DecodedPage {
  DecodedPage(this.pieces) : assert(pieces.isNotEmpty);
  final List<ui.Image> pieces;

  int get width => pieces.first.width;
  int get height => pieces.fold(0, (sum, p) => sum + p.height);

  void dispose() {
    for (final piece in pieces) {
      piece.dispose();
    }
  }
}

/// Decodes [bytes] at most [width] pixels wide. Never upscaled: `instantiateImageCodec` upscales by default, and a
/// narrow page upscaled to the screen's width can grow past [maxEngineDecodeRows], where the engine squashes it (and
/// it costs the square of the upscale in memory).
Future<ui.Image> _decode(Uint8List bytes, {int? width}) async {
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: width, allowUpscaling: false);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// The content rectangle of a page as fractions of it (0..1), or null when nothing is worth cropping. Looks at a
/// small copy, as iOS `BorderCrop.contentRect(of:)`.
Future<ui.Rect?> detectCropRect(Uint8List bytes) async {
  final small = await _decode(bytes, width: 300);
  try {
    final data = await small.toByteData();
    if (data == null) return null;
    return BorderCrop.fractionOfRgba(data.buffer.asUint8List(), small.width, small.height);
  } finally {
    small.dispose();
  }
}

/// The most pixel rows one decode may hand to the engine. Impeller clamps a decode to the GPU's largest texture on
/// each axis on its own (`image_decoder_impeller.cc`, `std::min` of width and of height), so a strip page taller
/// than that came back squashed: the user's webtoon pages drawn at three quarters of their height. Taller pages are
/// decoded in Dart instead, off the main thread, and only their slices reach the GPU.
const maxEngineDecodeRows = 8192;

/// Decoded pixels, RGBA rows top to bottom, [width] by [height].
class RgbaPixels {
  const RgbaPixels(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width;
  final int height;
}

/// The size the engine would decode a [source] page at for [targetWidth] (never wider than the page itself), at the
/// page's own aspect.
(int, int) engineDecodeSize(ImageSize source, int? targetWidth) {
  final width = targetWidth == null ? source.width : math.min(targetWidth, source.width);
  return (width, (width * source.height / source.width).round());
}

/// Whether decoding [bytes] at [targetWidth] stays within [maxEngineDecodeRows], so the engine keeps its aspect.
/// Unknown headers go to the engine (it reads more formats than [readImageSize]).
bool engineDecodeKeepsAspect(Uint8List bytes, {int? targetWidth}) {
  final source = readImageSize(bytes);
  if (source == null || source.width == 0 || source.height == 0) return true;
  return engineDecodeSize(source, targetWidth).$2 <= maxEngineDecodeRows;
}

/// [bytes] decoded to RGBA at [targetWidth] pixels wide (never upscaled), always at the page's own aspect: by the
/// engine when it fits [maxEngineDecodeRows], else in Dart on another isolate; if Dart cannot read the format, by the
/// engine at a width narrow enough to keep the aspect. [straight] asks for unpremultiplied alpha.
Future<RgbaPixels?> decodeRgba(Uint8List bytes, {int? targetWidth, bool straight = false}) async {
  final source = readImageSize(bytes);
  var width = targetWidth;
  if (source != null && source.width > 0 && source.height > 0) {
    final (decodeWidth, decodeHeight) = engineDecodeSize(source, targetWidth);
    if (decodeHeight > maxEngineDecodeRows) {
      final pixels = await runHeavyDecode(() => Isolate.run(() => decodeRgbaInDart(bytes, width: decodeWidth)));
      if (pixels != null) return pixels;
      width = math.max(1, (maxEngineDecodeRows * source.width / source.height).floor());
    }
  }
  final full = await _decode(bytes, width: width);
  try {
    final data = await full.toByteData(format: straight ? ui.ImageByteFormat.rawStraightRgba : ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    return RgbaPixels(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), full.width, full.height);
  } finally {
    full.dispose();
  }
}

Future<void> _heavyQueue = Future.value();

/// Runs [job], a decode that holds a whole page's pixels on the CPU (a long strip page decoded in Dart, an enhance),
/// after the ones before it: one at a time, so a strip that lays out several tall pages at once never holds all their
/// pixels together (hundreds of MB each for a long webtoon page). A failed job does not hold up the next.
Future<T> runHeavyDecode<T>(Future<T> Function() job) {
  final run = _heavyQueue.then((_) => job());
  _heavyQueue = run.then<void>((_) {}, onError: (Object _) {});
  return run;
}

/// The Dart decoder behind [decodeRgba] for pages too tall for the engine: no texture, so no clamp. Null when the
/// format is not one the `image` package reads.
RgbaPixels? decodeRgbaInDart(Uint8List bytes, {int? width}) {
  var image = img.decodeImage(bytes);
  if (image == null) return null;
  image = img.bakeOrientation(image);
  if (width != null && width > 0 && image.width > width) {
    image = img.copyResize(image, width: width, interpolation: img.Interpolation.average);
  }
  if (image.format != img.Format.uint8 || image.numChannels != 4 || image.hasPalette) {
    image = image.convert(format: img.Format.uint8, numChannels: 4, alpha: 255);
  }
  return RgbaPixels(image.getBytes(order: img.ChannelOrder.rgba), image.width, image.height);
}

/// Decodes [bytes] at [targetWidth] pixels, cut to [crop] (fractions of the page) when given, and into pieces of at
/// most [maxPieceHeight] pixel rows. Pieces are rebuilt from the pixel rows, so the full-height image is only ever
/// read on the CPU, never drawn. A page taller than [maxEngineDecodeRows] at that width is decoded in Dart, so it
/// keeps its aspect (see [maxEngineDecodeRows]).
Future<DecodedPage> decodeSliced(
  Uint8List bytes, {
  required int targetWidth,
  required int maxPieceHeight,
  ui.Rect? crop,
}) async {
  if (!engineDecodeKeepsAspect(bytes, targetWidth: targetWidth)) {
    final pixels = await decodeRgba(bytes, targetWidth: targetWidth);
    if (pixels == null) throw StateError('Could not decode the page');
    return _slice(pixels.bytes, pixels.width, pixels.height, crop: crop, maxPieceHeight: maxPieceHeight);
  }
  final full = await _decode(bytes, width: targetWidth);
  try {
    final width = full.width;
    final height = full.height;
    if (crop == null && height <= maxPieceHeight) return DecodedPage([full.clone()]);
    final data = await full.toByteData();
    if (data == null) return DecodedPage([full.clone()]);
    return await _slice(data.buffer.asUint8List(), width, height, crop: crop, maxPieceHeight: maxPieceHeight);
  } finally {
    full.dispose();
  }
}

/// Left, right, top and bottom pixel bounds of [crop] (fractions) in an image [width] by [height].
(int, int, int, int) _cropBounds(ui.Rect? crop, int width, int height) {
  final left = crop == null ? 0 : (crop.left * width).floor();
  final right = crop == null ? width : (crop.right * width).ceil().clamp(left + 1, width);
  final top = crop == null ? 0 : (crop.top * height).floor();
  final bottom = crop == null ? height : (crop.bottom * height).ceil().clamp(top + 1, height);
  return (left, right, top, bottom);
}

/// RGBA rows [rgba] of an image [width] by [height], cut to [crop] and into pieces of at most [maxPieceHeight] rows.
Future<DecodedPage> _slice(Uint8List rgba, int width, int height, {ui.Rect? crop, required int maxPieceHeight}) async {
  final (left, right, top, bottom) = _cropBounds(crop, width, height);
  final rows = bottom - top;
  final cols = right - left;
  final count = (rows / math.max(1, maxPieceHeight)).ceil().clamp(1, 1 << 20);
  final pieces = <ui.Image>[];
  for (var i = 0; i < count; i++) {
    final from = top + (rows * i / count).round();
    final to = top + (rows * (i + 1) / count).round();
    final pieceRows = to - from;
    if (pieceRows <= 0) continue;
    final Uint8List pixels;
    if (cols == width) {
      pixels = Uint8List.sublistView(rgba, from * width * 4, to * width * 4);
    } else {
      pixels = Uint8List(pieceRows * cols * 4);
      for (var y = 0; y < pieceRows; y++) {
        final source = ((from + y) * width + left) * 4;
        pixels.setRange(y * cols * 4, (y + 1) * cols * 4, rgba, source);
      }
    }
    pieces.add(await _fromPixels(pixels, cols, pieceRows));
  }
  return DecodedPage(pieces);
}

Future<ui.Image> _fromPixels(Uint8List pixels, int width, int height) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  final descriptor = ui.ImageDescriptor.raw(buffer, width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888);
  try {
    final codec = await descriptor.instantiateCodec();
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

/// The piece height in pixel rows for a strip page [pageHeight] logical pixels high in a viewport [viewport] high.
int pieceHeightPixels({required double pageHeight, required double viewport, required double devicePixelRatio, required int pixelHeight}) {
  final bands = StripSlicing.slices(pageHeight: pageHeight, viewport: viewport, devicePixelRatio: devicePixelRatio);
  if (bands.length <= 1) return pixelHeight;
  return (pixelHeight / bands.length).ceil();
}

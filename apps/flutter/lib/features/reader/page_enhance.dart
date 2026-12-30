/// "Enhance" for low-resolution scans in the long strip (iOS `PageEnhance`): a page narrower than the screen in
/// pixels is upscaled to the screen's pixel width with Lanczos, then sharpened a little (luminance sharpening, then a
/// light unsharp mask), off the main thread and cached. It works on the image as shown (borders already cropped), and
/// the colour filters are drawn over whatever image is shown, so it composes with both.
///
/// Core Image's `CILanczosScaleTransform`, `CISharpenLuminance` and `CIUnsharpMask` are ported as plain pixel loops:
/// a separable Lanczos-3 resample with clamped edges, sharpening of the luminance against its Gaussian blur, and an
/// unsharp mask of each colour channel. The output is made in bands, so a very tall page never needs it all at once.
library;

import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'page_decoder.dart';

/// The filter chain's settings for one image.
class EnhanceParameters {
  const EnhanceParameters({
    required this.scale,
    required this.sharpness,
    required this.sharpenRadius,
    required this.unsharpRadius,
    required this.unsharpIntensity,
  });

  /// Lanczos scale (aspect ratio 1).
  final double scale;

  /// `CISharpenLuminance`.
  final double sharpness;
  final double sharpenRadius;

  /// `CIUnsharpMask`.
  final double unsharpRadius;
  final double unsharpIntensity;

  @override
  bool operator ==(Object other) =>
      other is EnhanceParameters &&
      other.scale == scale &&
      other.sharpness == sharpness &&
      other.sharpenRadius == sharpenRadius &&
      other.unsharpRadius == unsharpRadius &&
      other.unsharpIntensity == unsharpIntensity;

  @override
  int get hashCode => Object.hash(scale, sharpness, sharpenRadius, unsharpRadius, unsharpIntensity);

  @override
  String toString() => 'EnhanceParameters(scale: $scale, sharpness: $sharpness, unsharp: $unsharpRadius/$unsharpIntensity)';
}

abstract final class PageEnhance {
  /// Images within this many pixels of the screen's width are left alone (rounding).
  static const tolerance = 2.0;

  /// Upscaling stops here; beyond it there is nothing left to recover.
  static const maxScale = 4.0;

  /// The sharpening's range, from barely upscaled to [fullStrengthScale] and more: kept mild, as halos on line art
  /// look worse than softness.
  static const sharpness = (0.2, 0.45);
  static const unsharpIntensity = (0.15, 0.35);
  static const unsharpRadius = (1.0, 2.0);
  static const sharpenRadius = 1.5;
  static const fullStrengthScale = 3.0;

  /// Whether an image [imagePixelWidth] pixels wide shown [displayPixelWidth] pixels wide is enhanced: only when it
  /// is narrower.
  static bool needsEnhance({required int imagePixelWidth, required double displayPixelWidth}) =>
      imagePixelWidth > 0 && displayPixelWidth.isFinite && imagePixelWidth + tolerance < displayPixelWidth;

  /// The chain for an image, or null when it needs none. Sharpening grows with the upscale, as a larger upscale
  /// softens more. Whether it is needed is judged by the page's own width ([sourcePixelWidth]), not a downsampled
  /// image's: a page decoded narrower than the screen is not a low resolution scan.
  static EnhanceParameters? parameters({
    required int imagePixelWidth,
    required double displayPixelWidth,
    int? sourcePixelWidth,
  }) {
    if (imagePixelWidth <= 0 ||
        !needsEnhance(imagePixelWidth: sourcePixelWidth ?? imagePixelWidth, displayPixelWidth: displayPixelWidth)) {
      return null;
    }
    final scale = (displayPixelWidth / imagePixelWidth).clamp(1.0, maxScale);
    final strength = ((scale - 1) / (fullStrengthScale - 1)).clamp(0.0, 1.0);
    double mix((double, double) range) => range.$1 * (1 - strength) + range.$2 * strength;
    return EnhanceParameters(
      scale: scale,
      sharpness: mix(sharpness),
      sharpenRadius: sharpenRadius,
      unsharpRadius: mix(unsharpRadius),
      unsharpIntensity: mix(unsharpIntensity),
    );
  }

  /// The output's size in pixels.
  static (int, int) outputSize({required int width, required int height, required double scale}) =>
      ((width * scale).round(), (height * scale).round());

  /// The image ([rgba], [width] x [height]) upscaled and sharpened, as bands of at most [bandHeight] rows, top to
  /// bottom, each [outputSize] wide.
  static List<Uint8List> render(Uint8List rgba, int width, int height, EnhanceParameters parameters, {int bandHeight = 2048}) {
    final (outWidth, outHeight) = outputSize(width: width, height: height, scale: parameters.scale);
    if (outWidth <= 0 || outHeight <= 0 || width <= 0 || height <= 0) return const [];
    final xTaps = _LanczosTaps(source: width, output: outWidth, scale: parameters.scale);
    final yTaps = _LanczosTaps(source: height, output: outHeight, scale: parameters.scale);
    final sharpenKernel = _gaussian(parameters.sharpenRadius);
    final unsharpKernel = _gaussian(parameters.unsharpRadius);
    // Rows of upscaled image beyond a band that its blurs read.
    final margin = (sharpenKernel.length ~/ 2) + (unsharpKernel.length ~/ 2);
    final bands = <Uint8List>[];
    for (var top = 0; top < outHeight; top += bandHeight) {
      final bottom = math.min(outHeight, top + bandHeight);
      final from = math.max(0, top - margin);
      final to = math.min(outHeight, bottom + margin);
      final rows = to - from;
      // Lanczos: the source rows this stretch reads, sideways first, then down.
      final firstSource = yTaps.first(from);
      final lastSource = yTaps.last(to - 1);
      final wide = Float32List((lastSource - firstSource + 1) * outWidth * 4);
      for (var sy = firstSource; sy <= lastSource; sy++) {
        _resampleRow(rgba, sy * width * 4, xTaps, wide, (sy - firstSource) * outWidth * 4);
      }
      final up = Float32List(rows * outWidth * 4);
      for (var y = from; y < to; y++) {
        final start = yTaps.starts[y];
        final base = y * _LanczosTaps.size;
        final target = (y - from) * outWidth * 4;
        for (var x = 0; x < outWidth * 4; x++) {
          var sum = 0.0;
          for (var k = 0; k < _LanczosTaps.size; k++) {
            final w = yTaps.weights[base + k];
            if (w == 0) continue;
            final sy = (start + k).clamp(0, height - 1) - firstSource;
            sum += wide[sy * outWidth * 4 + x] * w;
          }
          up[target + x] = sum.clamp(0.0, 255.0);
        }
      }
      // CISharpenLuminance: the luminance pushed away from its blur, colour left as it is.
      final luma = Float32List(rows * outWidth);
      for (var i = 0; i < luma.length; i++) {
        luma[i] = 0.2126 * up[i * 4] + 0.7152 * up[i * 4 + 1] + 0.0722 * up[i * 4 + 2];
      }
      final blurredLuma = _blur(luma, outWidth, rows, 1, sharpenKernel);
      for (var i = 0; i < luma.length; i++) {
        final lift = parameters.sharpness * (luma[i] - blurredLuma[i]);
        up[i * 4] = (up[i * 4] + lift).clamp(0.0, 255.0);
        up[i * 4 + 1] = (up[i * 4 + 1] + lift).clamp(0.0, 255.0);
        up[i * 4 + 2] = (up[i * 4 + 2] + lift).clamp(0.0, 255.0);
      }
      // CIUnsharpMask: each channel pushed away from its blur.
      final blurred = _blur(up, outWidth, rows, 4, unsharpKernel);
      final band = Uint8List((bottom - top) * outWidth * 4);
      final skip = (top - from) * outWidth * 4;
      for (var i = 0; i < band.length; i++) {
        final v = up[skip + i];
        final channel = i & 3;
        final out = channel == 3 ? v : v + parameters.unsharpIntensity * (v - blurred[skip + i]);
        band[i] = out.round().clamp(0, 255);
      }
      bands.add(band);
    }
    return bands;
  }

  static void _resampleRow(Uint8List rgba, int rowStart, _LanczosTaps taps, Float32List out, int outStart) {
    final sourceWidth = taps.source;
    for (var x = 0; x < taps.output; x++) {
      final start = taps.starts[x];
      final base = x * _LanczosTaps.size;
      var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
      for (var k = 0; k < _LanczosTaps.size; k++) {
        final w = taps.weights[base + k];
        if (w == 0) continue;
        final p = rowStart + (start + k).clamp(0, sourceWidth - 1) * 4;
        r += rgba[p] * w;
        g += rgba[p + 1] * w;
        b += rgba[p + 2] * w;
        a += rgba[p + 3] * w;
      }
      final o = outStart + x * 4;
      out[o] = r;
      out[o + 1] = g;
      out[o + 2] = b;
      out[o + 3] = a;
    }
  }

  /// A normalised Gaussian of standard deviation [radius] (Core Image's blur radius), three deviations each side.
  static Float32List _gaussian(double radius) {
    final reach = math.max(1, (radius * 3).ceil());
    final kernel = Float32List(reach * 2 + 1);
    var sum = 0.0;
    for (var i = -reach; i <= reach; i++) {
      final w = math.exp(-(i * i) / (2 * radius * radius));
      kernel[i + reach] = w;
      sum += w;
    }
    for (var i = 0; i < kernel.length; i++) {
      kernel[i] /= sum;
    }
    return kernel;
  }

  /// A separable blur of [channels]-channel [pixels] with clamped edges.
  static Float32List _blur(Float32List pixels, int width, int height, int channels, Float32List kernel) {
    final reach = kernel.length ~/ 2;
    final across = Float32List(pixels.length);
    for (var y = 0; y < height; y++) {
      final row = y * width * channels;
      for (var x = 0; x < width; x++) {
        for (var c = 0; c < channels; c++) {
          var sum = 0.0;
          for (var k = -reach; k <= reach; k++) {
            sum += pixels[row + (x + k).clamp(0, width - 1) * channels + c] * kernel[k + reach];
          }
          across[row + x * channels + c] = sum;
        }
      }
    }
    final out = Float32List(pixels.length);
    final stride = width * channels;
    for (var y = 0; y < height; y++) {
      for (var i = 0; i < stride; i++) {
        var sum = 0.0;
        for (var k = -reach; k <= reach; k++) {
          sum += across[(y + k).clamp(0, height - 1) * stride + i] * kernel[k + reach];
        }
        out[y * stride + i] = sum;
      }
    }
    return out;
  }
}

/// For each output pixel along one axis, the six source pixels Lanczos-3 reads (from `starts`) and their weights.
class _LanczosTaps {
  _LanczosTaps({required this.source, required this.output, required double scale})
      : starts = Int32List(output),
        weights = Float32List(output * size) {
    for (var o = 0; o < output; o++) {
      final centre = (o + 0.5) / scale - 0.5;
      final start = centre.floor() - 2;
      starts[o] = start;
      var sum = 0.0;
      for (var k = 0; k < size; k++) {
        final w = _lanczos(centre - (start + k));
        weights[o * size + k] = w;
        sum += w;
      }
      if (sum != 0) {
        for (var k = 0; k < size; k++) {
          weights[o * size + k] /= sum;
        }
      }
    }
  }

  static const size = 6;
  final int source;
  final int output;
  final Int32List starts;
  final Float32List weights;

  int first(int o) => starts[o].clamp(0, source - 1);
  int last(int o) => (starts[o] + size - 1).clamp(0, source - 1);

  static double _lanczos(double x) {
    if (x == 0) return 1;
    if (x.abs() >= 3) return 0;
    final px = math.pi * x;
    return 3 * math.sin(px) * math.sin(px / 3) / (px * px);
  }
}

/// Enhanced pages, by page, crop and target width (iOS `PageEnhanceCache`): bounded by [megabytes]; each hit hands
/// out clones, so the cache and the page shown dispose their own.
class PageEnhanceCache {
  PageEnhanceCache({this.megabytes = 160});

  static final shared = PageEnhanceCache();

  final int megabytes;
  final _entries = <String, DecodedPage>{};
  int _bytes = 0;

  DecodedPage? lookup(String key) {
    final hit = _entries.remove(key);
    if (hit == null) return null;
    _entries[key] = hit;
    return DecodedPage([for (final piece in hit.pieces) piece.clone()]);
  }

  void store(String key, DecodedPage page) {
    final old = _entries.remove(key);
    if (old != null) {
      _bytes -= _cost(old);
      old.dispose();
    }
    final copy = DecodedPage([for (final piece in page.pieces) piece.clone()]);
    _entries[key] = copy;
    _bytes += _cost(copy);
    while (_bytes > megabytes * 1024 * 1024 && _entries.length > 1) {
      final oldest = _entries.keys.first;
      final evicted = _entries.remove(oldest)!;
      _bytes -= _cost(evicted);
      evicted.dispose();
    }
  }

  static int _cost(DecodedPage page) => page.pieces.fold(0, (sum, p) => sum + p.width * p.height * 4);
}

/// Decodes [bytes] at their own size, cuts [crop] (fractions of the page) and enhances the result for a strip
/// [displayPixelWidth] pixels wide, in pieces of at most [maxPieceHeight] rows; null when the page needs no enhance.
Future<DecodedPage?> decodeEnhanced(
  Uint8List bytes, {
  required double displayPixelWidth,
  required int maxPieceHeight,
  ui.Rect? crop,
}) async {
  // Through [decodeRgba], so a page taller than the GPU's largest texture is not squashed by the engine.
  final full = await decodeRgba(bytes, straight: true);
  if (full == null) return null;
  final Uint8List rgba;
  final int width, height;
  final left = crop == null ? 0 : (crop.left * full.width).floor();
  final right = crop == null ? full.width : (crop.right * full.width).ceil().clamp(left + 1, full.width);
  final top = crop == null ? 0 : (crop.top * full.height).floor();
  final bottom = crop == null ? full.height : (crop.bottom * full.height).ceil().clamp(top + 1, full.height);
  width = right - left;
  height = bottom - top;
  final parameters = PageEnhance.parameters(imagePixelWidth: width, displayPixelWidth: displayPixelWidth);
  if (parameters == null) return null;
  final all = full.bytes;
  if (width == full.width && height == full.height) {
    rgba = all;
  } else {
    rgba = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      final source = ((top + y) * full.width + left) * 4;
      rgba.setRange(y * width * 4, (y + 1) * width * 4, all, source);
    }
  }
  final (outWidth, outHeight) = PageEnhance.outputSize(width: width, height: height, scale: parameters.scale);
  // Bands of at most 1024 rows keep the working buffers small on very tall pages.
  final band = maxPieceHeight.clamp(1, 1024);
  final bands = await runHeavyDecode(() => Isolate.run(() => PageEnhance.render(rgba, width, height, parameters, bandHeight: band)));
  if (bands.isEmpty) return null;
  final pieces = <ui.Image>[];
  var row = 0;
  for (final pixels in bands) {
    final rows = math.min(band, outHeight - row);
    pieces.add(await _straightPixels(pixels, outWidth, rows));
    row += rows;
  }
  return DecodedPage(pieces);
}

Future<ui.Image> _straightPixels(Uint8List pixels, int width, int height) async {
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

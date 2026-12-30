/// An animated card edit's GIF as a timeline, and the card's picture geometry (the iPhone app's `CardFrameAnimation`,
/// `CardGeometry.editRect` / `coverFit`, `CardSpec.isCardShaped`, `CardLegacyBackdrop` and `CardTilt.tilt(drag:)`).
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// Browsers' rule: a frame delay under 20 ms reads as 100 ms.
double cardFrameDelay(double seconds) => seconds < 0.02 ? 0.1 : seconds;

/// How long each frame of a GIF shows, in seconds, and which frame shows `time` seconds into the loop.
class CardFrameTimeline {
  CardFrameTimeline(Iterable<double> delays) : delays = [for (final d in delays) cardFrameDelay(d)] {
    duration = this.delays.fold(0.0, (a, b) => a + b);
  }

  final List<double> delays;
  late final double duration;

  int get count => delays.length;

  int indexAt(double time) {
    if (count <= 1 || duration <= 0) return 0;
    var rest = time % duration;
    if (rest < 0) rest += duration;
    for (var i = 0; i < count; i++) {
      if (rest < delays[i]) return i;
      rest -= delays[i];
    }
    return count - 1;
  }
}

/// The card's 5:7 shape.
const cardShapeAspect = 5 / 7;

/// Whether an image already has the card's 5:7 shape (within half a percent).
bool cardIsCardShaped(Size image) {
  if (image.width <= 0 || image.height <= 0) return false;
  return (image.width / image.height - cardShapeAspect).abs() / cardShapeAspect < 0.005;
}

/// Legacy AI cards that aren't 5:7 are aspect-fitted and centred over a blurred, darkened copy of themselves; a 5:7
/// image needs no backdrop.
bool cardNeedsBackdrop(Size image) => image.width > 0 && image.height > 0 && !cardIsCardShaped(image);

/// The copy is shrunk to this width before blurring, the blur radius in that space, and the black laid over it.
const cardBackdropWorkWidth = 96.0;
const cardBackdropBlur = 6.0;
const cardBackdropDarkening = 0.45;

/// Where to draw [image] to fit inside [canvas], centred, keeping its aspect ratio (`CardSpec.fitRect`).
Rect cardFitRect(Size image, Size canvas) {
  if (image.width <= 0 || image.height <= 0) return Offset.zero & canvas;
  final scale = math.min(canvas.width / image.width, canvas.height / image.height);
  final size = Size(image.width * scale, image.height * scale);
  return Rect.fromLTWH((canvas.width - size.width) / 2, (canvas.height - size.height) / 2, size.width, size.height);
}

/// Where to draw [image] so it covers [rect], centred, keeping its aspect ratio (`CardGeometry.coverFit`).
Rect cardCoverRect(Size image, Rect rect) {
  if (image.width <= 0 || image.height <= 0) return rect;
  final scale = math.max(rect.width / image.width, rect.height / image.height);
  final size = Size(image.width * scale, image.height * scale);
  return Rect.fromCenter(center: rect.center, width: size.width, height: size.height);
}

/// A drag's tilt: the finger's travel over half the card's width or height, each clamped to -1..1.
Offset cardTiltFromDrag(Offset drag, Size size) {
  if (size.width <= 0 || size.height <= 0) return Offset.zero;
  return Offset(
    (drag.dx / (size.width / 2)).clamp(-1.0, 1.0),
    (drag.dy / (size.height / 2)).clamp(-1.0, 1.0),
  );
}

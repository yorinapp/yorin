/// An AI card edit's picture as the whole card: a GIF plays frame by frame (a still shows frame 0 and Reduce Motion
/// holds it), placed aspect-fit over the backdrop a non-5:7 image gets (the iPhone app's `CardFrameAnimationView`,
/// `CardLegacyBackdrop`).
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/scheduler.dart';

import '../core/card_frame_animation.dart';

/// The decoded frames of a card edit's image (one for a still) with how long each shows. A class so views can compare
/// it by identity; [dispose] frees the pictures.
class CardFrameAnimation {
  CardFrameAnimation(this.frames, Iterable<double> delays) : timeline = CardFrameTimeline(delays);

  final List<ui.Image> frames;
  final CardFrameTimeline timeline;

  ui.Size get size => ui.Size(frames.first.width.toDouble(), frames.first.height.toDouble());

  bool get animated => frames.length > 1 && timeline.duration > 0;

  ui.Image frameAt(double seconds) => frames[timeline.indexAt(seconds)];

  void dispose() {
    for (final f in frames) {
      f.dispose();
    }
  }

  /// The frames and delays of [bytes] (a GIF or a still image); null when it isn't a decodable image. [firstFrameOnly]
  /// stops after frame 0 (what a grid thumbnail needs).
  static Future<CardFrameAnimation?> decode(Uint8List bytes, {bool firstFrameOnly = false}) async {
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frames = <ui.Image>[];
      final delays = <double>[];
      for (var i = 0; i < (firstFrameOnly ? 1 : codec.frameCount); i++) {
        final info = await codec.getNextFrame();
        frames.add(info.image);
        delays.add(info.duration.inMilliseconds / 1000);
      }
      return frames.isEmpty ? null : CardFrameAnimation(frames, delays);
    } on Object {
      return null;
    } finally {
      codec?.dispose();
    }
  }
}

/// Frame 0 of an edit by its bytes (the same instance the image provider hands out), so a card drawn in a grid, the
/// pager and the viewer decodes once. Every frame is decoded only by the carousel's loader, which keeps a few.
final _decoded = Expando<Future<CardFrameAnimation?>>('cardEditFrames');

Future<CardFrameAnimation?> decodedCardEdit(Uint8List bytes) =>
    _decoded[bytes] ??= CardFrameAnimation.decode(bytes, firstFrameOnly: true);

class CardEditFrame extends StatefulWidget {
  const CardEditFrame({super.key, required this.bytes, this.animation, this.animated = false});

  final Uint8List bytes;

  /// Frames the caller already decoded (the carousel's loader); otherwise frame 0 is decoded here.
  final CardFrameAnimation? animation;

  /// Plays a GIF; off draws its first frame. Reduce Motion holds frame 0 either way.
  final bool animated;

  @override
  State<CardEditFrame> createState() => _CardEditFrameState();
}

class _CardEditFrameState extends State<CardEditFrame> with SingleTickerProviderStateMixin {
  CardFrameAnimation? _own;
  late final Ticker _ticker = createTicker((d) => _time.value = d.inMicroseconds / 1e6);
  final _time = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(CardEditFrame old) {
    super.didUpdateWidget(old);
    if (old.bytes != widget.bytes) {
      _own = null;
      _decode();
    }
  }

  Future<void> _decode() async {
    final bytes = widget.bytes;
    final a = await decodedCardEdit(bytes);
    if (mounted && bytes == widget.bytes) setState(() => _own = a);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = widget.animation ?? _own;
    if (animation == null) return const ColoredBox(color: Color(0xFF000000));
    final playing = widget.animated && animation.animated && !MediaQuery.disableAnimationsOf(context);
    if (playing && !_ticker.isActive) _ticker.start();
    if (!playing && _ticker.isActive) _ticker.stop();
    final size = animation.size;
    return Stack(fit: StackFit.expand, children: [
      if (cardNeedsBackdrop(size)) _Backdrop(image: animation.frames.first),
      CustomPaint(painter: _FramePainter(animation, playing ? _time : null)),
    ]);
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.animation, this.time) : super(repaint: time);

  final CardFrameAnimation animation;
  final ValueNotifier<double>? time;

  @override
  void paint(Canvas canvas, Size size) {
    final image = animation.frameAt(time?.value ?? 0);
    final rect = cardFitRect(animation.size, size);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.animation != animation || old.time != time;
}

/// A blurred, darkened copy of the image covering the whole card.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.image});

  final ui.Image image;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final size = box.biggest;
    final cover = cardCoverRect(Size(image.width.toDouble(), image.height.toDouble()), Offset.zero & size);
    // The native copy is blurred at 96 px wide; the same blur in the card's pixels.
    final sigma = cardBackdropBlur * cover.width / cardBackdropWorkWidth;
    return ClipRect(
      child: Stack(fit: StackFit.expand, children: [
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
          child: CustomPaint(painter: _CoverPainter(image, cover)),
        ),
        const ColoredBox(color: Color(0x73000000)),
      ]),
    );
  });
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.image, this.rect);

  final ui.Image image;
  final Rect rect;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    rect,
    Paint()..filterQuality = FilterQuality.low,
  );

  @override
  bool shouldRepaint(_CoverPainter old) => old.image != image || old.rect != rect;
}

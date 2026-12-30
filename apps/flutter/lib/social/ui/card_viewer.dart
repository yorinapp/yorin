/// The card full screen as a 3D object: drag to turn it (it coasts on and settles back upright), double-tap or Flip to
/// turn it over, pinch to zoom, over a dark backdrop tinted with the rank's colour (iOS `Cards/CardViewer3D.swift`,
/// `CardViewerController.swift`, `CardViewerScene.swift`). The pose and physics are `CardSpin`; the card is drawn with a
/// perspective `Matrix4` over the live front, back and shine.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix3, Matrix4, Quaternion, Vector3;

import '../../design/haptics.dart';
import '../../features/reader/reader_platform.dart' show readerPlatformProvider;
import '../../l10n/l10n.dart';
import '../core/card_spin.dart';
import '../core/cards.dart';
import 'card_back_painter.dart';
import 'card_shine.dart';
import 'cards_ui.dart' show CardFace, cardAspect, gradeColor;

/// Opens the viewer over the app, on the face [side].
Future<CardSide?> showCardViewer(BuildContext context, YorinCard card, {CardSide side = CardSide.front, String? owner}) =>
    Navigator.of(context, rootNavigator: true).push<CardSide>(
      PageRouteBuilder<CardSide>(
        opaque: false,
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, _, _) => CardViewer3D(card: card, side: side),
        transitionsBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
      ),
    );

/// The matrix that turns the card: [q] is in screen axes with y up, Flutter's y points down, so each axis flips.
Matrix4 cardRotationMatrix(Quaternion q) {
  final r = q.asRotationMatrix();
  // F * R * F with F = diag(1, -1, 1): the entries mixing y with another axis change sign.
  Matrix3 flipped = Matrix3.copy(r);
  for (final (row, col) in const [(0, 1), (1, 0), (1, 2), (2, 1)]) {
    flipped.setEntry(row, col, -r.entry(row, col));
  }
  final m = Matrix4.identity()..setRotation(flipped);
  return m;
}

class CardViewer3D extends ConsumerStatefulWidget {
  const CardViewer3D({super.key, required this.card, this.side = CardSide.front, this.owner = ''});
  final YorinCard card;
  final CardSide side;
  final String owner;

  @override
  ConsumerState<CardViewer3D> createState() => _CardViewer3DState();
}

class _CardViewer3DState extends ConsumerState<CardViewer3D> with SingleTickerProviderStateMixin {
  late final CardSpin _spin = CardSpin(side: widget.side);
  final _zoom = CardZoom();
  late final Ticker _ticker;
  final _stage = GlobalKey();
  final _repaint = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  double _now = 0;
  double _cardWidth = 280;
  String? _notice;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _noticeTimer?.cancel();
    _repaint.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _now = elapsed.inMicroseconds / 1e6;
    for (final event in _spin.step(dt, _now)) {
      switch (event) {
        case CrossedEdge():
          Haptics.play(HapticEvent.selection);
        case Snapped():
          Haptics.play(HapticEvent.toggle);
      }
    }
    _zoom.step(dt);
    // The shine's time runs on, so the glare breathes: repaint every frame (Reduce Motion paints it still).
    _repaint.value++;
  }

  bool get _reduceMotion => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// The card's tilt for the shine: where its normal points, from the face toward the viewer.
  Offset _tilt() {
    final n = _spin.orientation.rotated(Vector3(0, 0, _spin.facing == CardSide.front ? 1 : -1));
    return Offset((n.x * 1.5).clamp(-1, 1).toDouble(), (-n.y * 1.5).clamp(-1, 1).toDouble());
  }

  void _showNotice(String text) {
    setState(() => _notice = text);
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  Future<void> _save() async {
    final boundary = _stage.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final l10n = context.l10n;
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return;
    final error = await ref.read(readerPlatformProvider).savePage(Uint8List.view(data.buffer));
    if (!mounted) return;
    _showNotice(error == null ? l10n.socialCardSaved : l10n.socialCardSaveFailed(error));
  }

  void _close() => Navigator.of(context).pop(_spin.facing);

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final l10n = context.l10n;
    final rank = gradeColor(card.grade);
    _spin.reduceMotion = _reduceMotion;
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFF000000),
      child: Stack(fit: StackFit.expand, children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.1),
              radius: 1.1,
              colors: [rank.withValues(alpha: 0.42), rank.withValues(alpha: 0.12), const Color(0x00000000)],
              stops: const [0, 0.5, 1],
            ),
          ),
        ),
        Positioned.fill(
          child: Semantics(
            label: l10n.socialCardViewerLabel(card.cardName, card.grade.label(l10n), _spin.facing.name),
            hint: l10n.socialCardViewerFlipHint,
            customSemanticsActions: {
              CustomSemanticsAction(label: l10n.socialCardFlip): _spin.flip,
              CustomSemanticsAction(label: l10n.socialCardViewerClose): _close,
            },
            child: LayoutBuilder(builder: (context, box) {
              _cardWidth = CardViewerLayout.cardPoints(box.maxWidth, box.maxHeight);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: _spin.flip,
                onScaleStart: (_) => _spin.beginDrag(),
                onScaleUpdate: (d) {
                  if (d.pointerCount > 1) {
                    _zoom.pinch(d.scale);
                  } else {
                    for (final event in _spin.drag(d.focalPointDelta.dx, d.focalPointDelta.dy, CardSpin.radiansPerPoint(_cardWidth))) {
                      if (event is CrossedEdge) Haptics.play(HapticEvent.selection);
                    }
                  }
                },
                onScaleEnd: (d) {
                  _zoom.endPinch();
                  final v = d.velocity.pixelsPerSecond;
                  _spin.release(v.dx, v.dy, CardSpin.radiansPerPoint(_cardWidth), _now);
                },
                child: RepaintBoundary(
                  key: _stage,
                  child: ColoredBox(
                    color: const Color(0xFF0A0A0A),
                    child: Center(child: _card(box.biggest)),
                  ),
                ),
              );
            }),
          ),
        ),
        SafeArea(child: _chrome(context, rank)),
      ]),
    );
  }

  Widget _card(Size view) {
    final width = _cardWidth;
    final height = width / cardAspect;
    final distance = CardViewerLayout.cameraDistance(view.width / view.height) * width;
    return AnimatedBuilder(
      animation: _repaint,
      builder: (context, _) {
        final matrix = Matrix4.identity()
          ..setEntry(3, 2, -1 / distance)
          ..scaleByDouble(_zoom.scale, _zoom.scale, _zoom.scale, 1)
          ..multiply(cardRotationMatrix(_spin.orientation));
        final front = _spin.facing == CardSide.front;
        final tilt = _tilt();
        final time = _reduceMotion ? null : _now;
        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: SizedBox(
            width: width,
            height: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(width * 0.05),
                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 12))],
              ),
              // The face turned away is drawn mirrored behind the card's own turn, so it reads right when it faces us.
              child: front
                  ? Stack(fit: StackFit.expand, children: [
                      CardFace(card: widget.card, width: width),
                      CardShineLayer(grade: widget.card.grade, tilt: tilt, time: time, radiusFraction: 0.05),
                    ])
                  : Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationY(math.pi),
                      child: Stack(fit: StackFit.expand, children: [
                        CardBackView(content: CardBackContent.of(widget.card)),
                        CardShineLayer(grade: widget.card.grade, tilt: Offset(-tilt.dx, tilt.dy), time: time),
                      ]),
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _chrome(BuildContext context, Color rank) {
    final l10n = context.l10n;
    final card = widget.card;
    const white = Color(0xFFFFFFFF);
    Widget pill(String label, IconData icon, VoidCallback onTap) => CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          minimumSize: Size.zero,
          color: const Color(0x33FFFFFF),
          borderRadius: BorderRadius.circular(10),
          onPressed: onTap,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: white),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: white)),
          ]),
        );
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(card.cardName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: white)),
              Text('${card.grade.label(l10n)} · ${card.serialText(l10n)}',
                  style: TextStyle(fontSize: 12, color: rank, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
          Semantics(
            label: l10n.socialCardViewerClose,
            button: true,
            child: GestureDetector(
              onTap: _close,
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x33FFFFFF)),
                child: const Icon(CupertinoIcons.xmark, size: 16, color: white),
              ),
            ),
          ),
        ]),
      ),
      const Spacer(),
      if (_notice != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(_notice!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: white)),
        ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        pill(l10n.socialCardFlip, CupertinoIcons.arrow_2_circlepath, _spin.flip),
        const SizedBox(width: 10),
        pill(l10n.socialCardSaveImage, CupertinoIcons.arrow_down_to_line, _save),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: ExcludeSemantics(
          child: Text(l10n.socialCardViewerHint, style: const TextStyle(fontSize: 11, color: Color(0x80FFFFFF))),
        ),
      ),
    ]);
  }
}

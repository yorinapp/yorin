import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/physics.dart';

import '../../domain/manga.dart' show ReaderPage;
import 'page_loader.dart';
import 'reader_items.dart';
import 'reader_page_image.dart';
import 'reader_settings.dart';
import 'viewer_handle.dart';
import 'zoom_math.dart';

/// The long strip (iOS `WebtoonViewer`): pages one under the other at full width, each slot sized from its file
/// header, optional gaps between pages and side padding, pinch zoom of the whole strip (which keeps scrolling while
/// zoomed), and every chapter loaded one after another with a slim transition card between them. The page shown is
/// the one under the line a third of the way down the screen.
///
/// The strip keeps the reading position when a page above the screen turns out to be a different height than its
/// placeholder: it re-measures the slots and scrolls by the difference. Flings are capped at 2.5 screens and stop at
/// a transition whose next chapter is not in the strip yet (iOS `StripScrolling.flingTarget`).
class WebtoonViewer extends StatefulWidget {
  const WebtoonViewer({
    super.key,
    required this.items,
    required this.loader,
    required this.controller,
    required this.position,
    required this.onShown,
    required this.transition,
    this.stopsFling,
    this.display = const ReaderDisplay(),
    this.gap = 0,
    this.sidePaddingPercent = 0.0,
    this.enhance = false,
    this.doubleTapDuration = const Duration(milliseconds: 500),
    this.handle,
    this.fit = StripFit.none,
    this.allowZoomOut = false,
  });

  final List<ReaderItem> items;
  final PageLoader loader;
  final ScrollController controller;

  /// The item to show; when it changes from outside (the slider, a new chapter), the strip jumps to it.
  final int position;
  final ValueChanged<int> onShown;

  /// A chapter's transition card, [transitionExtent] high.
  final Widget Function(BuildContext context, TransitionItem item) transition;

  /// Whether a fling stops at this transition (its next chapter is not in the strip yet).
  final bool Function(TransitionItem item)? stopsFling;
  final ReaderDisplay display;

  /// Logical pixels between items.
  final double gap;

  /// Side padding in percent of the width, on each side.
  /// Percent of the width kept free on each side.
  final double sidePaddingPercent;
  final bool enhance;
  final Duration doubleTapDuration;
  final ReaderViewerController? handle;

  /// What wide pages get (turned, or split in two): Android's long strip options.
  final StripFit fit;

  /// Android's long strip pinches out to half its fitted size unless "Disable zoom out" is on.
  final bool allowZoomOut;

  /// The smallest the strip zooms out to when [allowZoomOut].
  static const zoomOutMin = 0.5;

  /// Where on screen the current page is read, as a fraction of the viewport from the top: J2K and iOS
  /// (`StripScrolling.currentIndex`) read the page crossing a line a third of the way down.
  static const readLine = 1 / 3;

  /// iOS `StripTransitionCard.height`.
  static const transitionExtent = 176.0;

  /// J2K's tap scroll: three quarters of the screen (iOS `StripScrolling.tapFraction`).
  static const tapFraction = 0.75;

  /// The longest a fling may travel, in screen heights (iOS `StripScrolling.maxFlingScreens`).
  static const maxFlingScreens = 2.5;

  /// The top of each item in the strip and, last, the strip's length, for a page [width] wide and [gap] after each
  /// item. Slots whose page size is not known yet are [placeholder] high (the viewport, as iOS).
  static List<double> offsets(
    List<ReaderItem> items,
    PageLoader loader,
    double width, {
    double gap = 0,
    bool crop = false,
    double placeholder = 0,
    StripFit fit = StripFit.none,
  }) {
    final result = <double>[0];
    for (final item in items) {
      final height = switch (item) {
        PageItem(:final page) =>
          ReaderPageImage.slotHeight(loader, page, width: width, placeholder: placeholder, crop: crop, fit: fit),
        TransitionItem() => transitionExtent,
      };
      result.add(result.last + height + gap);
    }
    return result;
  }

  /// The item at strip position [y].
  static int itemAt(List<double> offsets, double y) {
    for (var i = 0; i < offsets.length - 1; i++) {
      if (y < offsets[i + 1]) return i;
    }
    return offsets.length - 2;
  }

  /// iOS `StripScrolling.tapTarget`: [fraction] of the viewport forward or back, kept inside the content; zoomed in,
  /// the screen shows `1 / zoom` of the viewport and the tap scrolls by that much less.
  static double tapTarget({
    required double offset,
    required double viewport,
    required double maxOffset,
    required bool forward,
    double zoom = 1,
  }) {
    final distance = viewport * tapFraction / (zoom < 1 ? 1 : zoom);
    return (offset + (forward ? distance : -distance)).clamp(0.0, maxOffset < 0 ? 0.0 : maxOffset);
  }

  /// iOS `StripScrolling.flingTarget`: where a fling from [offset] that would end at [proposed] stops instead: no
  /// more than [maxFlingScreens] away, and never carried through a chapter transition still loading. [transitions]
  /// are those transitions' spans (top, bottom).
  static double flingTarget({
    required double offset,
    required double proposed,
    required double viewport,
    required List<(double, double)> transitions,
  }) {
    final limit = viewport * maxFlingScreens;
    var target = proposed.clamp(offset - limit, offset + limit);
    if (target > offset) {
      final sorted = [...transitions]..sort((a, b) => a.$1.compareTo(b.$1));
      for (final span in sorted) {
        if (span.$2 <= offset + 1) continue;
        final stop = span.$1 > offset + viewport ? span.$1 - viewport : span.$2;
        target = target < (stop > offset ? stop : offset) ? target : (stop > offset ? stop : offset);
        break;
      }
    } else if (target < offset) {
      final sorted = [...transitions]..sort((a, b) => b.$2.compareTo(a.$2));
      for (final span in sorted) {
        if (span.$1 >= offset - 1) continue;
        final stop = span.$2 <= offset ? span.$2 : span.$1 - viewport;
        final bound = stop < offset ? stop : offset;
        target = target > bound ? target : bound;
        break;
      }
    }
    return target;
  }

  @override
  State<WebtoonViewer> createState() => _WebtoonViewerState();
}

class _WebtoonViewerState extends State<WebtoonViewer> with SingleTickerProviderStateMixin implements ReaderViewerHandle {
  final _transform = TransformationController();
  late final _zoomAnimation = AnimationController(vsync: this);
  Animation<Matrix4>? _zoomTween;
  int _reported = -1;
  double _width = 0;
  double _viewport = 0;
  double _viewportWidth = 0;
  bool _positioned = false;

  /// The item at the read line and how far the scroll is past its top, as of the last scroll: what to restore when
  /// slots change height.
  int _anchor = 0;
  double _anchorDelta = 0;
  bool _jumping = false;

  /// Zoomed in, a one-finger vertical drag scrolls the strip through its own scroll position (so it keeps its
  /// momentum, bounce and fling limits), at the finger's speed in strip points (iOS `StripZoomView`).
  Drag? _stripDrag;

  /// Drags and flings of the strip, so a tap that stops one does nothing else.
  final _stops = ScrollStopTracker();

  List<double> _offsets() => WebtoonViewer.offsets(
        widget.items,
        widget.loader,
        _width,
        gap: widget.gap,
        crop: widget.display.cropBorders,
        placeholder: _viewport,
        fit: widget.fit,
      );

  double get _scale => _transform.value.getMaxScaleOnAxis();

  @override
  void initState() {
    super.initState();
    _reported = widget.position;
    _anchor = widget.position;
    widget.handle?.handle = this;
    widget.loader.sizeVersion.addListener(_sizesChanged);
    _transform.addListener(() => setState(() {}));
    _zoomAnimation.addListener(() {
      final tween = _zoomTween;
      if (tween != null) _transform.value = tween.value;
    });
  }

  @override
  void didUpdateWidget(WebtoonViewer old) {
    super.didUpdateWidget(old);
    if (old.handle != widget.handle) widget.handle?.handle = this;
    if (old.loader != widget.loader) {
      old.loader.sizeVersion.removeListener(_sizesChanged);
      widget.loader.sizeVersion.addListener(_sizesChanged);
    }
    // An item chosen from outside (the slider): scroll the strip to it.
    if (widget.position != _reported) {
      _reported = widget.position;
      _anchor = widget.position;
      _anchorDelta = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(widget.position));
    }
    if (old.gap != widget.gap || old.sidePaddingPercent != widget.sidePaddingPercent || old.fit != widget.fit) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _restoreAnchor());
    }
  }

  @override
  void dispose() {
    widget.loader.sizeVersion.removeListener(_sizesChanged);
    if (widget.handle?.handle == this) widget.handle?.handle = null;
    _stripDrag?.cancel();
    _transform.dispose();
    _zoomAnimation.dispose();
    super.dispose();
  }

  void _jumpTo(int item) {
    final controller = widget.controller;
    if (!mounted || !controller.hasClients || _width == 0 || widget.items.isEmpty) return;
    final offsets = _offsets();
    _jumping = true;
    controller.jumpTo(offsets[item.clamp(0, widget.items.length - 1)].clamp(0, controller.position.maxScrollExtent));
    _jumping = false;
  }

  /// The slots changed height: put the same part of the same item back under the read line.
  void _sizesChanged() {
    if (!mounted || !_positioned) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreAnchor());
  }

  void _restoreAnchor() {
    final controller = widget.controller;
    if (!mounted || !controller.hasClients || _width == 0 || widget.items.isEmpty) return;
    final offsets = _offsets();
    final item = _anchor.clamp(0, widget.items.length - 1);
    final target = (offsets[item] + _anchorDelta).clamp(0.0, controller.position.maxScrollExtent);
    if ((target - controller.position.pixels).abs() < 0.5) return;
    _jumping = true;
    controller.jumpTo(target);
    _jumping = false;
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    _stops.notice(notification);
    if (_width == 0 || widget.items.isEmpty) return false;
    if (_jumping) return false;
    final metrics = notification.metrics;
    final offsets = _offsets();
    final line = metrics.pixels + metrics.viewportDimension * WebtoonViewer.readLine;
    final item = WebtoonViewer.itemAt(offsets, line.clamp(offsets.first, offsets.last - 0.001));
    _anchor = item;
    _anchorDelta = metrics.pixels - offsets[item];
    if (item != _reported) {
      _reported = item;
      widget.onShown(item);
    }
    return false;
  }

  /// The transitions a fling must not run through, as spans in the strip.
  List<(double, double)> _flingStops() {
    final stops = widget.stopsFling;
    if (stops == null) return const [];
    final offsets = _offsets();
    return [
      for (var i = 0; i < widget.items.length; i++)
        if (widget.items[i] case final TransitionItem t when stops(t)) (offsets[i], offsets[i + 1] - widget.gap),
    ];
  }

  // Viewer handle ---------------------------------------------------------------------------------------------------

  @override
  bool get zoomed => _scale > 1.01;

  @override
  double get stripZoom => _scale;

  @override
  bool get scrolling => _stops.scrolling;

  @override
  bool tryPan({required bool forward}) => false;

  @override
  bool stepPanel({required bool forward}) => false;

  @override
  bool step(int step) {
    final target = _reported + step;
    if (target < 0 || target >= widget.items.length) return false;
    _jumpTo(target);
    return true;
  }

  void _animateZoom(Matrix4 end) {
    _zoomAnimation.stop();
    if (widget.doubleTapDuration == Duration.zero || MediaQuery.disableAnimationsOf(context)) {
      _transform.value = end;
      return;
    }
    _zoomTween = Matrix4Tween(begin: _transform.value, end: end)
        .animate(CurvedAnimation(parent: _zoomAnimation, curve: Curves.easeOut));
    _zoomAnimation
      ..duration = widget.doubleTapDuration
      ..forward(from: 0);
  }

  @override
  void toggleZoom(Offset focal) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    if (zoomed) {
      _animateZoom(Matrix4.identity());
      return;
    }
    final local = box.globalToLocal(focal);
    const scale = ZoomMath.doubleTapScale;
    final dx = (local.dx * (1 - scale)).clamp(_viewportWidth * (1 - scale), 0.0).toDouble();
    final dy = (local.dy * (1 - scale)).clamp(_viewport * (1 - scale), 0.0).toDouble();
    _animateZoom(Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1));
  }

  @override
  bool scrollBy(double fraction) {
    final controller = widget.controller;
    if (!controller.hasClients) return false;
    final position = controller.position;
    final target = WebtoonViewer.tapTarget(
      offset: position.pixels,
      viewport: position.viewportDimension * fraction.abs() / WebtoonViewer.tapFraction,
      maxOffset: position.maxScrollExtent,
      forward: fraction > 0,
      zoom: _scale,
    );
    controller.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    return true;
  }

  @override
  StripView? get stripView {
    final controller = widget.controller;
    if (!controller.hasClients || _width == 0 || widget.items.isEmpty) return null;
    final ty = _transform.value.getTranslation().y;
    final pixels = controller.position.pixels;
    return StripView(
      offsets: _offsets(),
      gap: widget.gap,
      top: pixels + (0 - ty) / _scale,
      bottom: pixels + (_viewport - ty) / _scale,
    );
  }

  @override
  PageItem? pageAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    final controller = widget.controller;
    if (box == null || !box.hasSize || !controller.hasClients || widget.items.isEmpty) return null;
    final local = box.globalToLocal(global);
    final y = controller.position.pixels + (local.dy - _transform.value.getTranslation().y) / _scale;
    final item = widget.items[WebtoonViewer.itemAt(_offsets(), y)];
    return item is PageItem ? item : null;
  }

  /// A one-finger drag of the zoomed strip: the strip scrolls by the finger's movement in strip points, and what runs
  /// past the strip's start or end moves the zoom frame instead (iOS `StripZoomView.innerPanned`, `ZoomMath.handoff`).
  void _zoomedDrag(ScaleUpdateDetails details) {
    final controller = widget.controller;
    if (!zoomed || !controller.hasClients) return;
    if (details.pointerCount != 1) {
      _endStripDrag(null);
      return;
    }
    final dy = details.focalPointDelta.dy;
    if (dy == 0) return;
    final position = controller.position;
    final scale = _scale;
    final m = _transform.value;
    final ty = m.getTranslation().y;
    final moved = ZoomMath.handoff(
      inner: position.pixels - dy / scale,
      innerMin: position.minScrollExtent,
      innerMax: position.maxScrollExtent,
      outer: -ty,
      outerMax: math.max(0, _viewport * scale - _viewport),
      scale: scale,
    );
    if (moved.outer != -ty) _transform.value = m.clone()..setTranslationRaw(m.getTranslation().x, -moved.outer, 0);
    final innerDelta = position.pixels - moved.inner;
    if (innerDelta == 0) return;
    _stripDrag ??= position.drag(DragStartDetails(), () => _stripDrag = null);
    _stripDrag?.update(DragUpdateDetails(globalPosition: details.focalPoint, delta: Offset(0, innerDelta), primaryDelta: innerDelta));
  }

  /// Lets the strip glide on with the finger's speed (in strip points), or stops a drag that became a pinch.
  void _endStripDrag(double? velocity) {
    final drag = _stripDrag;
    _stripDrag = null;
    if (drag == null) return;
    if (velocity == null) {
      drag.cancel();
    } else {
      final inner = velocity / _scale;
      drag.end(DragEndDetails(velocity: Velocity(pixelsPerSecond: Offset(0, inner)), primaryVelocity: inner));
    }
  }

  // Build -----------------------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        _viewport = box.maxHeight;
        _viewportWidth = box.maxWidth;
        final padding = box.maxWidth * widget.sidePaddingPercent.clamp(0.0, 40.0) / 100;
        final width = math.max(1.0, box.maxWidth - 2 * padding);
        if (width != _width) {
          _width = width;
          _positioned = false;
        }
        if (!_positioned) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _positioned = true;
            _jumpTo(widget.position);
          });
        }
        final items = widget.items;
        final list = NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: ListView.builder(
            controller: widget.controller,
            padding: EdgeInsets.zero,
            // A screen above and below is built ahead, so a page's image is decoded before it scrolls in rather than
            // as it appears (the default 250 points is a fraction of a second of a quick scroll).
            scrollCacheExtent: const ScrollCacheExtent.viewport(1),
            // The platform's own scrolling (bouncing on iOS), with the fling limits on top.
            // Zoomed in, the strip's own drags stop: the zoom frame takes them and drives the strip (below).
            physics: zoomed
                ? NeverScrollableScrollPhysics(parent: _StripPhysics(stops: _flingStops, parent: ScrollConfiguration.of(context).getScrollPhysics(context)))
                : _StripPhysics(stops: _flingStops, parent: ScrollConfiguration.of(context).getScrollPhysics(context)),
            itemCount: items.length,
            itemBuilder: (context, index) => switch (items[index]) {
              final TransitionItem t => Padding(
                  padding: EdgeInsets.only(bottom: widget.gap),
                  child: SizedBox(height: WebtoonViewer.transitionExtent, child: widget.transition(context, t)),
                ),
              PageItem(:final page) => Padding(
                  padding: EdgeInsets.fromLTRB(padding, 0, padding, widget.gap),
                  child: ValueListenableBuilder<int>(
                    valueListenable: widget.loader.sizeVersion,
                    builder: (context, _, _) {
                      final size = widget.loader.displaySizeOf(page, crop: widget.display.cropBorders);
                      if (size != null && widget.fit.appliesTo(size)) {
                        return _FittedWidePage(
                          key: ValueKey(widget.loader.keyOf(page)),
                          page: page,
                          loader: widget.loader,
                          fit: widget.fit,
                          crop: widget.display.cropBorders,
                          width: width,
                          height: ReaderPageImage.slotHeight(widget.loader, page,
                              width: width, placeholder: box.maxHeight, crop: widget.display.cropBorders, fit: widget.fit),
                        );
                      }
                      return ReaderPageImage(
                        key: ValueKey(widget.loader.keyOf(page)),
                        page: page,
                        loader: widget.loader,
                        strip: true,
                        crop: widget.display.cropBorders,
                        enhance: widget.enhance,
                        viewportHeight: box.maxHeight,
                      );
                    },
                  ),
                ),
            },
          ),
        );
        // Zoomed in, a drag pans sideways and keeps scrolling the strip up and down (iOS `StripZoomView`). The strip's
        // own drags are off then, so a touch stops its glide here (unzoomed, the strip's hold does that).
        return Listener(
          onPointerDown: (_) {
            final controller = widget.controller;
            if (zoomed && _stripDrag == null && controller.hasClients && controller.position.isScrollingNotifier.value) {
              controller.jumpTo(controller.position.pixels);
            }
          },
          child: InteractiveViewer(
          transformationController: _transform,
          minScale: widget.allowZoomOut ? WebtoonViewer.zoomOutMin : 1,
          maxScale: ZoomMath.stripMaxScale,
          boundaryMargin: widget.allowZoomOut && _scale < 1.01 ? const EdgeInsets.all(double.infinity) : EdgeInsets.zero,
          panEnabled: zoomed,
          panAxis: PanAxis.horizontal,
          onInteractionStart: (_) => _endStripDrag(null),
          onInteractionUpdate: _zoomedDrag,
          onInteractionEnd: (details) => _endStripDrag(details.velocity.pixelsPerSecond.dy),
          child: list,
          ),
        );
      });
}

/// The strip's scrolling with iOS's fling limits.
class _StripPhysics extends ScrollPhysics {
  const _StripPhysics({required this.stops, super.parent});

  final List<(double, double)> Function() stops;

  @override
  _StripPhysics applyTo(ScrollPhysics? ancestor) => _StripPhysics(stops: stops, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    final simulation = super.createBallisticSimulation(position, velocity);
    if (simulation == null || velocity == 0 || position.outOfRange) return simulation;
    final proposed = simulation.x(double.infinity);
    final target = WebtoonViewer.flingTarget(
      offset: position.pixels,
      proposed: proposed,
      viewport: position.viewportDimension,
      transitions: stops(),
    ).clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - proposed).abs() < 1) return simulation;
    if ((target - position.pixels).abs() < 1) return null;
    // Glide to the capped target with the fling's own direction, slowing to a stop.
    final end = velocity.sign * 1.0;
    try {
      return FrictionSimulation.through(position.pixels, target, velocity, end);
    } catch (_) {
      return ScrollSpringSimulation(spring, position.pixels, target, velocity, tolerance: toleranceFor(position));
    }
  }
}

/// A wide page of the long strip turned a quarter or cut in two (Android "Rotate wide pages to fit", "Split wide
/// pages"), [width] by [height] in the strip: the page is fitted as its new shape and drawn inside that box.
class _FittedWidePage extends StatelessWidget {
  const _FittedWidePage({
    super.key,
    required this.page,
    required this.loader,
    required this.fit,
    required this.crop,
    required this.width,
    required this.height,
  });

  final ReaderPage page;
  final PageLoader loader;
  final StripFit fit;
  final bool crop;
  final double width;
  final double height;

  Widget _image() => ReaderPageImage(page: page, loader: loader, crop: crop, fill: true);

  @override
  Widget build(BuildContext context) {
    if (fit.quarterTurns != 0) {
      return SizedBox(
        width: width,
        height: height,
        child: RotatedBox(quarterTurns: fit.quarterTurns, child: SizedBox(width: height, height: width, child: _image())),
      );
    }
    // Two halves, each as wide as the strip: the whole page is twice the strip's width, cut by its left or right edge.
    final half = height / 2;
    Widget part(Alignment side) => SizedBox(
          width: width,
          height: half,
          child: ClipRect(
            child: OverflowBox(
              alignment: side,
              minWidth: width * 2,
              maxWidth: width * 2,
              minHeight: half,
              maxHeight: half,
              child: SizedBox(width: width * 2, height: half, child: _image()),
            ),
          ),
        );
    final upper = fit.splitInvert ? Alignment.centerLeft : Alignment.centerRight;
    final lower = fit.splitInvert ? Alignment.centerRight : Alignment.centerLeft;
    return SizedBox(width: width, height: height, child: Column(children: [part(upper), part(lower)]));
  }
}

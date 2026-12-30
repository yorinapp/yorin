/// A page that pinch-zooms and pans (iOS `ZoomablePage`). The content has a size of its own (the scale type's), may
/// be larger than the screen (fit width, original size), opens at the zoom start position, zooms on double tap, and
/// pans by taps next to the edges ("navigate to pan").
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import 'reader_settings.dart';
import 'zoom_math.dart';

/// The pager a drag that runs past a zoomed (or oversized) page's edge continues into, as a UIKit scroll view
/// nested in `UIPageViewController` hands it on: the page stays at its edge and the pager follows the finger.
abstract interface class PageHandoff {
  void start();

  /// [delta] is the finger's movement along the paging axis, in screen points.
  void update(double delta);

  /// [velocity] is the finger's speed along the paging axis, in points per second.
  void end(double velocity);
}

class ZoomablePage extends StatefulWidget {
  const ZoomablePage({
    super.key,
    required this.child,
    required this.contentSize,
    this.zoomStart = ZoomStart.automatic,
    this.onZoomChanged,
    this.doubleTapDuration = const Duration(milliseconds: 500),
    this.maxScale = ZoomMath.pageMaxScale,
    this.horizontal = true,
    this.panels,
    this.handoff,
    this.doubleTapScale = ZoomMath.doubleTapScale,
  });

  /// The page, laid out at [contentSize].
  final Widget child;
  final Size contentSize;
  final ZoomStart zoomStart;

  /// Called when the page gets zoomed in or back out (or its content exceeds the screen), so the pager stops
  /// turning pages on a swipe while the page pans.
  final ValueChanged<bool>? onZoomChanged;
  final Duration doubleTapDuration;
  final double maxScale;

  /// Whether the viewer pages sideways: a page wider than the screen then holds horizontal swipes.
  final bool horizontal;

  /// Panel by panel reading: finds the page's panels in reading order, in [contentSize] coordinates; null when off.
  final Future<List<Rect>?> Function()? panels;

  /// Where a pan that reaches the page's edge goes on: the pager, which then turns the page.
  final PageHandoff? handoff;

  /// The scale a double tap zooms to.
  final double doubleTapScale;

  @override
  State<ZoomablePage> createState() => ZoomablePageState();
}

class ZoomablePageState extends State<ZoomablePage> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _animation = AnimationController(vsync: this);
  Animation<Matrix4>? _tween;
  Size _viewport = Size.zero;
  bool _panning = false;
  bool _started = false;

  /// Panel by panel: the panels once found, and the one zoomed to (null shows the whole page).
  List<Rect>? _panels;
  int? _panelIndex;
  bool _detecting = false;

  /// A one-finger pan that ran past the page's edge drives the pager until the finger lifts; the page holds still
  /// at [_pinned] meanwhile (and through the fling that would follow), until the next gesture or zoom.
  bool _handing = false;
  Matrix4? _pinned;
  Offset _lastTranslation = Offset.zero;

  bool get zoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  Size get _stage => Size(
        widget.contentSize.width < _viewport.width ? _viewport.width : widget.contentSize.width,
        widget.contentSize.height < _viewport.height ? _viewport.height : widget.contentSize.height,
      );

  /// Whether swipes should pan rather than turn the page: zoomed, or content wider than the screen.
  bool get _holdsSwipes => zoomed || (widget.horizontal ? widget.contentSize.width > _viewport.width + 1 : widget.contentSize.height > _viewport.height + 1);

  @override
  void initState() {
    super.initState();
    _transform.addListener(_pin);
    _transform.addListener(_changed);
    _animation.addListener(() {
      final tween = _tween;
      if (tween != null) _transform.value = tween.value;
    });
  }

  @override
  void didUpdateWidget(ZoomablePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contentSize != widget.contentSize || oldWidget.zoomStart != widget.zoomStart) _started = false;
    if (oldWidget.contentSize != widget.contentSize || (oldWidget.panels == null) != (widget.panels == null)) {
      _panels = null;
      _panelIndex = null;
      _detecting = false;
    }
  }

  /// Finds the page's panels once (iOS `detectPanelsIfNeeded`); until then the page reads as a normal page.
  void _detectPanels() {
    final find = widget.panels;
    if (find == null || _panels != null || _detecting) return;
    _detecting = true;
    find().then((found) {
      if (mounted && widget.panels != null) _panels = found;
    }, onError: (Object _) {}).whenComplete(() => _detecting = false);
  }

  /// Zooms to the next (or previous) panel (iOS `stepPanel`); false when the page should turn instead: panels not
  /// found yet, a page without panels, or past its last (or back before the whole page).
  bool stepPanel({required bool forward}) {
    if (widget.panels == null) return false;
    final rects = _panels;
    if (rects == null || rects.length <= 1) return false;
    final index = _panelIndex;
    int? next;
    if (index == null) {
      if (!forward) return false;
      next = 0;
    } else if (forward) {
      if (index + 1 >= rects.length) return false;
      next = index + 1;
    } else {
      next = index > 0 ? index - 1 : null;
    }
    _panelIndex = next;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 600);
    if (next == null) {
      final offset = ZoomMath.startOffset(content: widget.contentSize, viewport: _viewport, start: widget.zoomStart);
      _animateTo(Matrix4.translationValues(-(offset.dx > 0 ? offset.dx : 0.0), 0, 0), duration: duration);
    } else {
      _animateTo(_panelMatrix(rects[next]), duration: duration);
    }
    return true;
  }

  /// Zooms so [panel] (content coordinates) fills the screen as far as it can, centred.
  Matrix4 _panelMatrix(Rect panel) {
    final stage = _stage;
    final inStage = panel.shift(Offset((stage.width - widget.contentSize.width) / 2, (stage.height - widget.contentSize.height) / 2));
    final fit = (_viewport.width / inStage.width) < (_viewport.height / inStage.height)
        ? _viewport.width / inStage.width
        : _viewport.height / inStage.height;
    final scale = fit.clamp(1.0, widget.maxScale);
    final dx = (_viewport.width / 2 - inStage.center.dx * scale).clamp(_viewport.width - stage.width * scale, 0.0);
    final dy = (_viewport.height / 2 - inStage.center.dy * scale).clamp(_viewport.height - stage.height * scale, 0.0);
    return Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _pin() {
    final pinned = _pinned;
    if (pinned != null && _transform.value != pinned) _transform.value = pinned.clone();
  }

  Offset get _translation {
    final t = _transform.value.getTranslation();
    return Offset(t.x, t.y);
  }

  void _interactionStarted(ScaleStartDetails details) {
    _pinned = null;
    _handing = false;
    _lastTranslation = _translation;
  }

  /// UIKit's nested scrolling: the part of a one-finger pan the page could not take (it is at its edge) goes to the
  /// pager, and the rest of that drag drives the pager alone.
  void _interactionUpdated(ScaleUpdateDetails details) {
    final handoff = widget.handoff;
    final delta = widget.horizontal ? details.focalPointDelta.dx : details.focalPointDelta.dy;
    if (_handing) {
      handoff?.update(delta);
      return;
    }
    final now = _translation;
    final moved = widget.horizontal ? now.dx - _lastTranslation.dx : now.dy - _lastTranslation.dy;
    _lastTranslation = now;
    if (handoff == null || details.pointerCount != 1 || !_panning) return;
    final rest = ZoomMath.pagerHandoff(delta: delta, moved: moved);
    if (rest == 0) return;
    _handing = true;
    _pinned = _transform.value.clone();
    handoff.start();
    handoff.update(rest);
  }

  void _interactionEnded(ScaleEndDetails details) {
    if (!_handing) return;
    _handing = false;
    final velocity = widget.horizontal ? details.velocity.pixelsPerSecond.dx : details.velocity.pixelsPerSecond.dy;
    widget.handoff?.end(velocity);
  }

  void _changed() {
    final holds = _holdsSwipes;
    if (holds != _panning) {
      _panning = holds;
      widget.onZoomChanged?.call(holds);
      if (mounted) setState(() {});
    }
  }

  /// Opens the page at its zoom start position once the viewport is known.
  void _start() {
    if (_started || _viewport.isEmpty) return;
    _started = true;
    _pinned = null;
    final offset = ZoomMath.startOffset(content: widget.contentSize, viewport: _viewport, start: widget.zoomStart);
    final dx = offset.dx > 0 ? offset.dx : 0.0;
    _transform.value = Matrix4.translationValues(-dx, 0, 0);
    _changed();
  }

  void _animateTo(Matrix4 end, {Duration? duration}) {
    _animation.stop();
    _pinned = null;
    final time = duration ?? widget.doubleTapDuration;
    if (time == Duration.zero) {
      _transform.value = end;
      return;
    }
    _tween = Matrix4Tween(begin: _transform.value, end: end).animate(CurvedAnimation(parent: _animation, curve: Curves.easeOut));
    _animation
      ..duration = time
      ..forward(from: 0);
  }

  /// Zooms to [ZoomMath.doubleTapScale] around [focal] (global), or back to the start view.
  void toggleZoom(Offset focal) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    if (zoomed) {
      final offset = ZoomMath.startOffset(content: widget.contentSize, viewport: _viewport, start: widget.zoomStart);
      _animateTo(Matrix4.translationValues(-(offset.dx > 0 ? offset.dx : 0.0), 0, 0));
      return;
    }
    final local = box.globalToLocal(focal);
    final scale = widget.doubleTapScale;
    // The stage point under the finger, now.
    final current = _transform.toScene(local);
    final rect = ZoomMath.zoomRect(point: current, viewport: _viewport, scale: scale);
    final dx = (-rect.left * scale).clamp(_viewport.width - _stage.width * scale, 0.0).toDouble();
    final dy = (-rect.top * scale).clamp(_viewport.height - _stage.height * scale, 0.0).toDouble();
    _animateTo(Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1));
  }

  /// A page of pan, as J2K's "navigate to pan": one viewport along the reading axis while there is room.
  bool tryPan({required bool forward, bool? horizontalAxis}) {
    final horizontalPan = horizontalAxis ?? widget.horizontal;
    final scale = _transform.value.getMaxScaleOnAxis();
    final m = _transform.value;
    if (horizontalPan) {
      final min = _viewport.width - _stage.width * scale;
      final x = m.getTranslation().x;
      if (min >= -0.5) return false;
      final target = (x + (forward ? -_viewport.width : _viewport.width)).clamp(min, 0.0);
      if ((target - x).abs() < 0.5) return false;
      _animateTo(m.clone()..setTranslationRaw(target, m.getTranslation().y, 0));
      return true;
    }
    final min = _viewport.height - _stage.height * scale;
    final y = m.getTranslation().y;
    if (min >= -0.5) return false;
    final target = (y + (forward ? -_viewport.height : _viewport.height)).clamp(min, 0.0);
    if ((target - y).abs() < 0.5) return false;
    _animateTo(m.clone()..setTranslationRaw(m.getTranslation().x, target, 0));
    return true;
  }

  @override
  void dispose() {
    _transform.dispose();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        _viewport = box.biggest;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _start();
          _detectPanels();
        });
        return InteractiveViewer(
          transformationController: _transform,
          constrained: false,
          minScale: 1,
          maxScale: widget.maxScale,
          panEnabled: _panning,
          onInteractionStart: _interactionStarted,
          onInteractionUpdate: _interactionUpdated,
          onInteractionEnd: _interactionEnded,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: _stage.width,
            height: _stage.height,
            child: Center(child: SizedBox(width: widget.contentSize.width, height: widget.contentSize.height, child: widget.child)),
          ),
        );
      });
}

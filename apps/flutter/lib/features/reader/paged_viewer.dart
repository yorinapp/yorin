import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show Drag;

import 'page_loader.dart';
import 'panel_detection.dart';
import 'reader_items.dart';
import 'reader_page_image.dart';
import 'reader_settings.dart';
import 'reading_mode.dart';
import 'spreads.dart';
import 'viewer_handle.dart';
import 'zoom_math.dart';
import 'zoomable_page.dart';

/// One page or one spread at a time (iOS `PagedViewer`): swiped left to right, right to left, or vertically, with
/// pinch and double tap zoom, the scale types, zoom start, crop borders and double-page spreads. While a page is
/// zoomed (or larger than the screen) swipes pan it instead of turning the page. Every chapter loaded is in it, each
/// followed by its transition page, so swiping past a transition goes straight into the next chapter.
class PagedViewer extends StatefulWidget {
  const PagedViewer({
    super.key,
    required this.items,
    required this.loader,
    required this.mode,
    required this.position,
    required this.onShown,
    required this.transition,
    this.display = const ReaderDisplay(),
    this.settings = const ReaderSettings(),
    this.controller,
    this.panels,
    this.animated = true,
    this.splitWide = false,
    this.splitInvert = false,
    this.rotateQuarterTurns = 0,
    this.landscapeZoom = false,
    this.widthFactor = 1,
  });

  /// The share of the width each page or spread is fitted into, centred (the reader's page width on wide screens).
  final double widthFactor;

  final List<ReaderItem> items;
  final PageLoader loader;
  final ReadingMode mode;

  /// The item to show; when it changes from outside (taps, slider), the viewer moves to it.
  final int position;

  /// The item reached: the last item of the spread shown, so the final spread counts the chapter as read.
  final ValueChanged<int> onShown;

  /// A chapter's transition page.
  final Widget Function(BuildContext context, TransitionItem item) transition;
  final ReaderDisplay display;
  final ReaderSettings settings;
  final ReaderViewerController? controller;

  /// Panel by panel reading: the panels of a page, or null when it is off.
  final PanelFinder? panels;

  /// Off while the page slider is held, so pages follow the finger without sliding.
  final bool animated;

  /// Android's "split wide pages" and its inverted order; "landscape zoom" makes a double tap on a wide page fill
  /// the screen.
  final bool splitWide;
  final bool splitInvert;

  /// Android's "Rotate wide pages to fit": quarter turns (1 or 3) a page wider than tall is turned by, 0 for none.
  final int rotateQuarterTurns;
  final bool landscapeZoom;

  @override
  State<PagedViewer> createState() => _PagedViewerState();
}

class _PagedViewerState extends State<PagedViewer> implements ReaderViewerHandle, PageHandoff {
  late PageController _controller;
  var _spreads = <ReaderSpread>[];
  final _keys = <int, GlobalKey<ZoomablePageState>>{};

  /// Whether each spread pans rather than turns on a swipe (zoomed, or larger than the screen), and whether the
  /// pager stops taking swipes for the spread on screen. It changes only while the pager is still, so a swipe in
  /// progress keeps its scroll position.
  final _holds = <int, bool>{};
  bool _holding = false;

  /// A drag handed on by a page that reached its edge, driving the pager (UIKit's nested scroll views).
  Drag? _handoff;
  int _epoch = 0;
  Size _size = Size.zero;
  late bool _double = false;
  int _reported = -1;

  bool get _rtl => widget.mode == ReadingMode.rightToLeft;
  bool get _horizontal => widget.mode != ReadingMode.vertical;

  @override
  void initState() {
    super.initState();
    widget.controller?.handle = this;
    _spreads = _pair();
    _reported = widget.position;
    _controller = PageController(initialPage: _spreadOf(widget.position));
    widget.loader.sizeVersion.addListener(_sizesChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportSpreadEnd());
  }

  @override
  void didUpdateWidget(PagedViewer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) widget.controller?.handle = this;
    if (old.loader != widget.loader) {
      old.loader.sizeVersion.removeListener(_sizesChanged);
      widget.loader.sizeVersion.addListener(_sizesChanged);
    }
    if (old.settings.pageLayout != widget.settings.pageLayout ||
        old.settings.shiftDoublePages != widget.settings.shiftDoublePages ||
        old.splitWide != widget.splitWide) {
      _repair(widget.position);
    } else if (old.items.length != widget.items.length) {
      // The next chapter arrived: its spreads come after the ones shown, which keep their places.
      final next = _pair();
      if (_isPrefix(_spreads, next)) {
        _spreads = next;
      } else {
        _repair(widget.position, next);
      }
    }
    if (widget.position != _reported) {
      _reported = widget.position;
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    }
  }

  @override
  void dispose() {
    _handoff?.cancel();
    widget.loader.sizeVersion.removeListener(_sizesChanged);
    if (widget.controller?.handle == this) widget.controller?.handle = null;
    _controller.dispose();
    super.dispose();
  }

  // Spreads ---------------------------------------------------------------------------------------------------------

  // iOS `ReaderView.spreads`: every paged mode pairs pages, vertical paging too.
  bool _showsSpreads() => widget.settings.pageLayout.showsSpreads(_size.width, _size.height);

  List<ReaderSpread> _pair() {
    _double = _showsSpreads();
    if (!_double) return _split(SpreadLayout.single(widget.items.length));
    final units = [
      for (var i = 0; i < widget.items.length; i++)
        switch (widget.items[i]) {
          PageItem(:final chapter, :final page) => SpreadUnit(
              index: i,
              chapter: chapter,
              // Wider than tall: a spread of its own.
              wide: (widget.loader.sizeOf(page)?.aspect ?? 1) < 1 && (widget.loader.sizeOf(page)?.aspect ?? 0) > 0,
            ),
          TransitionItem() => SpreadUnit(index: i),
        },
    ];
    return _split(SpreadLayout.pair(units, shift: widget.settings.shiftDoublePages));
  }

  List<ReaderSpread> _split(List<ReaderSpread> spreads) {
    if (!widget.splitWide) return spreads;
    return SpreadLayout.splitWide(spreads, (i) {
      final item = widget.items[i];
      final aspect = item is PageItem ? widget.loader.sizeOf(item.page)?.aspect : null;
      return aspect != null && aspect > 0 && aspect < 1;
    });
  }

  int _spreadOf(int item) => SpreadLayout.indexOf(item, _spreads) ?? 0;

  void _sizesChanged() {
    if ((!_double && !widget.splitWide) || !mounted) return;
    final next = _pair();
    if (!_sameSpreads(next, _spreads)) _repair(widget.position, next);
  }

  bool _sameSpreads(List<ReaderSpread> a, List<ReaderSpread> b) => a.length == b.length && _isPrefix(a, b);

  bool _isPrefix(List<ReaderSpread> a, List<ReaderSpread> b) {
    if (a.length > b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// A new pairing: the pager starts again on the spread that holds the current item.
  /// The spread on screen keeps its zoomable page (its key) when it is still a spread of the new pairing, so a
  /// zoomed page stays zoomed (iOS hands the same spread back to `UIPageViewController`).
  void _repair(int item, [List<ReaderSpread>? next]) {
    final old = _controller;
    final shown = _spreads.isEmpty ? null : _spreads[_currentIndex.clamp(0, _spreads.length - 1)];
    final shownKey = _keys[_currentIndex];
    final shownHold = _holds[_currentIndex];
    _handoff?.cancel();
    _handoff = null;
    setState(() {
      _spreads = next ?? _pair();
      final kept = PagedSpreads.keptIndex(shown, _spreads);
      _controller = PageController(initialPage: kept ?? _spreadOf(item));
      _epoch++;
      _keys.clear();
      _holds.clear();
      if (kept != null && shownKey != null) {
        _keys[kept] = shownKey;
        if (shownHold != null) _holds[kept] = shownHold;
      }
      _holding = kept == null ? false : (shownHold ?? false);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// Moves to [PagedViewer.position] when it changed from outside: a neighbour slides in as a swipe would, a jump
  /// from the slider goes straight there.
  void _follow() {
    if (!mounted || !_controller.hasClients) return;
    final current = _controller.page?.round() ?? 0;
    final target = _spreadOf(widget.position);
    if (target != current && current < _spreads.length) {
      if ((target - current).abs() == 1 && widget.animated) {
        _controller.animateToPage(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      } else {
        _controller.jumpToPage(target);
      }
    }
    _reportSpreadEnd();
  }

  /// The later item of a spread is the one being read; report it when the position is its first.
  void _reportSpreadEnd() {
    if (!mounted || _spreads.isEmpty) return;
    final last = _spreads[_spreadOf(widget.position)].last;
    if (last != widget.position) {
      _reported = last;
      widget.onShown(last);
    }
  }

  /// Applies the hold of the spread on screen, once the pager is still (or a handed-on drag has ended).
  void _syncHolding() {
    if (!mounted || _handoff != null) return;
    if (_controller.hasClients && _controller.position.isScrollingNotifier.value) return;
    final holding = _holds[_currentIndex] ?? false;
    if (holding != _holding) setState(() => _holding = holding);
  }

  // Page handoff ----------------------------------------------------------------------------------------------------

  @override
  void start() {
    if (!_controller.hasClients) return;
    _handoff?.cancel();
    _handoff = _controller.position.drag(DragStartDetails(), () => _handoff = null);
  }

  @override
  void update(double delta) => _handoff?.update(DragUpdateDetails(
        globalPosition: Offset.zero,
        delta: _horizontal ? Offset(delta, 0) : Offset(0, delta),
        primaryDelta: delta,
      ));

  @override
  void end(double velocity) {
    final drag = _handoff;
    _handoff = null;
    drag?.end(DragEndDetails(
      velocity: Velocity(pixelsPerSecond: _horizontal ? Offset(velocity, 0) : Offset(0, velocity)),
      primaryVelocity: velocity,
    ));
    _syncHolding();
  }

  // Viewer handle ---------------------------------------------------------------------------------------------------

  int get _currentIndex => _controller.hasClients ? (_controller.page?.round() ?? 0) : _spreadOf(widget.position);

  ZoomablePageState? get _current => _keys[_currentIndex]?.currentState;

  @override
  bool get zoomed => _current?.zoomed ?? false;

  @override
  bool get scrolling => _stops.scrolling;

  /// Swipes of the pages, so a tap that stops one settling does nothing else.
  final _stops = ScrollStopTracker();

  @override
  bool tryPan({required bool forward}) {
    // J2K's "navigate to pan": only sideways, in left to right and right to left (iOS `canPan(right:)`).
    if (!widget.mode.isHorizontal) return false;
    final page = _current;
    if (page == null) return false;
    return page.tryPan(forward: _rtl ? !forward : forward, horizontalAxis: true);
  }

  @override
  bool stepPanel({required bool forward}) => _current?.stepPanel(forward: forward) ?? false;

  @override
  bool step(int step) {
    if (!_controller.hasClients) return false;
    final target = _currentIndex + step;
    if (target < 0 || target >= _spreads.length) return false;
    _controller.animateToPage(target, duration: const Duration(milliseconds: 200), curve: Curves.easeInOut);
    return true;
  }

  @override
  void toggleZoom(Offset focal) => _current?.toggleZoom(focal);

  @override
  bool scrollBy(double fraction) => false;

  @override
  StripView? get stripView => null;

  @override
  double get stripZoom => 1;

  @override
  PageItem? pageAt(Offset global) {
    if (_spreads.isEmpty) return null;
    // A spread's long press acts on its later page (iOS `pressedPage = second`).
    final item = widget.items[_spreads[_currentIndex.clamp(0, _spreads.length - 1)].last];
    return item is PageItem ? item : null;
  }

  // Build -----------------------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.biggest != _size) {
          final before = _double;
          _size = box.biggest;
          if (before != _showsSpreads()) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _repair(widget.position);
            });
          }
        }
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) _stops.notice(notification);
            if (notification is ScrollEndNotification) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _syncHolding());
            }
            return false;
          },
          child: PageView.builder(
          key: ValueKey((_epoch, widget.mode)),
          controller: _controller,
          itemCount: _spreads.length,
          reverse: _rtl,
          scrollDirection: _horizontal ? Axis.horizontal : Axis.vertical,
          physics: _holding ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
          onPageChanged: (index) {
            if (index >= _spreads.length) return;
            final shown = _spreads[index].last;
            _reported = shown;
            widget.onShown(shown);
          },
          itemBuilder: (context, index) {
            final spread = _spreads[index];
            final first = widget.items[spread.first];
            if (first is TransitionItem) return widget.transition(context, first);
            final key = _keys.putIfAbsent(index, GlobalKey<ZoomablePageState>.new);
            final page = _SpreadPage(
              key: ValueKey((_epoch, index)),
              zoomKey: key,
              spread: spread,
              items: widget.items,
              loader: widget.loader,
              display: widget.display,
              settings: widget.settings,
              rtl: _rtl,
              horizontal: _horizontal,
              panels: widget.panels,
              handoff: this,
              splitInvert: widget.splitInvert,
              rotateQuarterTurns: widget.rotateQuarterTurns,
              landscapeZoom: widget.landscapeZoom,
              onHold: (holding) {
                if (_holds[index] == holding) return;
                _holds[index] = holding;
                _syncHolding();
              },
            );
            if (widget.widthFactor >= 1) return page;
            return Center(child: SizedBox(width: box.maxWidth * widget.widthFactor, child: page));
          },
        ),
        );
      });
}

/// One spread: its pages at a common height inside one zoomable picture.
class _SpreadPage extends StatelessWidget {
  const _SpreadPage({
    super.key,
    required this.zoomKey,
    required this.spread,
    required this.items,
    required this.loader,
    required this.display,
    required this.settings,
    required this.rtl,
    required this.horizontal,
    required this.onHold,
    required this.handoff,
    this.splitInvert = false,
    this.rotateQuarterTurns = 0,
    this.landscapeZoom = false,
    this.panels,
  });

  final bool splitInvert;
  final int rotateQuarterTurns;
  final bool landscapeZoom;
  final GlobalKey<ZoomablePageState> zoomKey;
  final ReaderSpread spread;
  final List<ReaderItem> items;
  final PageLoader loader;
  final ReaderDisplay display;
  final ReaderSettings settings;
  final bool rtl;
  final bool horizontal;
  final ValueChanged<bool> onHold;
  final PageHandoff handoff;
  final PanelFinder? panels;

  /// Whether a split page's first half (in reading order) is the left one: right to left reads the right half first,
  /// and "invert split order" swaps them.
  bool _firstHalfOnLeft(bool rtl) => !rtl != splitInvert;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final viewport = box.biggest;
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final ordered = spread.screenOrder(rightToLeft: rtl, inverted: settings.invertDoublePages);
        final pages = [for (final i in ordered) (items[i] as PageItem).page];
        return ValueListenableBuilder<int>(
          valueListenable: loader.sizeVersion,
          builder: (context, _, _) {
            final sizes = [for (final page in pages) loader.displaySizeOf(page, crop: display.cropBorders)];
            final known = sizes.every((s) => s != null);
            final Size content;
            final List<Size> boxes;
            // Android "Rotate wide pages to fit": a page wider than tall stands a quarter turn, so it is fitted as the
            // turned page and drawn turned inside that box.
            final rotated = known &&
                rotateQuarterTurns != 0 &&
                ordered.length == 1 &&
                spread.half == 0 &&
                sizes.first!.width > sizes.first!.height;
            if (!known) {
              // Until every page of the spread is sized, a viewport-sized slot with the spinner.
              content = viewport;
              boxes = [for (var i = 0; i < ordered.length; i++) Size(viewport.width / ordered.length, viewport.height)];
            } else if (rotated) {
              final turned = Size(sizes.first!.height, sizes.first!.width);
              content = ZoomMath.baseSize(pixels: turned, viewport: viewport, scaleType: display.scaleType, displayScale: ratio);
              boxes = [content];
            } else if (ordered.length == 1) {
              // A split page: one half fits the screen like a page of its own.
              final whole = sizes.first!;
              content = ZoomMath.baseSize(
                pixels: spread.half == 0 ? whole : Size(whole.width / 2, whole.height),
                viewport: viewport,
                scaleType: display.scaleType,
                displayScale: ratio,
              );
              boxes = [content];
            } else {
              // Spreads fit the screen whole.
              final natural = ZoomMath.spreadSize([for (final s in sizes) s!]);
              final factor = math.min(viewport.width / natural.width, viewport.height / natural.height);
              content = Size(natural.width * factor, natural.height * factor);
              boxes = [for (final s in sizes) Size(s!.width * natural.height / s.height * factor, content.height)];
            }
            var tapScale = ZoomMath.doubleTapScale;
            if (landscapeZoom && !rotated && known && ordered.length == 1 && sizes.first!.width > sizes.first!.height && content.width > 0) {
              // Wide pages: a double tap fills the screen (Android "Zoom landscape images").
              tapScale = math.max(viewport.width / content.width, viewport.height / content.height).clamp(tapScale, ZoomMath.pageMaxScale);
            }
            return ZoomablePage(
              key: zoomKey,
              doubleTapScale: tapScale,
              contentSize: content,
              zoomStart: display.zoomStart,
              horizontal: horizontal,
              doubleTapDuration: settings.doubleTapSpeed.duration,
              onZoomChanged: onHold,
              handoff: handoff,
              panels: known && !rotated && panels != null
                  ? () => panels!(pages, crop: display.cropBorders, rightToLeft: rtl).then((found) {
                        if (found == null) return null;
                        // Each image's panels into the spread's content, left to right on screen.
                        var left = 0.0;
                        final rects = <List<Rect>>[];
                        for (var i = 0; i < boxes.length; i++) {
                          final b = boxes[i];
                          rects.add([
                            for (final r in found[i])
                              Rect.fromLTWH(left + r.left * b.width, r.top * b.height, r.width * b.width, r.height * b.height),
                          ]);
                          left += b.width;
                        }
                        final order = rtl ? rects.reversed : rects;
                        return [for (final list in order) ...list];
                      })
                  : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < ordered.length; i++)
                    SizedBox(
                      width: boxes[i].width,
                      height: boxes[i].height,
                      child: rotated
                          ? RotatedBox(
                              quarterTurns: rotateQuarterTurns,
                              child: SizedBox(
                                width: boxes[i].height,
                                height: boxes[i].width,
                                child: ReaderPageImage(page: pages[i], loader: loader, crop: display.cropBorders, fill: known),
                              ),
                            )
                          : spread.half == 0
                          ? ReaderPageImage(page: pages[i], loader: loader, crop: display.cropBorders, fill: known)
                          : ClipRect(
                              child: OverflowBox(
                                alignment: _firstHalfOnLeft(rtl) == (spread.half == 1) ? Alignment.centerLeft : Alignment.centerRight,
                                minWidth: boxes[i].width * 2,
                                maxWidth: boxes[i].width * 2,
                                child: SizedBox(
                                  width: boxes[i].width * 2,
                                  height: boxes[i].height,
                                  child: ReaderPageImage(page: pages[i], loader: loader, crop: display.cropBorders, fill: known),
                                ),
                              ),
                            ),
                    ),
                ],
              ),
            );
          },
        );
      });
}

/// Pairing helpers for [PagedViewer].
abstract final class PagedSpreads {
  /// Where [shown] (the spread on screen) is in [spreads] after a new pairing, when it is still a spread there
  /// unchanged; null when the pairing split or joined it.
  static int? keptIndex(ReaderSpread? shown, List<ReaderSpread> spreads) {
    if (shown == null) return null;
    final index = spreads.indexOf(shown);
    return index < 0 ? null : index;
  }
}

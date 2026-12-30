/// The screen's way into the open viewer: turning pages and panels, panning a zoomed page by a tap, double tap zoom,
/// and the page under a long press. The viewer sets [handle] while it is mounted.
library;

import 'dart:async' show scheduleMicrotask;
import 'dart:ui' show Offset;

import 'package:flutter/widgets.dart' show ScrollEndNotification, ScrollNotification, ScrollStartNotification;

import 'reader_items.dart';

abstract interface class ReaderViewerHandle {
  /// The page (or strip) is zoomed in.
  bool get zoomed;

  /// The pages are moving (a swipe settling, a fling), or a touch has just stopped them: a tap then only stops them
  /// (iOS `ReaderTouchState.wasScrolling`, `ReaderTapDecision`).
  bool get scrolling;

  /// Pans one viewport in the reading direction when the page is wider than the screen and has room left that way
  /// (J2K's "navigate to pan"). Returns whether it moved; false lets the tap turn the page.
  bool tryPan({required bool forward});

  /// Panel by panel: zooms to the page's next (or previous) panel; false when the page should turn instead.
  bool stepPanel({required bool forward});

  /// Turns [step] spreads in reading order (paged modes); false at either end.
  bool step(int step);

  /// Zooms in around [focal] (global position), or back out when already zoomed.
  void toggleZoom(Offset focal);

  /// Scrolls the strip by [fraction] of a screen (long strip modes); false when there is no strip.
  bool scrollBy(double fraction);

  /// The page a long press at [global] acts on.
  PageItem? pageAt(Offset global);

  /// The long strip as laid out and the stretch of it on screen, for screenshots; null in the paged viewers.
  StripView? get stripView;

  /// The long strip's zoom (iOS `StripScroller.zoomScale`); 1 in the paged viewers.
  double get stripZoom;
}

/// The long strip for a screenshot: each item's top and, last, the strip's end ([offsets], with [gap] after each
/// item), and the strip positions at the screen's top and bottom.
class StripView {
  const StripView({required this.offsets, required this.gap, required this.top, required this.bottom});
  final List<double> offsets;
  final double gap;
  final double top;
  final double bottom;

  /// The height of item [index] (without the gap after it).
  double heightOf(int index) => offsets[index + 1] - offsets[index] - gap;
}

class ReaderViewerController {
  ReaderViewerHandle? handle;
}

/// Whether the pages are moving under the user's hand. iOS reads `isDragging || isDecelerating` as the touch lands,
/// before any recogniser; in Flutter the pages' own scrollable takes the touch first (its hold stops the fling) and
/// only then does the reader's listener see the same touch, by which time the pages are no longer scrolling. So the
/// viewer feeds its scroll notifications here: a drag or fling that ends counts as still moving until the current
/// event has been handled (a microtask), which is exactly the touch that stopped it; a fling that ends by itself
/// ends inside a frame, and is forgotten before any later touch. Scrolls the reader drives itself (a tap zone's
/// scroll, a page turn) do not count, as on iOS, so quick taps keep turning pages.
class ScrollStopTracker {
  bool _byHand = false;
  bool _justStopped = false;

  /// A notification from the pages' own scrollable (depth 0).
  void notice(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      _byHand = notification.dragDetails != null;
    } else if (notification is ScrollEndNotification && _byHand) {
      _byHand = false;
      _justStopped = true;
      scheduleMicrotask(() => _justStopped = false);
    }
  }

  /// A drag or fling is under way, or the event being handled stopped one.
  bool get scrolling => _byHand || _justStopped;
}

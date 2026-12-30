/// SwiftUI's `.sheet` with `.presentationDetents([.medium, .large])` on iOS 26: a sheet that opens at half height
/// floating inset from the screen's edges, is dragged up to the large detent (edge to edge) and back, and down to
/// close. With `presentationBackgroundInteraction(.enabled(upThrough: .medium))` the page behind stays live and
/// interactive while the sheet is at medium.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'sheet_insets.dart';
import '../../l10n/l10n.dart';

/// The detents a [DetentSheetRoute] rests at.
enum SheetDetent { medium, large }

/// The sheet's metrics (iOS 26).
abstract final class DetentSheetMetrics {
  /// The floating sheet's gap to the screen's sides and bottom at the medium detent.
  static const inset = 8.0;

  /// The corner radius of the floating sheet, and of the large sheet's top corners.
  static const radius = SheetInsets.radius;

  /// The large detent's gap under the status bar.
  static const largeTopGap = 10.0;

  /// The medium detent's share of the screen's height.
  static const medium = 0.5;

  /// The large detent's share of a screen [height] whose top safe area is [top].
  static double large(double height, double top) =>
      height <= 0 ? 1 : ((height - top - largeTopGap) / height).clamp(medium, 1.0);

  /// How far between the lower detent ([low], medium by default) (0) and large (1) [extent] is.
  static double progress(double extent, double large, [double low = medium]) =>
      large <= low ? 1 : ((extent - low) / (large - low)).clamp(0.0, 1.0);
}

/// Presents [builder] in a [DetentSheetRoute] over the whole app (the root navigator), as `.sheet` covers the tab
/// bar. The content's main list should use the primary scroll controller (no controller of its own), so a drag
/// at its top moves the sheet, as on iOS.
Future<T?> showDetentSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  SheetDetent initial = SheetDetent.medium,
  bool backgroundInteraction = false,
  double? lowHeight,
}) => Navigator.of(context, rootNavigator: true).push<T>(
  DetentSheetRoute<T>(
    builder: builder,
    initial: initial,
    backgroundInteraction: backgroundInteraction,
    lowHeight: lowHeight,
  ),
);

class DetentSheetRoute<T> extends PopupRoute<T> {
  DetentSheetRoute({
    required this.builder,
    this.initial = SheetDetent.medium,
    this.backgroundInteraction = false,
    this.lowHeight,
    super.settings,
  });

  final WidgetBuilder builder;
  final SheetDetent initial;

  /// SwiftUI's `.height(h)` as the lower detent (`[.height(420), .large]`) in place of `.medium`.
  final double? lowHeight;

  /// `.presentationBackgroundInteraction(.enabled(upThrough: .medium))`: no dimming and no barrier at medium.
  final bool backgroundInteraction;

  @override
  Color? get barrierColor => backgroundInteraction ? null : const Color(0x33000000);

  @override
  bool get barrierDismissible => !backgroundInteraction;

  @override
  String? get barrierLabel => currentL10n().coreDismiss;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  Widget buildModalBarrier() => backgroundInteraction ? const SizedBox.shrink() : super.buildModalBarrier();

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      DetentSheet(
        initial: initial,
        backgroundInteraction: backgroundInteraction,
        lowHeight: lowHeight,
        child: Builder(builder: builder),
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(curved),
      child: child,
    );
  }
}

/// The sheet itself: the content between the detents, floating at medium, edge to edge at large.
class DetentSheet extends StatefulWidget {
  const DetentSheet({
    super.key,
    required this.child,
    this.initial = SheetDetent.medium,
    this.backgroundInteraction = false,
    this.lowHeight,
  });

  final Widget child;
  final SheetDetent initial;
  final bool backgroundInteraction;

  /// The lower detent in points (SwiftUI `.height(h)`); null is `.medium`.
  final double? lowHeight;

  @override
  State<DetentSheet> createState() => _DetentSheetState();
}

class _DetentSheetState extends State<DetentSheet> {
  final _controller = DraggableScrollableController();
  bool _closing = false;

  /// The lower detent's share of the screen: medium, or [DetentSheet.lowHeight] (set in [build]).
  double _low = DetentSheetMetrics.medium;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).maybePop();
  }

  /// A drag on the sheet outside its list (the grabber, the bar): follows the finger, then settles at the nearest
  /// detent in the fling's direction, or closes below medium.
  void _drag(DragUpdateDetails details, double height) {
    if (!_controller.isAttached) return;
    _controller.jumpTo((_controller.size - details.primaryDelta! / height).clamp(0.0, 1.0));
  }

  void _settle(DragEndDetails details, double large) {
    if (!_controller.isAttached) return;
    final size = _controller.size;
    final velocity = details.primaryVelocity ?? 0;
    double target;
    if (velocity > 700) {
      target = size > _low + 0.02 ? _low : 0;
    } else if (velocity < -700) {
      target = large;
    } else {
      final options = [0.0, _low, large];
      target = options.reduce((a, b) => (a - size).abs() <= (b - size).abs() ? a : b);
    }
    if (target == 0) {
      _close();
      return;
    }
    _controller.animateTo(target, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final height = media.size.height;
    final large = DetentSheetMetrics.large(height, media.padding.top);
    final lowHeight = widget.lowHeight;
    _low = lowHeight == null || height <= 0 ? DetentSheetMetrics.medium : (lowHeight / height).clamp(0.1, large);
    final low = _low;
    final palette = context.palette;
    final sheet = NotificationListener<DraggableScrollableNotification>(
      onNotification: (notification) {
        // Pulled below medium and let go at the bottom: the sheet closes.
        if (notification.extent <= 0.05) _close();
        return false;
      },
      child: DraggableScrollableSheet(
        controller: _controller,
        initialChildSize: widget.initial == SheetDetent.large ? large : low,
        minChildSize: 0,
        maxChildSize: large,
        snap: true,
        snapSizes: [if (low < large) low],
        expand: true,
        builder: (context, scrollController) => ListenableBuilder(
          listenable: _controller,
          builder: (context, child) {
            final t = _controller.isAttached ? DetentSheetMetrics.progress(_controller.size, large, low) : 0.0;
            final inset = DetentSheetMetrics.inset * (1 - t);
            final bottomRadius = DetentSheetMetrics.radius * (1 - t);
            return Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, inset),
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(DetentSheetMetrics.radius),
                  bottom: Radius.circular(bottomRadius),
                ),
                child: child,
              ),
            );
          },
          child: GestureDetector(
            onVerticalDragUpdate: (details) => _drag(details, height),
            onVerticalDragEnd: (details) => _settle(details, large),
            // The sheet's toolbar sits [SheetInsets.barTop] below its top edge, as an iOS 26 sheet's does.
            child: SheetTopInset(
              child: ColoredBox(
                color: palette.background,
                child: Stack(
                  children: [
                    PrimaryScrollController(controller: scrollController, child: widget.child),
                    // `.presentationDragIndicator`: the grabber over the content's top.
                    Positioned(
                      top: 5,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            width: 36,
                            height: 5,
                            decoration: BoxDecoration(
                              color: palette.onSurface.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(2.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!widget.backgroundInteraction) return sheet;
    // Above medium the page behind dims and stops taking touches (`upThrough: .medium`); at medium nothing covers
    // it, and a touch outside the sheet reaches it.
    return Stack(
      children: [
        Positioned.fill(
          child: ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final t = _controller.isAttached ? DetentSheetMetrics.progress(_controller.size, large, low) : 0.0;
              if (t == 0) return const SizedBox.shrink();
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _controller.animateTo(
                  low,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                ),
                child: ColoredBox(color: Color.fromRGBO(0, 0, 0, 0.2 * t)),
              );
            },
          ),
        ),
        sheet,
      ],
    );
  }
}

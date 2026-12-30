/// A popover anchored under a control (the tablet's "Watch from" list under its chip): a card with a soft shadow,
/// closed by a tap outside it or by the [builder]'s `close`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens.dart';
import 'palette_extras.dart';

/// The rectangle of [context]'s box in global coordinates, for [showAnchoredPopover].
Rect? globalRectOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

Future<void> showAnchoredPopover(
  BuildContext context, {
  required Rect anchor,
  required double width,
  required Widget Function(BuildContext context, VoidCallback close) builder,
}) {
  final palette = context.palette;
  final dark = context.isDark;
  final cupertino = CupertinoTheme.of(context);
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: const Color(0x00000000),
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (routeContext, animation, _) => YorinTheme(
        palette: palette,
        dark: dark,
        child: CupertinoTheme(
          data: cupertino,
          child: _Popover(anchor: anchor, width: width, animation: animation, builder: builder),
        ),
      ),
    ),
  );
}

class _Popover extends StatelessWidget {
  const _Popover({required this.anchor, required this.width, required this.animation, required this.builder});

  final Rect anchor;
  final double width;
  final Animation<double> animation;
  final Widget Function(BuildContext context, VoidCallback close) builder;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final left = anchor.left.clamp(Spacing.l, (screen.width - width - Spacing.l).clamp(Spacing.l, double.infinity));
    final top = anchor.bottom + Spacing.s;
    final maxHeight = (screen.height - top - padding.bottom - Spacing.l).clamp(160.0, double.infinity);
    return Stack(children: [
      Positioned(
        left: left,
        top: top,
        width: width,
        child: FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: ScaleTransition(
            alignment: Alignment((anchor.center.dx - left) / width * 2 - 1, -1),
            scale: Tween(begin: 0.96, end: 1.0).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
            child: Container(
              constraints: BoxConstraints(maxHeight: maxHeight),
              decoration: BoxDecoration(
                color: palette.card(dark: context.isDark),
                borderRadius: BorderRadius.circular(Radii.card),
                border: Border.all(color: palette.separator, width: 0.5),
                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 32, offset: Offset(0, 12))],
              ),
              clipBehavior: Clip.antiAlias,
              child: Builder(builder: (context) => builder(context, () => Navigator.of(context, rootNavigator: true).maybePop())),
            ),
          ),
        ),
      ),
    ]);
  }
}

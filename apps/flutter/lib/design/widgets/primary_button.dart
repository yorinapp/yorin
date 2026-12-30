import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'sf_symbol.dart';
import 'ios_type.dart';
import '../../l10n/l10n.dart';

/// Shrinks a little while pressed, as iOS' prominent buttons (`PressableStyle`).
class PressableScale extends StatefulWidget {
  const PressableScale({super.key, required this.child, required this.onPressed});
  final Widget child;
  final VoidCallback? onPressed;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> with SingleTickerProviderStateMixin {
  // Made on the first press: a cover grid builds many of these while it scrolls, and most are never pressed, so they
  // should not each start an animation controller (as AnimatedScale and AnimatedOpacity did).
  AnimationController? _controller;
  Animation<double> _scale = const AlwaysStoppedAnimation(1);
  Animation<double> _opacity = const AlwaysStoppedAnimation(1);

  void _set(bool pressed) {
    var controller = _controller;
    if (controller == null) {
      if (!pressed) return;
      controller = _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 150));
      // AnimatedScale and AnimatedOpacity's default: linear.
      setState(() {
        _scale = controller!.drive(Tween(begin: 1.0, end: 0.96));
        _opacity = controller.drive(Tween(begin: 1.0, end: 0.9));
      });
    }
    if (pressed) {
      controller.forward();
    } else {
      controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        // A disabled button does not react to touches.
        onTapDown: widget.onPressed == null ? null : (_) => _set(true),
        onTapUp: widget.onPressed == null ? null : (_) => _set(false),
        onTapCancel: widget.onPressed == null ? null : () => _set(false),
        child: ScaleTransition(
          scale: _scale,
          child: FadeTransition(opacity: _opacity, child: widget.child),
        ),
      );
}

/// The floating "Start reading" / "Continue reading" capsule of the details page (iOS `ReadButton`): a play glyph on
/// a light disc, the action as a caption and the chapter in bold, on the theme colour with a soft shadow.
class ReadButton extends StatelessWidget {
  const ReadButton({
    super.key,
    required this.started,
    required this.chapterTitle,
    this.progress,
    required this.onPressed,
  });

  final bool started;
  final String chapterTitle;

  /// "Page 4 of 20" on a started chapter.
  final String? progress;
  final VoidCallback onPressed;

  String _action(L10n l10n) => started ? l10n.coreContinueReading : l10n.coreStartReading;

  /// `.dynamicTypeSize(...DynamicTypeSize.xxxLarge)`: it floats over the chapter list, so its text stops growing at
  /// xxxLarge (body 23 points against 17).
  static const maxTextScale = 23 / 17;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final action = _action(context.l10n);
    final detail = [chapterTitle, ?progress].join(' · ');
    final scaler = MediaQuery.textScalerOf(context);
    final capped = scaler.clamp(maxScaleFactor: maxTextScale);
    // The large content viewer: at the accessibility sizes, where the text no longer grows, a long press shows it
    // enlarged.
    final viewer = LargeContentViewer.wanted(scaler);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: capped),
      child: Semantics(
      button: true,
      label: '$action $chapterTitle',
      excludeSemantics: true,
      child: LargeContentViewer(
        enabled: viewer,
        icon: CupertinoIcons.play_fill,
        label: '$action $chapterTitle',
        child: PressableScale(
        onPressed: onPressed,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 7, 20, 7),
          decoration: ShapeDecoration(
            color: palette.primary,
            shape: const StadiumBorder(),
            shadows: [
              BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.22), blurRadius: 20, offset: const Offset(0, 4)),
            ],
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: palette.onPrimary),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: palette.onPrimary.withValues(alpha: 0.2), shape: BoxShape.circle),
                  alignment: Alignment.center,
                  // iOS `Image(systemName: "play.fill").font(.system(size: 13, weight: .bold))`: the symbol fills
                  // more of the circle than the Cupertino glyph at 13, whose box carries its own padding.
                  child: SfSymbol(
                    'play.fill',
                    key: const ValueKey('readButton.play'),
                    size: 13,
                    weight: FontWeight.w700,
                    color: palette.onPrimary,
                    placeholder: Icon(CupertinoIcons.play_fill, size: 16, color: palette.onPrimary),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Opacity(opacity: 0.85, child: Text(action, style: IosType.caption.medium)),
                      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.bold),
                    ],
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
  }
}

/// UIKit's large content viewer (`accessibilityShowsLargeContentViewer`): while [enabled], holding [child] shows
/// [icon] and [label] enlarged in a rounded panel in the middle of the screen until the finger lifts.
class LargeContentViewer extends StatefulWidget {
  const LargeContentViewer({super.key, required this.enabled, required this.icon, required this.label, required this.child});
  final bool enabled;
  final IconData icon;
  final String label;
  final Widget child;

  /// Whether the text size is one of the accessibility sizes (AX1 and up, body 28 points), where UIKit offers the
  /// viewer.
  static bool wanted(TextScaler scaler) => scaler.scale(17) >= 28;

  @override
  State<LargeContentViewer> createState() => _LargeContentViewerState();
}

class _LargeContentViewerState extends State<LargeContentViewer> {
  OverlayEntry? _entry;

  void _show() {
    _hide();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _entry = OverlayEntry(builder: (context) => _LargeContentPanel(icon: widget.icon, label: widget.label));
    overlay.insert(_entry!);
  }

  void _hide() {
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      onLongPressStart: (_) => _show(),
      onLongPressEnd: (_) => _hide(),
      onLongPressCancel: _hide,
      child: widget.child,
    );
  }
}

class _LargeContentPanel extends StatelessWidget {
  const _LargeContentPanel({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return IgnorePointer(
      child: Center(
        child: SizedBox(
          key: const ValueKey('large-content-viewer'),
          width: 180,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: CupertinoColors.secondarySystemBackground.resolveFrom(context).withValues(alpha: 0.96),
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(22)),
              shadows: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.2), blurRadius: 24, offset: const Offset(0, 8))],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
              child: MediaQuery.withNoTextScaling(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 64, color: palette.onSurface),
                  const SizedBox(height: 12),
                  Text(label,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.title3.copyWith(color: palette.onSurface, decoration: TextDecoration.none)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A bordered button (SwiftUI `.bordered`): the label in the theme colour on a light tint, rounded.
class BorderedButton extends StatelessWidget {
  const BorderedButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoButton(
      onPressed: onPressed,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      minimumSize: const Size(44, 34),
      color: palette.primary.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(8),
      child: Text(label, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
    );
  }
}

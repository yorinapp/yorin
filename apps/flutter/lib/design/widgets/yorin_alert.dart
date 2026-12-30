/// SwiftUI's `.alert` as iOS 26 draws it (`UIAlertController`, `.alert` style): a wide card on thick glass with large
/// concentric corners, the title and message leading-aligned, and the actions as capsules: side by side when there
/// are two, stacked otherwise. The preferred action (`isDefaultAction`, SwiftUI's `.keyboardShortcut(.defaultAction)`)
/// is filled with the accent; a destructive one is red.
///
/// The API is [CupertinoAlertDialog]'s (a title, a content, [CupertinoDialogAction]s), so a call site only swaps the
/// class: `showCupertinoDialog(builder: (_) => YorinAlertDialog(...))`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'glass.dart';
import 'ios_type.dart';

/// The alert's metrics (iOS 26).
abstract final class AlertMetrics {
  /// The card's width, capped by the screen's less [margin] on each side.
  static const width = 300.0;
  static const margin = 32.0;
  static const radius = 34.0;

  /// The title's and message's inset from the card's edges.
  static const padding = 22.0;

  /// A capsule action.
  static const buttonHeight = 48.0;
  static const buttonGap = 8.0;

  /// The actions' inset from the card's sides and bottom.
  static const actionsInset = 14.0;
}

class YorinAlertDialog extends StatelessWidget {
  const YorinAlertDialog({super.key, this.title, this.content, this.actions = const <Widget>[]});

  final Widget? title;
  final Widget? content;

  /// Usually [CupertinoDialogAction]s; any other widget is laid out as given.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final media = MediaQuery.of(context);
    final width = (media.size.width - AlertMetrics.margin * 2).clamp(0.0, AlertMetrics.width);
    final texts = <Widget>[
      if (title != null)
        Semantics(
          header: true,
          child: DefaultTextStyle(
            style: IosType.headline.copyWith(color: palette.onSurface),
            child: title!,
          ),
        ),
      if (title != null && content != null) const SizedBox(height: 6),
      if (content != null)
        DefaultTextStyle(
          style: IosType.subheadline.copyWith(color: palette.onSurface, height: 1.3),
          child: content!,
        ),
    ];
    final sideBySide = actions.length == 2;
    final buttons = [for (final action in actions) _AlertButton(action: action)];
    return Center(
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, minWidth: width, maxHeight: media.size.height * 0.8),
          child: LiquidGlass(
            shape: const RoundedSuperellipseBorder(
              borderRadius: BorderRadius.all(Radius.circular(AlertMetrics.radius)),
            ),
            blurSigma: GlassTokens.menuBlurSigma,
            fill: dark ? const Color(0xE62C2C2E) : const Color(0xEBF5F5F7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (texts.isNotEmpty)
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        AlertMetrics.padding,
                        AlertMetrics.padding,
                        AlertMetrics.padding,
                        4,
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: texts),
                    ),
                  ),
                if (buttons.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AlertMetrics.actionsInset,
                      AlertMetrics.actionsInset,
                      AlertMetrics.actionsInset,
                      AlertMetrics.actionsInset,
                    ),
                    child: sideBySide
                        ? Row(
                            children: [
                              Expanded(child: buttons[0]),
                              const SizedBox(width: AlertMetrics.buttonGap),
                              Expanded(child: buttons[1]),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < buttons.length; i++) ...[
                                if (i > 0) const SizedBox(height: AlertMetrics.buttonGap),
                                buttons[i],
                              ],
                            ],
                          ),
                  )
                else
                  const SizedBox(height: AlertMetrics.padding - 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One capsule action: grey with the accent (red when destructive) label, or filled with the accent when it is the
/// preferred action.
class _AlertButton extends StatefulWidget {
  const _AlertButton({required this.action});

  final Widget action;

  @override
  State<_AlertButton> createState() => _AlertButtonState();
}

class _AlertButtonState extends State<_AlertButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    if (action is! CupertinoDialogAction) return action;
    final palette = context.palette;
    final enabled = action.onPressed != null;
    final destructive = action.isDestructiveAction;
    // The action marked default (SwiftUI's `.keyboardShortcut(.defaultAction)`) is filled with the accent.
    final preferred = !destructive && action.isDefaultAction;
    final fill = preferred
        ? palette.primary
        : CupertinoDynamicColor.resolve(CupertinoColors.tertiarySystemFill, context);
    final labelColor = preferred
        ? palette.onPrimary
        : destructive
        ? CupertinoDynamicColor.resolve(CupertinoColors.systemRed, context)
        : palette.primary;
    final style = (preferred ? IosType.body.semibold : IosType.body).copyWith(color: labelColor);
    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTap: action.onPressed,
        child: AnimatedOpacity(
          opacity: !enabled ? 0.4 : (_pressed ? 0.6 : 1),
          duration: Duration(milliseconds: _pressed ? 0 : 150),
          child: Container(
            height: AlertMetrics.buttonHeight,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
            child: DefaultTextStyle(
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              child: action.textStyle == null
                  ? action.child
                  : DefaultTextStyle.merge(
                      style: action.textStyle!.copyWith(color: labelColor),
                      child: action.child,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

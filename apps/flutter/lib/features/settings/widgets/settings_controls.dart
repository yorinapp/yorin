/// Controls the settings pages share: the picker row that opens an action sheet (SwiftUI's menu `Picker` in a
/// `Form`), the stepper, plain button rows, value rows and the confirmation dialogs.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/palette_extras.dart';
import 'settings_group.dart';
import 'settings_icon.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';

/// One choice of a [SettingsPickerRow]: the value and the text it shows.
typedef PickerOption<T> = (T value, String title);

/// A `Picker` row: the title on the left, the current choice in the accent colour on the right with the up and
/// down chevrons; a tap opens an action sheet with the choices and a check on the current one.
class SettingsPickerRow<T> extends StatelessWidget implements SettingsRowLeading {
  const SettingsPickerRow({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.subtitle,
    this.icon,
    this.color,
    this.sheetTitle,
    this.enabled = true,
  });

  final String title;
  final T value;
  final List<PickerOption<T>> options;
  final ValueChanged<T> onChanged;
  final String? subtitle;
  final IconData? icon;
  final Color? color;
  final String? sheetTitle;
  final bool enabled;

  @override
  bool get hasIcon => icon != null;

  String get _currentTitle {
    for (final (v, text) in options) {
      if (v == value) return text;
    }
    return options.isEmpty ? '' : options.first.$2;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(settingsCardColor(context));
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final secondary = settingsSecondaryLabel(context);
    final valueStyle = base.copyWith(
      color: enabled ? Color.lerp(palette.onSurface, accent, SettingsPickerValueTint.of(context)) : secondary,
      fontSize: 17,
      letterSpacing: -0.43,
    );
    final chevronIcon = Icon(CupertinoIcons.chevron_up_chevron_down, size: 15, color: enabled ? accent : secondary);
    final onTap =
        enabled ? () => showSettingsChoices<T>(context, title: sheetTitle ?? title, options: options, value: value, onChanged: onChanged) : null;
    Widget sideBySide() => SettingsRow(
          title: title,
          subtitle: subtitle,
          icon: icon,
          color: color,
          chevron: false,
          onTap: onTap,
          trailing: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.55),
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(_currentTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: valueStyle)),
                  const SizedBox(width: 4),
                  chevronIcon,
                ],
              ),
            ),
          ),
        );
    // One button to VoiceOver and UI tests, labelled by the title with the choice as its value, as a SwiftUI menu
    // Picker is ("Slider position", "Bottom").
    Widget labelled(Widget row) => Semantics(
          container: true,
          button: true,
          enabled: enabled,
          label: title,
          value: _currentTitle,
          hint: subtitle,
          onTap: onTap,
          excludeSemantics: true,
          child: row,
        );
    if (subtitle != null) return labelled(sideBySide());
    return labelled(LayoutBuilder(builder: (context, constraints) {
      if (!constraints.hasBoundedWidth) return sideBySide();
      // iOS 26's `LabeledContent` (a menu Picker in a Form): when the label and the value don't fit on one line, the
      // value goes under the label, left-aligned ("Side padding on iPad and landscape" / "Same as side padding").
      final scaler = MediaQuery.textScalerOf(context);
      double widthOf(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: valueStyle),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      }

      final content = constraints.maxWidth -
          2 * SettingsMetrics.inset -
          (icon != null ? SettingsMetrics.iconSize + SettingsMetrics.iconGap : 0);
      final needed = widthOf(title) + 12 + widthOf(_currentTitle) + 4 + 15;
      if (needed <= content) return sideBySide();
      final titleStyle = base.copyWith(
        color: enabled ? palette.onSurface : CupertinoColors.tertiaryLabel.resolveFrom(context),
        fontSize: SettingsMetrics.titleSize,
        height: 22 / 17,
        letterSpacing: -0.43,
      );
      return SettingsRowBody(
        onTap: onTap,
        minHeight: SettingsMetrics.subtitleRowHeight,
        child: Row(
          children: [
            if (icon != null) ...[
              SettingsIcon(icon: icon!, color: color ?? CupertinoColors.systemGrey),
              const SizedBox(width: SettingsMetrics.iconGap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: titleStyle),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text(_currentTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: valueStyle.copyWith(height: 22 / 17))),
                      const SizedBox(width: 4),
                      chevronIcon,
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }));
  }
}

/// How far the values of the [SettingsPickerRow]s below are drawn in the accent (1, the default) rather than the label
/// colour (0); their chevrons stay in the accent. A medium-detent sheet on iOS 26 draws menu picker values in the label
/// colour and tints them only at the large detent (the reader settings sheet).
class SettingsPickerValueTint extends InheritedWidget {
  const SettingsPickerValueTint({super.key, required this.accent, required super.child});
  final double accent;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPickerValueTint>()?.accent ?? 1;

  @override
  bool updateShouldNotify(SettingsPickerValueTint oldWidget) => accent != oldWidget.accent;
}

/// [options] as a menu from [context]'s row with a check on [value] (iOS `Picker` in a `Form`: the menu style).
/// [title] is not shown (iOS picker menus have none).
Future<void> showSettingsChoices<T>(
  BuildContext context, {
  required String title,
  required List<PickerOption<T>> options,
  required T value,
  required ValueChanged<T> onChanged,
}) => showYorinMenu(context, alignEnd: true, [
  for (final (v, text) in options) YorinMenuAction(label: text, selected: v == value, onTap: () => onChanged(v)),
]);

/// A row with a minus and a plus: "Preload 6 pages" (`Stepper`). [min] and [max] are inclusive. The iOS 26
/// stepper: a 93 x 32 capsule, a hairline between its halves, bold minus and plus.
class SettingsStepperRow extends StatelessWidget implements SettingsRowLeading {
  const SettingsStepperRow({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.detail,
  });

  final String title;

  /// `Stepper { LabeledContent(title, value: detail) }`: the value in secondary text before the stepper.
  final String? detail;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  bool get hasIcon => false;

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: title,
    detail: detail,
    chevron: false,
    trailing: Padding(
      padding: const EdgeInsets.only(left: 8),
      child: SettingsStepper(
        canDecrement: value > min,
        canIncrement: value < max,
        onDecrement: () => onChanged((value - step).clamp(min, max)),
        onIncrement: () => onChanged((value + step).clamp(min, max)),
      ),
    ),
  );
}

/// The iOS 26 `Stepper` control on its own.
class SettingsStepper extends StatelessWidget {
  const SettingsStepper({
    super.key,
    required this.canDecrement,
    required this.canIncrement,
    required this.onDecrement,
    required this.onIncrement,
  });

  final bool canDecrement;
  final bool canIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget half(bool plus, bool enabled, VoidCallback onTap) => _StepperHalf(
      plus: plus,
      enabled: enabled,
      onTap: onTap,
      color: enabled ? palette.onSurface.withValues(alpha: 0.94) : palette.onSurface.withValues(alpha: 0.2),
    );
    return Container(
      width: 92.6,
      height: 32,
      decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.07), shape: const StadiumBorder()),
      child: Row(
        children: [
          Expanded(child: half(false, canDecrement, onDecrement)),
          Container(width: 1, height: 23.3, color: palette.onSurface.withValues(alpha: 0.15)),
          Expanded(child: half(true, canIncrement, onIncrement)),
        ],
      ),
    );
  }
}

class _StepperHalf extends StatefulWidget {
  const _StepperHalf({required this.plus, required this.enabled, required this.onTap, required this.color});

  final bool plus;
  final bool enabled;
  final VoidCallback onTap;
  final Color color;

  @override
  State<_StepperHalf> createState() => _StepperHalfState();
}

class _StepperHalfState extends State<_StepperHalf> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: widget.enabled,
    label: widget.plus ? context.l10n.settingsStepperIncrement : context.l10n.settingsStepperDecrement,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.enabled ? widget.onTap : null,
      child: Center(
        child: Opacity(
          opacity: _pressed ? 0.35 : 1,
          child: CustomPaint(size: const Size(13.3, 13.3), painter: _SignPainter(plus: widget.plus, color: widget.color)),
        ),
      ),
    ),
  );
}

class _SignPainter extends CustomPainter {
  const _SignPainter({required this.plus, required this.color});

  final bool plus;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final c = size.center(Offset.zero);
    canvas.drawLine(Offset(1, c.dy), Offset(size.width - 1, c.dy), paint);
    if (plus) canvas.drawLine(Offset(c.dx, 1), Offset(c.dx, size.height - 1), paint);
  }

  @override
  bool shouldRepaint(_SignPainter oldDelegate) => oldDelegate.plus != plus || oldDelegate.color != color;
}

/// `LabeledContent`: a title and a value, optionally opening a page.
class SettingsValueRow extends StatelessWidget implements SettingsRowLeading {
  const SettingsValueRow({super.key, required this.title, required this.value, this.onTap, this.icon, this.color});

  @override
  bool get hasIcon => icon != null;

  final String title;
  final String value;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;

  /// One element to VoiceOver, labelled by the title with [value] as its value (a button when it opens a page), as
  /// SwiftUI's `LabeledContent` and a `NavigationLink` around it are.
  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: onTap != null,
        label: title,
        value: value,
        onTap: onTap,
        excludeSemantics: true,
        child: SettingsRow(title: title, detail: value, onTap: onTap, icon: icon, color: color),
      );
}

/// A plain text button as a row (`Button("Clear cover cache")` in a `Form`): the accent colour, red when
/// [destructive], grey while [onTap] is null.
class SettingsButtonRow extends StatelessWidget implements SettingsRowLeading {
  const SettingsButtonRow({
    super.key,
    required this.title,
    required this.onTap,
    this.destructive = false,
    this.icon,
    this.color,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final VoidCallback? onTap;
  final bool destructive;
  final IconData? icon;
  final Color? color;
  final String? subtitle;
  final Widget? trailing;

  @override
  bool get hasIcon => icon != null;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final textColor = onTap == null
        ? CupertinoColors.tertiaryLabel.resolveFrom(context)
        : destructive
        ? CupertinoColors.systemRed.resolveFrom(context)
        : palette.readableAccent(settingsCardColor(context));
    // `Button(title, systemImage:)` in a Form: a plain symbol and the title, both in the tint.
    if (icon != null && subtitle == null && trailing == null) {
      return SettingsLabelRow(
        title: title,
        color: textColor,
        onTap: onTap,
        leading: Icon(icon, size: 21, color: textColor),
      );
    }
    return SettingsRow(
      title: title,
      titleColor: textColor,
      icon: icon,
      color: color,
      subtitle: subtitle,
      chevron: false,
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// A grey caption under a group's rows, for content that is not a row (a message after an action).
class SettingsMessage extends StatelessWidget {
  const SettingsMessage(this.text, {super.key, this.icon, this.error = false});

  final String text;
  final IconData? icon;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? CupertinoColors.systemRed.resolveFrom(context) : settingsSecondaryLabel(context);
    return SettingsFooter(text, color: color, leading: icon == null ? null : Icon(icon, size: 17, color: color));
  }
}

/// A confirmation dialog; true when the user confirmed ([destructive] makes the button red).
Future<bool> confirmSettingsAction(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  bool destructive = true,
}) async {
  final result = await showCupertinoDialog<bool>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(false), child: Text(dialog.l10n.commonCancel)),
        CupertinoDialogAction(
          isDestructiveAction: destructive,
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// A one-button alert.
Future<void> showSettingsAlert(BuildContext context, {required String title, String? message}) =>
    showCupertinoDialog<void>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(title),
        content: message == null ? null : Text(message),
        actions: [CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(), child: Text(dialog.l10n.commonOk))],
      ),
    );

/// A segmented `Picker` in a settings row (`.pickerStyle(.segmented)`): the iOS 26 control, a 32 pt capsule track
/// with a sliding capsule thumb, 14 pt labels. [inset] is the row's side inset (0 for a row with
/// `.listRowInsets(EdgeInsets())`, as the night mode picker).
class SettingsSegmented<T extends Object> extends StatelessWidget {
  const SettingsSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.inset = SettingsMetrics.inset,
  });

  final T value;
  final List<PickerOption<T>> options;
  final ValueChanged<T> onChanged;
  final double inset;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: SettingsMetrics.rowHeight,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Center(
        child: SegmentedCapsule<T>(value: value, options: options, onChanged: onChanged),
      ),
    ),
  );
}

/// The iOS 26 segmented control on its own.
class SegmentedCapsule<T extends Object> extends StatelessWidget {
  const SegmentedCapsule({super.key, required this.value, required this.options, required this.onChanged});

  final T value;
  final List<PickerOption<T>> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    final index = options.indexWhere((o) => o.$1 == value);
    final count = options.length;
    return Semantics(
      container: true,
      child: Container(
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: ShapeDecoration(
          color: dark ? const Color(0xFF323236) : palette.onSurface.withValues(alpha: 0.06),
          shape: const StadiumBorder(),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth / count;
            return Stack(
              children: [
                if (index >= 0)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    left: width * index,
                    top: 0,
                    bottom: 0,
                    width: width,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: dark ? const Color(0xFF6A6A70) : const Color(0xFFFFFFFF),
                        shape: const StadiumBorder(),
                        shadows: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
                      ),
                    ),
                  ),
                Row(
                  children: [
                    for (var i = 0; i < count; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == index,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(options[i].$1),
                            child: Center(
                              child: Text(
                                options[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: base.copyWith(
                                  fontSize: 13,
                                  fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                                  letterSpacing: -0.15,
                                  color: palette.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Rows for the reader's settings sheets and page, inside a [GroupedSection]: a label with a value that opens a
/// picker, a switch, a slider and a stepper (iOS `Picker`, `Toggle`, `Slider`, `Stepper` in a `Form`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';

/// Opens [options] as a menu from [context]'s widget (iOS `Picker` in a `Form`, the menu style) and returns the
/// pick; the current one is checked. [title] is not shown (iOS picker menus have none).
Future<T?> pickOne<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required String Function(T) titleOf,
  T? current,
}) =>
    showYorinPicker<T>(context, options: options, titleOf: titleOf, current: current, alignEnd: true);

class PickerRow<T> extends StatelessWidget {
  const PickerRow({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.titleOf,
    required this.onChanged,
    this.valueTitle,
  });

  final String label;
  final T value;
  final List<T> options;
  final String Function(T) titleOf;
  final ValueChanged<T> onChanged;

  /// What the row shows when it differs from [titleOf] (a "Default (Right to left)" value).
  final String? valueTitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      onTap: () async {
        final pick = await pickOne<T>(context, title: label, options: options, titleOf: titleOf, current: value);
        if (pick != null && pick != value) onChanged(pick);
      },
      child: Row(
        children: [
          Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(valueTitle ?? titleOf(value),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.primary)),
          ),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: palette.primary),
        ],
      ),
    );
  }
}

class ToggleRow extends StatelessWidget {
  const ToggleRow({super.key, required this.label, required this.value, required this.onChanged, this.subtitle});
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      minHeight: 44,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: IosType.body.copyWith(color: palette.onSurface)),
                if (subtitle != null)
                  Text(subtitle!, style: IosType.caption.copyWith(color: palette.secondaryText)),
              ],
            ),
          ),
          CupertinoSwitch(value: value, onChanged: onChanged, activeTrackColor: palette.primary),
        ],
      ),
    );
  }
}

class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.enabled = true,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PressableRow(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
              Text(valueLabel, style: IosType.subheadline.tabular.copyWith(color: palette.secondaryText)),
            ],
          ),
          CupertinoSlider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: palette.primary,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}

/// "Preload 6 pages" with a minus and a plus (iOS `Stepper`).
class StepperRow extends StatelessWidget {
  const StepperRow({super.key, required this.label, required this.onMinus, required this.onPlus});
  final String label;

  /// Null disables the button (the lower or upper limit).
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget button(IconData icon, String semantic, VoidCallback? onPressed) => Semantics(
          button: true,
          enabled: onPressed != null,
          label: semantic,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 34,
              child: Icon(icon, size: 20, color: palette.onSurface.withValues(alpha: onPressed == null ? 0.25 : 1)),
            ),
          ),
        );
    return PressableRow(
      child: Row(
        children: [
          Expanded(child: Text(label, style: IosType.body.copyWith(color: palette.onSurface))),
          Container(
            decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(9)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                button(CupertinoIcons.minus, context.l10n.readerStepperDecrease, onMinus),
                Container(width: 0.5, height: 18, color: palette.separator),
                button(CupertinoIcons.plus, context.l10n.readerStepperIncrease, onPlus),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

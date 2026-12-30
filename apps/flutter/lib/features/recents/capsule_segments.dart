/// The iOS 26 segmented picker (`Picker(...).pickerStyle(.segmented)`): a capsule track with a sliding white capsule
/// under the chosen segment, as on `design-reference/ios/recents`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';

class CapsuleSegments<T> extends StatelessWidget {
  const CapsuleSegments({
    super.key,
    required this.values,
    required this.selected,
    required this.titleOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) titleOf;
  final ValueChanged<T> onChanged;

  static const height = 32.0;
  static const inset = 2.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final index = values.indexOf(selected);
    return Semantics(
      container: true,
      child: Container(
        height: height,
        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: dark ? 0.12 : 0.06), shape: const StadiumBorder()),
        padding: const EdgeInsets.all(inset),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / values.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  left: width * (index < 0 ? 0 : index),
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: dark ? const Color(0xFF636366) : palette.card(dark: false),
                      shape: const StadiumBorder(),
                      shadows: [
                        BoxShadow(color: const Color(0xFF000000).withValues(alpha: dark ? 0 : 0.1), blurRadius: 6, offset: const Offset(0, 1)),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final value in values)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: value == selected,
                          label: titleOf(value),
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (value == selected) return;
                              HapticFeedback.selectionClick();
                              onChanged(value);
                            },
                            child: Center(
                              child: Text(
                                titleOf(value),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.subheadline.copyWith(
                                  fontSize: 14,
                                  color: palette.onSurface,
                                  fontWeight: value == selected ? FontWeight.w500 : FontWeight.w400,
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

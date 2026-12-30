/// The colour filter's colour well and picker (SwiftUI `ColorPicker`, UIKit's colour picker sheet): any colour from
/// the grid or the sliders, and its opacity. Changes apply live, as on iOS.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'reader_filters.dart';
import 'reader_settings_sheet.dart';

/// The round colour well; a tap opens the picker.
class FilterColourWell extends StatelessWidget {
  const FilterColourWell({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: context.l10n.readerFilterColour,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showFilterColourPicker(context, value: value, onChanged: onChanged),
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const SweepGradient(colors: [
                Color(0xFFFF3B30), Color(0xFFFFCC00), Color(0xFF34C759), Color(0xFF30B0C7), Color(0xFF007AFF), //
                Color(0xFFAF52DE), Color(0xFFFF3B30),
              ]),
            ),
            padding: const EdgeInsets.all(3),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: CupertinoColors.systemBackground.resolveFrom(context), width: 2),
                color: colorFromArgb(value),
              ),
            ),
          ),
        ),
      );
}

/// Opens the picker over the reader; [onChanged] hears every change.
Future<void> showFilterColourPicker(BuildContext context, {required int value, required ValueChanged<int> onChanged}) =>
    Navigator.of(context, rootNavigator: true).push(ReaderSheetRoute<void>(
      builder: (context) => _ColourPicker(value: value, onChanged: onChanged),
    ));

/// UIKit's colour grid: a row of greys, then 12 hues in 9 shades from dark to light.
abstract final class ColourGrid {
  static const columns = 12;
  static const rows = 10;

  static Color at(int row, int column) {
    if (row == 0) {
      final v = 1 - column / (columns - 1);
      return HSVColor.fromAHSV(1, 0, 0, v).toColor();
    }
    final hue = (column * 30 + 195) % 360.0;
    // Rows 1…9: deep and dark to pale.
    final shade = (row - 1) / 8;
    final saturation = shade < 0.5 ? 1.0 : 1 - (shade - 0.5) * 1.6;
    final brightness = shade < 0.5 ? 0.35 + shade * 1.3 : 1.0;
    return HSVColor.fromAHSV(1, hue.toDouble(), saturation.clamp(0.1, 1.0), brightness.clamp(0.0, 1.0)).toColor();
  }

  /// The colour with [alpha] (0…1) as stored ARGB.
  static int argb(Color colour, double alpha) =>
      ((alpha * 255).round().clamp(0, 255) << 24) | (colour.toARGB32() & 0xFFFFFF);
}

class _ColourPicker extends StatefulWidget {
  const _ColourPicker({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_ColourPicker> createState() => _ColourPickerState();
}

enum _Mode { grid, sliders }

class _ColourPickerState extends State<_ColourPicker> {
  late Color _colour = colorFromArgb(widget.value | 0xFF000000);
  late double _alpha = (widget.value >> 24 & 0xFF) / 255;
  var _mode = _Mode.grid;

  void _set({Color? colour, double? alpha}) {
    setState(() {
      _colour = colour ?? _colour;
      _alpha = alpha ?? _alpha;
    });
    widget.onChanged(ColourGrid.argb(_colour, _alpha));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final label = CupertinoColors.label.resolveFrom(context);
    Widget slider(String title, double value, ValueChanged<double> onChanged, {String? trailing}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title.toUpperCase(), style: IosType.footnote.semibold.copyWith(color: CupertinoColors.secondaryLabel.resolveFrom(context))),
            Row(children: [
              Expanded(child: CupertinoSlider(value: value, onChanged: onChanged)),
              SizedBox(
                width: 52,
                child: Text(trailing ?? '${(value * 255).round()}', textAlign: TextAlign.end, style: IosType.body.tabular.copyWith(color: label)),
              ),
            ]),
          ]),
        );
    return ReaderSheetScaffold(
      title: context.l10n.readerFilterColoursTitle,
      below: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: CupertinoSlidingSegmentedControl<_Mode>(
            groupValue: _mode,
            children: {_Mode.grid: Text(context.l10n.readerFilterColoursGrid), _Mode.sliders: Text(context.l10n.readerFilterColoursSliders)},
            onValueChanged: (m) => setState(() => _mode = m ?? _mode),
          ),
        ),
      ),
      child: ListView(
        controller: ReaderSheetScroll.of(context),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (_mode == _Mode.grid)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: AspectRatio(
                aspectRatio: ColourGrid.columns / ColourGrid.rows,
                child: Column(children: [
                  for (var r = 0; r < ColourGrid.rows; r++)
                    Expanded(
                      child: Row(children: [
                        for (var c = 0; c < ColourGrid.columns; c++)
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _set(colour: ColourGrid.at(r, c)),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: ColourGrid.at(r, c),
                                  border: ColourGrid.at(r, c).toARGB32() == _colour.toARGB32()
                                      ? Border.all(color: palette.onSurface, width: 3)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ),
                ]),
              ),
            )
          else ...[
            slider(context.l10n.readerFilterRed, _colour.r, (v) => _set(colour: _colour.withValues(red: v))),
            slider(context.l10n.readerFilterGreen, _colour.g, (v) => _set(colour: _colour.withValues(green: v))),
            slider(context.l10n.readerFilterBlue, _colour.b, (v) => _set(colour: _colour.withValues(blue: v))),
          ],
          const SizedBox(height: 16),
          slider(context.l10n.readerFilterOpacity, _alpha, (v) => _set(alpha: v), trailing: context.l10n.readerPercent((_alpha * 100).round())),
          const SizedBox(height: 12),
          Container(
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: _colour.withValues(alpha: _alpha),
              border: Border.all(color: CupertinoColors.separator.resolveFrom(context)),
            ),
          ),
        ],
      ),
    );
  }
}

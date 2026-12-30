/// A source's filters (iOS `FilterSheet`, J2K's `SourceFilterSheet`): Reset and Filter above the filters, each
/// editable in place; groups and sort lists expand. Filters are the script's own JSON (`{type, name, values,
/// state}`, Tachiyomi's filter kinds), so the edited list goes back to the source as it is.
library;

import 'package:cupertino_ui/cupertino_ui.dart';


import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/sheet_insets.dart';
import '../../l10n/l10n.dart';

export '../../sources/manga_source.dart' show FilterableSource;

/// A filter's kind in the JS spelling (`Select`, `CheckBox`, ...). Mihon's extension host spells them in lower case
/// (`select`, `checkbox`; `FilterJson`), with the same states, so both run through one sheet.
String? filterKind(Object? type) => switch (type) {
      'header' => 'Header',
      'separator' => 'Separator',
      'text' => 'Text',
      'checkbox' => 'CheckBox',
      'tristate' => 'TriState',
      'select' => 'Select',
      'sort' => 'Sort',
      'group' => 'Group',
      final String other => other,
      _ => null,
    };

/// Deep copy of a filter list, so edits never touch the source's cached defaults.
List<Object?> copyFilters(List<Object?> filters) => [for (final f in filters) _copy(f)];

Object? _copy(Object? value) => switch (value) {
      final Map<Object?, Object?> map => {for (final MapEntry(:key, :value) in map.entries) key as String: _copy(value)},
      final List<Object?> list => [for (final v in list) _copy(v)],
      _ => value,
    };

/// Whether any filter differs from [defaults] (the badge on the filter button).
bool filtersChanged(List<Object?> current, List<Object?> defaults) => '$current' != '$defaults';

/// Opens the sheet over [filters]; resolves to the edited list when Filter was tapped, null on Done or a swipe.
Future<List<Object?>?> showFilterSheet(
  BuildContext context, {
  required List<Object?> filters,
  required Future<List<Object?>> Function() defaults,
  ValueChanged<List<Object?>>? onClose,
}) =>
    // iOS: `.presentationDetents([.medium, .large])` with the grabber, dragged between sizes or down to close.
    showDetentSheet<List<Object?>>(
      context,
      builder: (sheet) => _FilterSheet(initial: copyFilters(filters), defaults: defaults, onClose: onClose),
    );

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial, required this.defaults, this.onClose});
  final List<Object?> initial;
  final Future<List<Object?>> Function() defaults;

  /// Gets the edited filters however the sheet closes (iOS binds it to the listing's filters).
  final ValueChanged<List<Object?>>? onClose;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late List<Object?> _filters = widget.initial;

  @override
  void dispose() {
    widget.onClose?.call(_filters);
    super.dispose();
  }

  Future<void> _reset() async {
    final fresh = copyFilters(await widget.defaults());
    if (mounted) setState(() => _filters = fresh);
  }

  @override
  Widget build(BuildContext context) {
    // iOS: an inline "Filter" with Reset and Filter over the Form.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
      // iOS 26 toolbar items (`.cancellationAction`, `.confirmationAction`): glass capsules on the sheet's toolbar.
      SheetToolbar(
        title: context.l10n.browseFilterTitle,
        leading: _ToolbarCapsule(label: context.l10n.browseFilterReset, onPressed: _reset),
        trailing: _ToolbarCapsule(label: context.l10n.browseFilterTitle, bold: true, onPressed: () => Navigator.of(context).pop(_filters)),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.only(top: Spacing.m, bottom: Spacing.xxl).plusBottomInset(context),
          children: [
            GroupedSection(
              children: [
                for (var i = 0; i < _filters.length; i++)
                  FilterRow(filter: (_filters[i]! as Map).cast<String, Object?>(), onChanged: () => setState(() {})),
              ],
            ),
          ],
        ),
      ),
      ],
    );
  }
}

/// One filter, edited in place (the map is changed, then [onChanged] rebuilds).
class FilterRow extends StatefulWidget {
  const FilterRow({super.key, required this.filter, required this.onChanged});
  final Map<String, Object?> filter;
  final VoidCallback onChanged;

  @override
  State<FilterRow> createState() => _FilterRowState();
}

class _FilterRowState extends State<FilterRow> {
  var _open = false;
  late final _text = TextEditingController(text: (widget.filter['state'] as String?) ?? '');

  /// iOS binds every row to the filters, so Reset redraws a text field from the new state; disclosure groups keep
  /// their open state (SwiftUI keeps the row's identity, its index).
  @override
  void didUpdateWidget(FilterRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.filter, widget.filter) || filterKind(widget.filter['type']) != 'Text') return;
    final state = widget.filter['state'];
    final text = state is String ? state : '';
    if (_text.text != text) _text.text = text;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Map<String, Object?> get f => widget.filter;
  String get _name => (f['name'] as String?) ?? '';
  List<String> get _values => [for (final v in (f['values'] as List<Object?>? ?? const [])) '$v'];

  void _set(Object? state) {
    f['state'] = state;
    widget.onChanged();
    setState(() {});
  }

  Widget _row(Widget child, {VoidCallback? onTap}) => PressableRow(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    final body = IosType.body.copyWith(color: palette.onSurface);
    final secondary = IosType.body.copyWith(color: palette.secondaryText);
    switch (filterKind(f['type'])) {
      case 'Header':
        return Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.m, Spacing.l, Spacing.xs),
          child: Text(_name, style: IosType.footnote.semibold.copyWith(color: palette.secondaryText)),
        );
      case 'Separator':
        return Container(height: 0.5, color: palette.separator);
      case 'Select':
        final values = _values;
        final index = ((f['state'] as num?)?.toInt() ?? 0).clamp(0, values.isEmpty ? 0 : values.length - 1);
        return _row(
          Row(children: [
            Expanded(child: Text(_name, style: body)),
            Text(values.isEmpty ? '' : values[index], style: secondary),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_up_chevron_down, size: 13, color: palette.secondaryText),
          ]),
          onTap: () => showYorinMenu(context, [for (var i = 0; i < values.length; i++) YorinMenuAction(label: values[i], selected: i == index, onTap: () { _set(i); })]),
        );
      case 'Text':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
          child: CupertinoTextField(
            controller: _text,
            placeholder: _name,
            autocorrect: false,
            onChanged: (text) => f['state'] = text,
            decoration: null,
            padding: EdgeInsets.zero,
            style: body,
          ),
        );
      case 'CheckBox':
        return _row(
          Row(children: [
            Expanded(child: Text(_name, style: body)),
            CupertinoSwitch(value: (f['state'] as bool?) ?? false, activeTrackColor: palette.primary, onChanged: _set),
          ]),
        );
      case 'TriState':
        final state = (f['state'] as num?)?.toInt() ?? 0;
        return _row(
          Semantics(
            value: state == 1 ? context.l10n.browseFilterIncluded : (state == 2 ? context.l10n.browseFilterExcluded : context.l10n.browseFilterIgnored),
            child: Row(children: [
              Icon(
                switch (state) { 1 => CupertinoIcons.checkmark_square_fill, 2 => CupertinoIcons.xmark_square_fill, _ => CupertinoIcons.square },
                color: state == 2 ? CupertinoColors.systemRed : (state == 1 ? accent : palette.secondaryText),
              ),
              const SizedBox(width: Spacing.m),
              Expanded(child: Text(_name, style: body)),
            ]),
          ),
          // iOS `FilterSheet`: a tri-state row cycles with no haptic.
          onTap: () => _set((state + 1) % 3),
        );
      case 'Group':
        final children = [for (final c in (f['state'] as List<Object?>? ?? const [])) (c! as Map).cast<String, Object?>()];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _row(
            Row(children: [
              Expanded(child: Text(_name, style: body)),
              // SwiftUI's `DisclosureGroup` chevron is in the accent.
              Icon(_open ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right, size: 14, color: accent),
            ]),
            onTap: () => setState(() => _open = !_open),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(left: Spacing.l),
              child: Column(children: [for (final c in children) FilterRow(filter: c, onChanged: widget.onChanged)]),
            ),
        ]);
      case 'Sort':
        final values = _values;
        final state = f['state'] as Map<Object?, Object?>?;
        final selected = (state?['index'] as num?)?.toInt();
        final ascending = (state?['ascending'] as bool?) ?? false;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _row(
            Row(children: [
              Expanded(child: Text(_name, style: body)),
              // SwiftUI's `DisclosureGroup` chevron is in the accent.
              Icon(_open ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right, size: 14, color: accent),
            ]),
            onTap: () => setState(() => _open = !_open),
          ),
          if (_open)
            for (var i = 0; i < values.length; i++)
              _row(
                Padding(
                  padding: const EdgeInsets.only(left: Spacing.l),
                  child: Row(children: [
                    Expanded(child: Text(values[i], style: body)),
                    if (selected == i) Icon(ascending ? CupertinoIcons.arrow_up : CupertinoIcons.arrow_down, size: 16, color: accent),
                  ]),
                ),
                // Tap to select it, tap again to flip the direction, as in J2K.
                onTap: () => _set({'index': i, 'ascending': selected == i ? !ascending : false}),
              ),
        ]);
      default:
        return const SizedBox.shrink();
    }
  }
}

/// A text toolbar item as iOS 26 draws it in a sheet: a neutral glass capsule, 44 high, the label in the accent.
class _ToolbarCapsule extends StatelessWidget {
  const _ToolbarCapsule({required this.label, required this.onPressed, this.bold = false});
  final String label;
  final VoidCallback onPressed;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          height: 44,
          child: LiquidGlass(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: (bold ? IosType.body.semibold : IosType.body).copyWith(color: palette.readableAccent(palette.background)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

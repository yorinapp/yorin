import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv_layout.dart';
import 'tv_section.dart';
import '../../l10n/l10n.dart';

/// The side menu (iOS `TVRootView.rail`): a slim column of icons that opens into a panel with names while it has
/// focus. Focusing an item shows its section; the centre button enters the page.
class TvRail extends StatelessWidget {
  const TvRail({
    super.key,
    required this.scope,
    required this.nodes,
    required this.sections,
    required this.current,
    required this.expanded,
    required this.onFocusChange,
    required this.onFocusItem,
    required this.onSelectItem,
  });

  final FocusScopeNode scope;
  final Map<TvSection, FocusNode> nodes;

  /// The sections shown: those whose mode is on.
  final List<TvSection> sections;
  final TvSection current;
  final bool expanded;
  final ValueChanged<bool> onFocusChange;
  final ValueChanged<TvSection> onFocusItem;
  final ValueChanged<TvSection> onSelectItem;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return Stack(
      children: [
        // A soft fade keeps the icons legible over the page while collapsed.
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: expanded ? 0 : 1,
            duration: TvMotion.rail,
            child: Container(
              width: layout.px(TvRailMetrics.fadeWidth),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [TvMetrics.background.withValues(alpha: 0.6), TvMetrics.background.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: layout.px(TvRailMetrics.leading))
              .add(EdgeInsets.symmetric(vertical: layout.px(TvMetrics.safeVertical))),
          child: FocusScope(
            node: scope,
            onFocusChange: onFocusChange,
            child: FocusTraversalGroup(child: _panel(layout)),
          ),
        ),
      ],
    );
  }

  Widget _panel(TvLayout layout) => AnimatedContainer(
    duration: TvMotion.rail,
    curve: TvMotion.railCurve,
    width: layout.px(expanded ? TvRailMetrics.expanded : TvRailMetrics.collapsed),
    padding: EdgeInsets.symmetric(horizontal: layout.px(TvRailMetrics.panelPadding)),
    decoration: BoxDecoration(
      color: TvMetrics.surface.withValues(alpha: expanded ? 1 : 0),
      borderRadius: BorderRadius.circular(layout.px(TvRailMetrics.panelRadius)),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF000000).withValues(alpha: expanded ? 0.5 : 0),
          blurRadius: layout.px(40),
          offset: Offset(layout.px(10), 0),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: layout.px(TvRailMetrics.rowSpacing),
      children: [
        _TvRailBrand(expanded: expanded),
        const Spacer(),
        for (final section in sections)
          _TvRailItem(
            section: section,
            node: nodes[section]!,
            current: section == current,
            expanded: expanded,
            onFocus: () => onFocusItem(section),
            onSelect: () => onSelectItem(section),
          ),
        const Spacer(),
      ],
    ),
  );
}

/// The 夜 mark, and the name beside it while the menu is open.
class _TvRailBrand extends StatelessWidget {
  const _TvRailBrand({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final style = TextStyle(fontSize: layout.px(TvRailMetrics.brand), fontWeight: FontWeight.bold);
    return _TvRailLine(
      expanded: expanded,
      leading: Text('夜', style: style.copyWith(color: YorinColors.accent)),
      label: Text('Yorin', style: style.copyWith(color: TvMetrics.text)),
    );
  }
}

/// A menu row: icon only, or icon and name when the menu is open. The focused row is a white pill with black
/// content; the current section keeps its accent colour.
class _TvRailItem extends StatefulWidget {
  const _TvRailItem({
    required this.section,
    required this.node,
    required this.current,
    required this.expanded,
    required this.onFocus,
    required this.onSelect,
  });

  final TvSection section;
  final FocusNode node;
  final bool current;
  final bool expanded;
  final VoidCallback onFocus;
  final VoidCallback onSelect;

  @override
  State<_TvRailItem> createState() => _TvRailItemState();
}

class _TvRailItemState extends State<_TvRailItem> {
  bool _focused = false;

  Color get _foreground {
    if (_focused) return const Color(0xFF000000);
    if (widget.current) return widget.section.accent;
    return TvMetrics.text.withValues(alpha: widget.expanded ? 0.9 : 0.75);
  }

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final color = _foreground;
    return Semantics(
      button: true,
      selected: widget.current,
      label: widget.section.title(context.l10n),
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onSelect())},
        child: Focus(
          focusNode: widget.node,
          onFocusChange: (focused) {
            setState(() => _focused = focused);
            if (focused) widget.onFocus();
          },
          child: GestureDetector(
            onTap: () {
              widget.node.requestFocus();
              widget.onSelect();
            },
            child: AnimatedContainer(
              duration: TvMotion.focus,
              curve: TvMotion.focusCurve,
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: const Color(0xFFFFFFFF).withValues(alpha: _focused ? 0.95 : 0),
                shadows: [
                  BoxShadow(
                    color: const Color(0xFF000000).withValues(alpha: _focused ? 0.35 : 0),
                    blurRadius: layout.px(14),
                    offset: Offset(0, layout.px(8)),
                  ),
                ],
              ),
              child: _TvRailLine(
                expanded: widget.expanded,
                leading: Icon(widget.section.icon, size: layout.px(TvRailMetrics.iconGlyph), color: color),
                label: Text(
                  widget.section.title(context.l10n),
                  maxLines: 1,
                  style: TextStyle(fontSize: layout.px(TvRailMetrics.body), fontWeight: FontWeight.w500, color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One 80-point row of the menu: a 56-point leading box and, when open, a label that fades in. The label is laid
/// out at full width and clipped, so the row never overflows while the panel animates.
class _TvRailLine extends StatelessWidget {
  const _TvRailLine({required this.expanded, required this.leading, required this.label});

  final bool expanded;
  final Widget leading;
  final Widget label;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    return SizedBox(
      height: layout.px(TvRailMetrics.row),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: 0,
          maxWidth: double.infinity,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: layout.px(TvRailMetrics.pillPadding)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: layout.px(16),
              children: [
                SizedBox(
                  width: layout.px(TvRailMetrics.icon),
                  child: Center(child: leading),
                ),
                AnimatedOpacity(opacity: expanded ? 1 : 0, duration: TvMotion.rail, child: label),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

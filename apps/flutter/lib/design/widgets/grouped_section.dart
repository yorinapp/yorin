import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens.dart';
import 'dpad_focus.dart';
import 'ios_type.dart';
import 'palette_extras.dart';

/// An inset grouped list section (`List { Section { } header: { } }` with `.insetGrouped`): an uppercase caption
/// header, rows on a rounded card, hairline separators inset from the leading edge.
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    super.key,
    this.header,
    this.headerTrailing,
    required this.children,
    this.separatorIndent = Spacing.l,
    this.footer,
  });

  final String? header;

  /// The grey text under the card (a `Section`'s `footer:`).
  final String? footer;

  /// A button at the header's end (iOS "Hide", "One list").
  final Widget? headerTrailing;
  final List<Widget> children;

  /// Where separators start, so they line up with the row's text rather than its icon.
  final double separatorIndent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.xs, 6),
              child: Row(
                children: [
                  Expanded(child: SectionHeaderText(header!)),
                  ?headerTrailing,
                ],
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(10)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: EdgeInsetsDirectional.only(start: separatorIndent),
                        child: Container(height: 0.5, color: palette.separator),
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.l, 7, Spacing.l, 0),
              child: Text(footer!, style: IosType.footnote.copyWith(color: palette.secondaryText, letterSpacing: -0.08)),
            ),
        ],
      ),
    );
  }
}

/// [GroupedSection] for long lists (a title's chapters can run into the thousands): the same card and separators,
/// but rows are built lazily as they scroll into view.
class SliverGroupedList extends StatelessWidget {
  const SliverGroupedList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.separatorIndent = Spacing.l,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double separatorIndent;

  static const _radius = Radius.circular(10);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.xl),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: palette.card(dark: context.isDark),
          borderRadius: const BorderRadius.all(_radius),
        ),
        sliver: SliverList.separated(
          itemCount: itemCount,
          separatorBuilder: (context, _) => Padding(
            padding: EdgeInsetsDirectional.only(start: separatorIndent),
            child: Container(height: 0.5, color: palette.separator),
          ),
          // The first and last rows clip their pressed highlight to the card's corners.
          itemBuilder: (context, index) => ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: index == 0 ? _radius : Radius.zero,
              bottom: index == itemCount - 1 ? _radius : Radius.zero,
            ),
            child: itemBuilder(context, index),
          ),
        ),
      ),
    );
  }
}

/// The section header style of the iOS source lists: caption, semibold, tracked, uppercase, secondary.
class SectionHeaderText extends StatelessWidget {
  const SectionHeaderText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: IosType.caption.semibold.copyWith(letterSpacing: 0.7, color: context.palette.secondaryText),
        ),
      );
}

/// A tappable row that highlights while pressed, as a `List` row does.
class PressableRow extends StatefulWidget {
  const PressableRow({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
    this.minHeight = 44,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double minHeight;

  @override
  State<PressableRow> createState() => _PressableRowState();
}

class _PressableRowState extends State<PressableRow> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: enabled,
      child: DpadFocus(
        onSelect: widget.onTap,
        radius: 0,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        child: ColoredBox(
          color: _pressed ? context.palette.onSurface.withValues(alpha: 0.08) : const Color(0x00000000),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: widget.minHeight),
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
      ),
    );
  }
}

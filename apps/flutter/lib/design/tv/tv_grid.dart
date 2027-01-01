import 'package:cupertino_ui/cupertino_ui.dart';

import '../tokens.dart';
import 'tv_indexed_focus.dart';
import 'tv_layout.dart';

/// A poster grid for the remote (`TVTheme.gridColumns`, 5): arrows move by cell, Down onto a short last row lands on
/// its last card, and arrows off the grid (Left of the first column, Up from the first row) go to what is beyond it.
class TvGrid extends StatefulWidget {
  const TvGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.columns = TvMetrics.gridColumns,
    this.childAspectRatio = TvMetrics.posterWidth / TvMetrics.posterHeight,
    this.spacing,
    this.padding,
    this.footer,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final int columns;

  /// Width over height of a cell; defaults to a 300 × 450 poster.
  final double childAspectRatio;

  /// The gap between cells; defaults to `TVTheme.cardGap` (40).
  final double? spacing;

  /// Defaults to the safe margins at the top, right and bottom; the shell already insets the left.
  final EdgeInsets? padding;

  /// Scrolls in after the last row.
  final Widget? footer;

  @override
  State<TvGrid> createState() => _TvGridState();
}

class _TvGridState extends State<TvGrid> with TvIndexedFocus<TvGrid> {
  double _rowExtent = 0;

  @override
  int? neighbour(int from, TraversalDirection direction) {
    final columns = widget.columns;
    final count = widget.itemCount;
    final column = from % columns;
    switch (direction) {
      case TraversalDirection.left:
        return column > 0 ? from - 1 : null;
      case TraversalDirection.right:
        return column < columns - 1 && from + 1 < count ? from + 1 : null;
      case TraversalDirection.up:
        return from - columns >= 0 ? from - columns : null;
      case TraversalDirection.down:
        if (from + columns < count) return from + columns;
        final lastRow = (count - 1) ~/ columns;
        return from ~/ columns < lastRow ? count - 1 : null;
    }
  }

  @override
  double offsetOf(int index) => (index ~/ widget.columns) * _rowExtent;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final spacing = widget.spacing ?? layout.px(TvRailMetrics.cardGap);
    final padding = widget.padding ??
        EdgeInsets.fromLTRB(layout.px(24), layout.px(TvMetrics.safeVertical), layout.px(TvMetrics.safeHorizontal),
            layout.px(TvMetrics.safeVertical));
    return traversal(
      LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - padding.horizontal - spacing * (widget.columns - 1);
          _rowExtent = width / widget.columns / widget.childAspectRatio + spacing;
          return CustomScrollView(
            controller: scrollController,
            clipBehavior: Clip.none,
            slivers: [
              SliverPadding(
                padding: widget.footer == null ? padding : padding.copyWith(bottom: 0),
                sliver: SliverGrid.builder(
                  itemCount: widget.itemCount,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: widget.columns,
                    mainAxisSpacing: spacing,
                    crossAxisSpacing: spacing,
                    childAspectRatio: widget.childAspectRatio,
                  ),
                  itemBuilder: (context, index) => slot(index, widget.itemBuilder(context, index)),
                ),
              ),
              if (widget.footer != null)
                SliverPadding(
                  padding: padding.copyWith(top: 0),
                  sliver: SliverToBoxAdapter(child: widget.footer),
                ),
            ],
          );
        },
      ),
    );
  }
}

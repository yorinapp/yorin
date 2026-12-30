import 'package:cupertino_ui/cupertino_ui.dart';

import 'tv_indexed_focus.dart';
import 'tv_layout.dart';

/// A horizontal shelf of cards for the remote: Left and Right move one card, scrolling just enough to show it;
/// Up and Down leave the row; Left on the first card goes to whatever is left of the row (the side menu).
class TvRow extends StatefulWidget {
  const TvRow({
    super.key,
    required this.itemCount,
    required this.itemWidth,
    required this.height,
    required this.itemBuilder,
    this.spacing,
    this.padding,
    this.initialIndex = 0,
  });

  final int itemCount;

  /// The card the row starts scrolled to.
  final int initialIndex;

  /// The width of one card in logical pixels (use [TvLayout.px] for tvOS sizes).
  final double itemWidth;

  /// The height of the row, cards included.
  final double height;

  /// Builds one card; it should contain a focusable, usually a TvFocusable.
  final IndexedWidgetBuilder itemBuilder;

  /// The gap between cards; defaults to `TVTheme.cardGap` (40).
  final double? spacing;

  /// Defaults to room for the focus lift, and the safe margin on the right.
  final EdgeInsets? padding;

  @override
  State<TvRow> createState() => _TvRowState();
}

class _TvRowState extends State<TvRow> with TvIndexedFocus<TvRow> {
  late double _spacing;
  late EdgeInsets _padding;

  @override
  void initState() {
    super.initState();
    if (widget.initialIndex > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scrollController.hasClients) return;
        final target = offsetOf(widget.initialIndex.clamp(0, widget.itemCount - 1));
        scrollController.jumpTo(target.clamp(0, scrollController.position.maxScrollExtent));
      });
    }
  }

  @override
  int? neighbour(int from, TraversalDirection direction) => switch (direction) {
        TraversalDirection.left => from > 0 ? from - 1 : null,
        TraversalDirection.right => from + 1 < widget.itemCount ? from + 1 : null,
        _ => null,
      };

  @override
  double offsetOf(int index) => index * (widget.itemWidth + _spacing);

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    _spacing = widget.spacing ?? layout.px(TvRailMetrics.cardGap);
    _padding = widget.padding ??
        EdgeInsets.fromLTRB(layout.px(24), layout.px(24), layout.px(80), layout.px(24));
    return traversal(
      SizedBox(
        height: widget.height,
        child: ListView.builder(
          controller: scrollController,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: _padding,
          itemCount: widget.itemCount,
          itemExtent: widget.itemWidth + _spacing,
          itemBuilder: (context, index) => Padding(
            padding: EdgeInsets.only(right: _spacing),
            child: slot(index, widget.itemBuilder(context, index)),
          ),
        ),
      ),
    );
  }
}

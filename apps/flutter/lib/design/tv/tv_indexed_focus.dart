import 'package:collection/collection.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

/// D-pad traversal by index for a lazily built row or grid, where geometric traversal fails: the next card may not
/// be built yet. Each item sits in a slot; arrows move by index, scroll the target in if it is not built, and hand
/// any arrow that leaves the list to the [DirectionalFocusIntent] action above (the page, or the TV shell).
mixin TvIndexedFocus<T extends StatefulWidget> on State<T> {
  final ScrollController scrollController = ScrollController();
  final Map<int, FocusNode> _slots = {};
  int _focused = 0;

  /// The index the arrow leads to from [from], or null when it leaves the list.
  int? neighbour(int from, TraversalDirection direction);

  /// The scroll offset that brings [index] to the start of the viewport, before clamping.
  double offsetOf(int index);

  /// The index of the item that has focus, or had it last.
  int get focusedIndex => _focused;

  @override
  void dispose() {
    for (final node in _slots.values) {
      node.dispose();
    }
    scrollController.dispose();
    super.dispose();
  }

  /// Wraps the item at [index] so its focus is tracked.
  Widget slot(int index, Widget child) => Focus(
        focusNode: _slots.putIfAbsent(
          index,
          () => FocusNode(debugLabel: 'TvSlot $index', canRequestFocus: false, skipTraversal: true),
        ),
        onFocusChange: (has) {
          if (has) _focused = index;
        },
        child: child,
      );

  /// The arrow handling: wrap the list with it.
  Widget traversal(Widget child) => FocusTraversalGroup(
        child: Actions(
          actions: {DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: _onDirection)},
          child: child,
        ),
      );

  Object? _onDirection(DirectionalFocusIntent intent) {
    final target = neighbour(_focused, intent.direction);
    if (target == null) {
      // Leaves the list: the action above this widget decides (a page's own traversal, or the shell's menu).
      return Actions.maybeInvoke(context, intent);
    }
    focusIndex(target);
    return null;
  }

  FocusNode? _focusableIn(int index) {
    final slot = _slots[index];
    if (slot == null || slot.context == null) return null;
    return slot.traversalDescendants.firstOrNull;
  }

  /// Focuses the item at [index], scrolling it in first when it is not built.
  void focusIndex(int index) {
    final node = _focusableIn(index);
    if (node != null) {
      node.requestFocus();
      return;
    }
    if (!scrollController.hasClients) return;
    final position = scrollController.position;
    scrollController.jumpTo(offsetOf(index).clamp(position.minScrollExtent, position.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusableIn(index)?.requestFocus();
    });
  }
}

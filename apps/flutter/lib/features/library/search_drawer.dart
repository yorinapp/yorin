import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';

import '../../app/shell_navigation.dart';

/// iOS `.searchable` in the navigation bar drawer, around a search field at the top of a scroll view (the Library's
/// "Search library", Books' "Search novels"): it fades as it scrolls under the bar, snaps fully shown or fully hidden
/// when a scroll ends part way, and once it has collapsed a tab re-tap or status bar tap scrolls to just past it, so
/// the list's top comes back with the field still hidden ([ShellNavigation.scrollTopTargets]). Pulling the list down
/// to the field's top shows it again.
class LibrarySearchDrawer extends StatefulWidget {
  const LibrarySearchDrawer({super.key, required this.child});

  final Widget child;

  @override
  State<LibrarySearchDrawer> createState() => LibrarySearchDrawerState();
}

class LibrarySearchDrawerState extends State<LibrarySearchDrawer> {
  ScrollPosition? _position;

  /// Whether the field has scrolled fully away and stays hidden on a scroll to the top.
  bool collapsed = false;
  double _opacity = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (identical(position, _position)) return;
    _detach();
    _position = position;
    if (position != null) {
      position.addListener(_onScroll);
      position.isScrollingNotifier.addListener(_onScrollingChanged);
      ShellNavigation.scrollTopTargets[position] = scrollTopTarget;
    }
  }

  void _detach() {
    final old = _position;
    if (old == null) return;
    old.removeListener(_onScroll);
    old.isScrollingNotifier.removeListener(_onScrollingChanged);
    if (ShellNavigation.scrollTopTargets[old] == scrollTopTarget) ShellNavigation.scrollTopTargets[old] = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  /// The scroll offsets at which the field's top, and its bottom, reach the top of the viewport.
  (double, double)? get range {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return null;
    final start = viewport.getOffsetToReveal(box, 0).offset;
    return (start, start + box.size.height);
  }

  /// A re-tap's target: just past the field once it has collapsed and sits at the list's top; else the start.
  double? scrollTopTarget() {
    final position = _position;
    final r = range;
    if (!collapsed || position == null || r == null) return null;
    // Under a large title (Books) iOS brings the title back with the drawer hidden; here the title sits above the
    // field in the list, so only a field at the list's very top lands collapsed.
    if (r.$1 > position.minScrollExtent + 0.5) return null;
    return r.$2.clamp(position.minScrollExtent, position.maxScrollExtent);
  }

  void _onScroll() {
    final position = _position;
    final r = range;
    if (position == null || r == null) return;
    final (start, end) = r;
    final pixels = position.pixels;
    if (pixels >= end - 0.5) {
      collapsed = true;
    } else if (pixels <= start + 0.5) {
      collapsed = false;
    }
    final height = end - start;
    final opacity = height <= 0 ? 1.0 : (1 - (pixels - start) / height).clamp(0.0, 1.0);
    if ((opacity - _opacity).abs() > 0.01 || (opacity != _opacity && (opacity == 0 || opacity == 1))) {
      setState(() => _opacity = opacity);
    }
  }

  /// When a scroll ends with the field part way under the bar, it snaps to whichever side is nearer.
  void _onScrollingChanged() {
    final position = _position;
    if (position == null || position.isScrollingNotifier.value) return;
    final r = range;
    if (r == null) return;
    final target = snapTarget(position.pixels, r.$1, r.$2);
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_position, position) || !position.hasPixels || position.isScrollingNotifier.value) return;
      position.animateTo(target.clamp(position.minScrollExtent, position.maxScrollExtent), duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  /// Where a scroll that ended at [pixels] snaps for a field between [start] and [end]; null when it is not part way.
  static double? snapTarget(double pixels, double start, double end) {
    if (pixels <= start + 0.5 || pixels >= end - 0.5) return null;
    return pixels - start < (end - start) / 2 ? start : end;
  }

  @override
  Widget build(BuildContext context) => Opacity(opacity: _opacity, child: widget.child);
}

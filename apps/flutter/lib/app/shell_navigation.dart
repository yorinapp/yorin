/// What the shell does to a tab's stack that `TabView` and UIKit do on iOS: find the page on top, pop the stack to
/// its root on a re-tap of the selected tab, and scroll the page's list to the top on a re-tap at the root or a tap
/// on the status bar.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';

/// The name of a page pushed inside a tab that hides the tab bar, as `.toolbar(.hidden, for: .tabBar)` does (the
/// WebView, the migration pages): `YorinPageRoute(settings: const RouteSettings(name: tabBarHiddenRouteName))`.
const tabBarHiddenRouteName = 'yorin.tabBarHidden';

abstract final class ShellNavigation {
  /// The selected tab's navigator, set by the phone shell; null without a shell (tests, the TV shell).
  static NavigatorState? Function()? activeBranchNavigator;

  /// The navigator whose page is on screen: [root] while it shows a page over the tabs, else the selected tab's.
  static NavigatorState? frontNavigator(NavigatorState? root) {
    if (root == null) return activeBranchNavigator?.call();
    final top = topRoute(root);
    if (top != null && !top.isFirst) return root;
    return activeBranchNavigator?.call() ?? root;
  }

  /// The stack a page opened from [context] goes on, as a SwiftUI `Route` goes on the selected tab's
  /// `NavigationStack` (`RootView.TabRoot`): [context]'s own navigator (a tab's, or a sheet's `RoutedStack`), except
  /// from a sheet or popup over the tabs, where it is the selected tab's (the tab bar stays, a re-tap pops it, and
  /// the tab keeps it). From a full-screen page over the tabs (the reader), that page's navigator.
  static NavigatorState tabNavigator(BuildContext context) {
    final navigator = Navigator.of(context);
    final root = Navigator.maybeOf(context, rootNavigator: true);
    if (!identical(navigator, root)) return navigator;
    final route = ModalRoute.of(context);
    if (route is PageRoute && route.opaque && !route.isFirst && route is! CupertinoSheetRoute) return navigator;
    final branch = activeBranchNavigator?.call();
    return branch != null && branch.mounted ? branch : navigator;
  }

  /// The route on top of [navigator] (pageless routes included).
  static Route<dynamic>? topRoute(NavigatorState navigator) {
    Route<dynamic>? top;
    // `popUntil` asks the predicate about the top route first; answering true stops it without popping.
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  /// Whether [navigator] shows its first page (a tab at its root).
  static bool atRoot(NavigatorState navigator) => topRoute(navigator)?.isFirst ?? true;

  /// Where a re-tap scrolls a list to when that is not its start: the Library's search field, a navigation bar
  /// drawer on iOS, stays collapsed once it was (`LibrarySearchDrawer`). Null answers fall back to the start.
  static final scrollTopTargets = Expando<double? Function()>('scrollTopTarget');

  /// Scrolls the main list of the page on top of [navigator] to the top, as a re-tap of the selected tab at its root
  /// or a status bar tap does on iOS (which also brings back the large title). False when the page has none.
  static bool scrollToTop(NavigatorState navigator) {
    final route = topRoute(navigator);
    final context = route is ModalRoute ? route.subtreeContext : navigator.context;
    if (context == null) return false;
    final position = mainScrollPosition(context);
    if (position == null) return false;
    final target = scrollTopTargets[position]?.call() ?? position.minScrollExtent;
    if (position.pixels <= target) return true;
    // Timing as `CupertinoPageScaffold`'s status bar tap (eyeballed from iOS).
    position.animateTo(
      target,
      duration: const Duration(milliseconds: 500),
      curve: Curves.linearToEaseOut,
    );
    return true;
  }

  /// The page's main vertical scroll view under [context]: the outermost vertical [Scrollable] that is on screen
  /// (hit-testable at its centre, which leaves out the hidden children of an `IndexedStack` or `Offstage`), else the
  /// first one found. Inner lists of an outer scroll view are not looked at.
  static ScrollPosition? mainScrollPosition(BuildContext context) {
    final candidates = <ScrollableState>[];
    void visit(Element element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        if (axisDirectionToAxis(state.axisDirection) == Axis.vertical) {
          candidates.add(state);
          return;
        }
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    if (candidates.isEmpty) return null;
    for (final state in candidates) {
      if (_onScreen(state.context)) return state.position;
    }
    // A list in mid-fling ignores hits: the first one found.
    return candidates.first.position;
  }

  static bool _onScreen(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return false;
    final view = View.maybeOf(context);
    if (view == null) return false;
    final centre = box.localToGlobal(box.size.center(Offset.zero));
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, centre, view.viewId);
    for (final entry in result.path) {
      if (identical(entry.target, box)) return true;
    }
    return false;
  }
}

/// The status bar tap, app-wide: scrolls the front page's main list to the top, as UIKit does for every `List` and
/// `ScrollView` (`CupertinoPageScaffold` alone reaches only pages that use the primary scroll controller).
class StatusBarScrollToTop extends StatefulWidget {
  const StatusBarScrollToTop({super.key, required this.rootNavigator, required this.child});

  final GlobalKey<NavigatorState> rootNavigator;
  final Widget child;

  @override
  State<StatusBarScrollToTop> createState() => _StatusBarScrollToTopState();
}

class _StatusBarScrollToTopState extends State<StatusBarScrollToTop> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void handleStatusBarTap() {
    final navigator = ShellNavigation.frontNavigator(widget.rootNavigator.currentState);
    if (navigator != null) ShellNavigation.scrollToTop(navigator);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

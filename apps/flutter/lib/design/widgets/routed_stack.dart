/// iOS `RoutedStack` (`Routes.swift`): a sheet's own navigation stack, so the pages a sheet opens push inside the
/// sheet instead of onto the tab behind it.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../app/content_back_swipe.dart';
import 'page_sheet.dart';

/// A navigator of its own for a sheet's content. `Navigator.of(context).push` from [child] (or any page it opens)
/// slides in inside the sheet with the back swipe; the system back pops that stack first, then closes the sheet.
/// A root page closes the whole sheet with [RoutedStack.close] (its Done).
class RoutedStack extends StatefulWidget {
  const RoutedStack({super.key, required this.child});

  final Widget child;

  /// Presents [builder] as a page sheet (`.sheet { RoutedStack { … } }`) over the whole app.
  static Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) =>
      showPageSheet<T>(context, (_) => RoutedStack(child: Builder(builder: builder)));

  /// Whether [context] is inside a [RoutedStack].
  static bool isIn(BuildContext context) => context.findAncestorStateOfType<_RoutedStackState>() != null;

  /// A sheet's Done: closes the sheet holding [context] when it is a [RoutedStack], else pops [context]'s page.
  static void close<T>(BuildContext context, [T? result]) {
    final stack = context.findAncestorStateOfType<_RoutedStackState>();
    if (stack == null) {
      Navigator.of(context).pop(result);
      return;
    }
    Navigator.of(stack.context).pop<T>(result);
  }

  @override
  State<RoutedStack> createState() => _RoutedStackState();
}

class _RoutedStackState extends State<RoutedStack> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    onPopWithResult: (_) => _navigator.currentState?.maybePop(),
    // A page pushed in the sheet swipes back from anywhere in its content, as a tab's pages do (iOS 26).
    child: ContentBackSwipe(
      rootNavigator: _navigator,
      nested: true,
      // Heroes stay with the outer navigator's pages.
      child: HeroControllerScope.none(
        child: Navigator(
          key: _navigator,
          onGenerateInitialRoutes: (_, _) => [
            _RootRoute(builder: (_) => widget.child, onPop: (result) => Navigator.of(context).pop(result)),
          ],
        ),
      ),
    ),
  );
}

/// The stack's first page. It never pops inside the stack (that would leave it empty): `Navigator.pop` on it closes
/// the sheet instead, so a page written for a tab (its Done calling `Navigator.of(context).pop()`) works unchanged.
class _RootRoute extends CupertinoPageRoute<Object?> {
  _RootRoute({required super.builder, required this.onPop});

  final ValueChanged<Object?> onPop;

  // Not calling super: it would complete the route, which stays.
  @override
  // ignore: must_call_super
  bool didPop(Object? result) {
    // After this pop has finished, so the outer navigator is not locked.
    WidgetsBinding.instance.addPostFrameCallback((_) => onPop(result));
    return false;
  }
}

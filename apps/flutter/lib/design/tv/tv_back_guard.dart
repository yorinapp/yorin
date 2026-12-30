import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';

/// What the remote's Back does on a TV screen, walking out one level at a time (Android `TvRootScreen`): a pushed
/// page closes first, then focus goes from the page to the menu, from the menu to Home, and from Home out of the app.
enum TvBackStep { popPage, toMenu, toHome, exit }

TvBackStep tvBackStep({required bool pageCanPop, required bool inMenu, required bool atHome}) {
  if (pageCanPop) return TvBackStep.popPage;
  if (!inMenu) return TvBackStep.toMenu;
  if (!atHome) return TvBackStep.toHome;
  return TvBackStep.exit;
}

/// Catches the system Back (the remote's Back button) before the router. [onBack] returns true when it handled the
/// press; false lets the router pop a page or, at the root, leave the app.
class TvBackGuard extends StatelessWidget {
  const TvBackGuard({super.key, required this.onBack, required this.child});

  final bool Function() onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Router.maybeOf(context) == null) return child;
    return BackButtonListener(onBackButtonPressed: () => SynchronousFuture(onBack()), child: child);
  }
}

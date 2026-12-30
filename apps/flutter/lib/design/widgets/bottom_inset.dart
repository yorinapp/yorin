/// Room for what covers the bottom of the screen: the home indicator and, on a tab, the floating tab bar (the shell
/// adds the bar's height to `MediaQuery.padding.bottom`, see `NativeTabBarScaffold`). On iOS content scrolls under the
/// glass bar but its end stays reachable; every page-level scroll view ends with this inset.
///
/// `ListView` and `GridView` without a `padding:` add it by themselves; with one, use [BottomInsetPadding]; a
/// `CustomScrollView` ends with [SliverBottomInset]; a button pinned to the bottom sits in a `SafeArea` or above
/// [bottomInsetOf].
library;

import 'package:flutter/widgets.dart';

/// The bottom inset at [context]: the home indicator, plus the tab bar on a tab.
double bottomInsetOf(BuildContext context) => MediaQuery.paddingOf(context).bottom;

extension BottomInsetPadding on EdgeInsets {
  /// This padding with the bottom inset added to its bottom.
  EdgeInsets plusBottomInset(BuildContext context) => copyWith(bottom: bottom + bottomInsetOf(context));
}

/// The last sliver of a page's `CustomScrollView`: the bottom inset plus [extra].
class SliverBottomInset extends StatelessWidget {
  const SliverBottomInset({super.key, this.extra = 0});

  final double extra;

  @override
  Widget build(BuildContext context) => SliverPadding(padding: EdgeInsets.only(bottom: bottomInsetOf(context) + extra));
}

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import 'bottom_inset.dart';
import 'yorin_nav_bar.dart';

/// A tab's root page: a collapsing large title (iOS `.navigationBarTitleDisplayMode(.large)`) over [slivers].
class LargeTitlePage extends StatelessWidget {
  const LargeTitlePage({super.key, required this.title, this.trailing, required this.slivers, this.controller});

  final String title;
  final Widget? trailing;
  final List<Widget> slivers;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: CustomScrollView(
        controller: controller,
        slivers: [
          YorinSliverNavigationBar(largeTitle: Text(title), trailing: trailing),
          ...slivers,
          const SliverBottomInset(extra: 24),
        ],
      ),
    );
  }
}

/// A pushed page with an inline title (iOS `.navigationBarTitleDisplayMode(.inline)`).
class InlineTitlePage extends StatelessWidget {
  const InlineTitlePage({super.key, required this.title, this.titleWidget, this.trailing, required this.child, this.transparentBar = false});

  final String title;

  /// Drawn instead of [title] (a title with a control beside it).
  final Widget? titleWidget;
  final Widget? trailing;
  final Widget child;

  /// For pages that draw under the bar (the details backdrop).
  final bool transparentBar;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: titleWidget ?? Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: trailing,
        backgroundColor: transparentBar ? palette.background.withValues(alpha: 0) : null,
      ),
      child: child,
    );
  }
}

import '../settings_split.dart' show pushOnSettingsDetail;
import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import 'settings_group.dart';
import '../../../design/widgets/yorin_page_route.dart';

/// A settings sub-page: an inline title and a grouped list (`Form` with `.navigationBarTitleDisplayMode(.inline)`
/// and `.themedBackground()` on iOS).
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.children,
    this.largeTitle = false,
    this.trailing,
    this.firstGap = 0,
    this.systemColors = false,
    this.systemBackground = false,
  });

  final String title;
  final List<Widget> children;

  /// `.navigationBarTitleDisplayMode(.large)`: a large title that collapses into the bar as the list scrolls.
  final bool largeTitle;

  /// A toolbar button (large-title pages only), drawn as a glass circle.
  final Widget? trailing;

  /// Under a large title: from the title to the first section.
  final double firstGap;

  /// A `List` or `Form` without `.themedBackground()` and `.themedRows()`: the system grouped background and cells
  /// whatever the theme (Send to TV).
  final bool systemColors;

  /// Without `.themedBackground()` only: the system grouped background behind themed rows (Settings › Discord).
  final bool systemBackground;

  @override
  Widget build(BuildContext context) {
    final page = _page(context);
    return systemColors ? SettingsSystemColors(child: page) : page;
  }

  Widget _page(BuildContext context) {
    final palette = context.palette;
    final background = systemColors || systemBackground
        ? CupertinoColors.systemGroupedBackground.resolveFrom(context)
        : palette.background;
    if (largeTitle) {
      return CupertinoPageScaffold(
        backgroundColor: background,
        child: CustomScrollView(
          slivers: [
            YorinSliverNavigationBar(largeTitle: Text(title), trailing: trailing),
            SliverList(
              delegate: SliverChildListDelegate([
                for (var i = 0; i < children.length; i++)
                  i == 0 ? SettingsFirstSection(gap: firstGap, headerGap: firstGap, child: children[i]) : children[i],
              ]),
            ),
            const SliverBottomInset(extra: 32),
          ],
        ),
      );
    }
    return CupertinoPageScaffold(
      backgroundColor: background,
      // iOS 26 inline bar: no fill, only the scroll-edge effect once the list scrolls under it.
      navigationBar: YorinNavigationBar(middle: Text(title)),
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
          children: [
            for (var i = 0; i < children.length; i++) i == 0 ? SettingsFirstSection(child: children[i]) : children[i],
          ],
        ),
      ),
    );
  }
}

/// Pushes [page] onto the Settings tab's own stack, as `NavigationLink` does.
Future<void> pushSettingsPage(BuildContext context, String title, Widget page) {
  final route = YorinPageRoute<void>(title: title, builder: (_) => page);
  // On a tablet the list's taps fill the split's right pane instead.
  return pushOnSettingsDetail(context, title, route) ?? Navigator.of(context).push(route);
}

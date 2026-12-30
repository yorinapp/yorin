/// iOS `browseAccent(_:base:)`: Modern Browse and Customize in a media mode wear the mode's accent (anime pink,
/// Movies & TV purple); Manga and Books keep the theme.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../library/library_modes.dart';
import '../media_show/show/show_info.dart' show ShowKind;

class BrowseAccent extends StatelessWidget {
  const BrowseAccent({super.key, required this.mode, required this.child});
  final LibraryMode mode;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kind = switch (mode) {
      LibraryMode.anime => ShowKind.anime,
      LibraryMode.moviesTV => ShowKind.tv,
      _ => null,
    };
    if (kind == null) return child;
    final palette = context.palette;
    return YorinTheme(
      palette: Palette(
        primary: kind.accent,
        secondary: kind.accent,
        onPrimary: kind.onAccent,
        background: palette.background,
        onSurface: palette.onSurface,
      ),
      dark: context.isDark,
      child: CupertinoTheme(
        data: CupertinoTheme.of(context).copyWith(primaryColor: kind.accent, primaryContrastingColor: kind.onAccent),
        child: child,
      ),
    );
  }
}

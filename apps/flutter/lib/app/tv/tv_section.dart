import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/tokens.dart';
import '../../features/library/library_modes.dart' show LibraryMode;
import '../../l10n/l10n.dart';

/// The side menu's sections, in the order of Android TV's `TvSection` (and iOS `TVSection`). [branch] is the shell
/// branch a section shows (0 Library, 2 Browse, 4 Settings: the phone screens, as on Android); the others are TV
/// pages of `features/tv` and have none. [mode] is the mode whose switch (Settings > Modes) hides the section.
enum TvSection {
  home(CupertinoIcons.compass_fill),
  search(CupertinoIcons.search),
  library(CupertinoIcons.square_stack_fill, branch: 0),
  anime(CupertinoIcons.play_rectangle_fill, accent: _pink, mode: LibraryMode.anime),
  moviesTV(CupertinoIcons.film_fill, accent: _purple, mode: LibraryMode.moviesTV),
  manga(CupertinoIcons.book_fill, mode: LibraryMode.manga),
  sources(CupertinoIcons.globe, branch: 2),
  settings(CupertinoIcons.gear_alt_fill, branch: 4);

  const TvSection(this.icon, {this.branch, this.accent = YorinColors.accent, this.mode});

  /// The section's name in the side menu.
  String title(L10n l10n) => switch (this) {
        home => l10n.coreTvHome,
        search => l10n.coreTabSearch,
        library => l10n.coreTabLibrary,
        anime => l10n.coreModeAnime,
        moviesTV => l10n.coreModeMoviesTv,
        manga => l10n.coreModeManga,
        sources => l10n.coreTvSources,
        settings => l10n.coreTabSettings,
      };
  final IconData icon;
  final int? branch;

  /// Anime and Movies & TV keep their mode's colour (`MediaMode.tint` on iOS); the rest the app accent.
  final Color accent;
  final LibraryMode? mode;

  /// Whether the section is a TV page of this app rather than a phone screen in a shell branch. Library is one (Android
  /// `TvLibraryPage`) though it keeps its branch, which a deep link into Library still selects.
  bool get isTvPage => branch == null || this == library;

  /// The first section that shows [branch]: where a deep link into a branch lands in the menu. Recents opens Home
  /// and the phone Search tab opens TV Search.
  static TvSection? forBranch(int branch) {
    for (final section in values) {
      if (section.branch == branch) return section;
    }
    return switch (branch) {
      1 => home,
      3 => search,
      _ => null,
    };
  }
}

// The dark-appearance system pink and purple (tvOS is always dark). CupertinoColors.systemPink is a dynamic colour
// whose plain value is the light one, which `withValues` and an unresolved paint would use.
const _pink = Color(0xFFFF375F);
const _purple = Color(0xFFBF5AF2);

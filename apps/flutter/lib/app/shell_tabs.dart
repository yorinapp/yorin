/// The shell's tabs as iOS `RootView.Tab` and `ShellPreferences`: which tabs the bar shows (Search can be turned
/// off), the tab the app opens on, and how a bar position maps to the router's branch (the router always has the
/// five branches; the bar shows only the visible ones, as `TabView` with `ForEach(preferences.visibleTabs)`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'routes.dart';

/// Why the library database could not be opened (the app then runs on an empty in-memory one); null when it
/// opened. Bootstrap overrides it (iOS `AppModel.startupError`).
final startupErrorProvider = Provider<String?>((ref) => null);

enum RootTab {
  library(Routes.library),
  recents(Routes.recents),
  browse(Routes.browse),
  search(Routes.search),
  settings(Routes.settings);

  const RootTab(this.location);

  /// The tab's root location in the router.
  final String location;

  /// The router branch holding this tab's stack (`StatefulShellRoute` branches are in this order).
  int get branch => index;

  /// `RootView.Tab.startable`: the tabs that can be the starting screen.
  static const startable = [library, recents, browse, search];

  /// `ShellPreferences.visibleTabs`: every tab, less Search when the Search tab is off.
  static List<RootTab> visible({required bool showSearch}) => [
    for (final tab in values)
      if (tab != search || showSearch) tab,
  ];

  /// `ShellPreferences.startingRootTab`: the `starting_tab` preference (its raw value is the tab's index), falling
  /// back to the Library for an unknown index or a hidden tab.
  static RootTab starting(int startingTab, {required bool showSearch}) {
    final tab = startingTab >= 0 && startingTab < values.length ? values[startingTab] : library;
    return visible(showSearch: showSearch).contains(tab) ? tab : library;
  }
}

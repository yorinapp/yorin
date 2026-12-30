import '../features/settings/tablet_settings.dart' show SettingsRoot;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/settings/setting_keys.dart';
import '../data/settings/settings_providers.dart';
import '../design/widgets/back_title.dart' show BackTitleObserver;
import '../design/widgets/yorin_menu.dart' show yorinMenuRouteName;
import '../features/browse/browse_routes.dart';
import '../features/downloads/downloads_routes.dart';
import '../features/media_show/media_show_routes.dart';
import '../features/novels/books/books_platform.dart' show booksRouteBuilders;
import '../features/novels/novels_routes.dart';
import '../features/novels/reader/novel_reader_screen.dart' show novelReaderBuilder;
import '../features/library/library_screen.dart';
import '../features/player/player_routes.dart';
import '../features/reader/reader_routes.dart';
import '../features/recents/recents_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_keys.dart';
import 'mode_crossfade.dart';
import 'routes.dart';
import 'shell.dart';
import 'shell_navigation.dart' show tabBarHiddenRouteName;
import 'shell_tabs.dart';
import 'social_features.dart';
import '../design/widgets/yorin_page_route.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// How many pages cover the tabs (reader, player, full-screen sheets). The native iPhone tab bar is a UIKit view
/// over Flutter, so the shell hides it while this is above zero.
final coveringRoutes = ValueNotifier<int>(0);

/// How many alerts are up. iOS dims the tab bar under an alert rather than taking it away, so the shell dims the
/// native bar for these instead of hiding it.
final dimmingRoutes = ValueNotifier<int>(0);

/// How many sheets and popups are up over the tabs (on the root navigator). Under a SwiftUI `.sheet` the tab bar stays,
/// behind the dim (scaled back with the page under a page sheet). The Flutter-drawn bar does the same, since these
/// draw over it; the native UIKit bar sits above all of Flutter and would cover the sheet's bottom, so the shell
/// hides that one for them.
final sheetRoutes = ValueNotifier<int>(0);

/// The Library tab's navigator, for pages the Library opens inside its tab without a `BuildContext` (Downloads).
final libraryNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'library');

/// Counts the routes that cover the tab bar. go_router reports every tab's navigator to this observer too
/// (`notifyRootObserver`), so it tells them apart: on the root navigator (above the tabs) every page and modal
/// covers; inside a tab only what iOS presents over the tab bar does (sheets, full-screen covers, popups), while a
/// plain push, as SwiftUI's `NavigationLink`, keeps the bar, as on iOS (details, every Settings page, Downloads).
class CoveringRoutesObserver extends NavigatorObserver {
  final _counted = <Route<dynamic>>{};
  final _dimming = <Route<dynamic>>{};
  final _sheets = <Route<dynamic>>{};

  /// A sheet or popup presented over the whole app (the root navigator): drawn over the shell, tab bar included.
  bool _isSheet(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      previousRoute != null &&
      identical(route.navigator, navigator) &&
      route.settings.name != yorinMenuRouteName &&
      (route is PopupRoute || route is CupertinoSheetRoute);

  /// A centred alert (`showCupertinoDialog`): the bar stays, dimmed, as under a SwiftUI `.alert`.
  static bool isAlert(Route<dynamic> route) => route is CupertinoDialogRoute;

  // Menus drawn by Flutter (off iOS) leave the bar alone, as the system menus do.
  bool _covers(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name == yorinMenuRouteName) return false;
    // The first page of a navigator is a tab's root (or the tabs themselves), not something over them.
    if (previousRoute == null) return false;
    if (route is PopupRoute) return true;
    if (route is! PageRoute) return false;
    if (identical(route.navigator, navigator)) return true;
    if (route.settings.name == tabBarHiddenRouteName) return true;
    return route.fullscreenDialog || !route.opaque;
  }

  /// The pages inside a tab that hide the bar (`.toolbar(.hidden, for: .tabBar)`). As in SwiftUI, one hides the bar
  /// only while it is the tab's top page: a plain page pushed over it (the migration results over the batch
  /// migration) brings the bar back, and popping back to it hides the bar again.
  final _hidingPages = <Route<dynamic>>{};

  /// For each bar-hiding page with a page over it, that page.
  final _over = <Route<dynamic>, Route<dynamic>>{};

  bool _isHidingPage(Route<dynamic> route) =>
      route.settings.name == tabBarHiddenRouteName && route is PageRoute && !identical(route.navigator, navigator);

  void _cover(Route<dynamic> route) {
    if (_counted.add(route)) coveringRoutes.value++;
  }

  void _uncover(Route<dynamic> route) {
    if (_counted.remove(route)) coveringRoutes.value--;
  }

  void _add(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (isAlert(route)) {
      if (_dimming.add(route)) dimmingRoutes.value++;
      return;
    }
    if (_isSheet(route, previousRoute)) {
      if (_sheets.add(route)) sheetRoutes.value++;
      return;
    }
    // A page pushed over a bar-hiding page: that page no longer decides (popups and menus leave it as it is).
    if (route is PageRoute && previousRoute != null && _hidingPages.contains(previousRoute)) {
      _over[previousRoute] = route;
      _uncover(previousRoute);
    }
    if (_covers(route, previousRoute)) {
      if (_isHidingPage(route)) _hidingPages.add(route);
      _cover(route);
    }
  }

  void _drop(Route<dynamic>? route) {
    if (route == null) return;
    if (_dimming.remove(route)) dimmingRoutes.value--;
    if (_sheets.remove(route)) sheetRoutes.value--;
    _hidingPages.remove(route);
    _over.remove(route);
    _uncover(route);
    // The page it was over is on top again: a bar-hiding page hides the bar again.
    final under = [
      for (final e in _over.entries)
        if (identical(e.value, route)) e.key,
    ];
    for (final page in under) {
      _over.remove(page);
      if (_hidingPages.contains(page)) _cover(page);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _add(route, previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    // The new page takes the old one's place, covering the bar when the old one did.
    final covered = oldRoute != null && _counted.contains(oldRoute);
    // A page over a bar-hiding page replaced: the new one is over it now.
    if (newRoute != null) {
      for (final e in _over.entries.toList()) {
        if (identical(e.value, oldRoute)) _over[e.key] = newRoute;
      }
    }
    _drop(oldRoute);
    if (covered && newRoute != null) {
      if (_isHidingPage(newRoute)) _hidingPages.add(newRoute);
      _cover(newRoute);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _drop(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _drop(route);
}

/// Tabs as on iOS (`RootView.Tab`): Library, Recents, Browse, Search, Settings. Each keeps its own stack, like a
/// SwiftUI `NavigationStack` per tab; the reader and player cover the tabs.
final routerProvider = Provider<GoRouter>((ref) {
  final social = ref.watch(socialFeaturesProvider);
  // J2K's starting screen, applied once per launch (iOS `RootView.onAppear` with `startingRootTab`). Bootstrap opens
  // the settings store before the first frame, so it is read here synchronously.
  final store = ref.read(settingsStoreProvider).value;
  final starting = store == null
      ? RootTab.library
      : RootTab.starting(store.get(SettingKeys.startingTab), showSearch: store.get(AppSettingKeys.showSearchTab));
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: starting.location,
    observers: [CoveringRoutesObserver(), BackTitleObserver()],
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            navigatorKey: libraryNavigatorKey,
            routes: [
              GoRoute(
                path: Routes.library,
                pageBuilder: (c, s) => const YorinPage(child: ModeCrossfade(child: LibraryScreen())),
                // The Friends build's pages (Arena, Cards), as `/library/<name>`.
                routes: social?.routes() ?? const [],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.recents,
                pageBuilder: (c, s) => const YorinPage(child: ModeCrossfade(child: RecentsScreen())),
              ),
            ],
          ),
          StatefulShellBranch(routes: [browseRoute()]),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.search,
                pageBuilder: (c, s) => YorinPage(
                  child: ModeCrossfade(child: SearchScreen(initialQuery: s.uri.queryParameters['q'])),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                pageBuilder: (c, s) => const YorinPage(child: SettingsRoot()),
              ),
            ],
          ),
        ],
      ),
      readerRoute(rootNavigatorKey),
      playerRoute(rootNavigatorKey),
      ...downloadsRoutes(rootNavigatorKey),
      ...mediaShowRoutes(rootNavigatorKey),
      ...novelRoutes(rootNavigatorKey, builders: booksRouteBuilders.with_(reader: novelReaderBuilder)),
    ],
  );
});

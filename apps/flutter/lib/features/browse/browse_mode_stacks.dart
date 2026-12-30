/// The Browse tab's stack per mode, as iOS `ModePathStore` (`RootView`'s `.onChange(of: modes.mode)`): switching
/// mode shows the new mode's own Browse stack (its Browse root the first time) and keeps the old one for when you
/// switch back. A switch made while Browse is in the background applies when the Browse tab is next opened.
library;

import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../library/library_modes.dart';

class BrowseModeStacks {
  BrowseModeStacks._();

  static final instance = BrowseModeStacks._();

  /// The Browse tab's branch in the shell (`shellTabs`).
  static const branch = 2;

  GoRouter? _router;
  final _saved = <LibraryMode, RouteMatchList>{};

  /// The Browse branch's stack as last shown.
  RouteMatchList? _shown;

  /// A mode switch happened while Browse was in the background: the stack to open ([_restore], or the root when
  /// null) the next time the tab is selected.
  bool _pending = false;
  RouteMatchList? _restore;

  /// Starts following [router]'s locations (idempotent; the Browse root calls it).
  void attach(GoRouter router) {
    if (identical(_router, router)) return;
    _router?.routerDelegate.removeListener(_onLocation);
    _router = router;
    router.routerDelegate.addListener(_onLocation);
    _onLocation();
  }

  void _onLocation() {
    final config = _router?.routerDelegate.currentConfiguration;
    if (config == null || config.isEmpty) return;
    final path = config.uri.path;
    if (path == Routes.browse || path.startsWith('${Routes.browse}/')) {
      _shown = config;
      _pending = false;
      _restore = null;
    }
  }

  /// The mode changed from [from] to [to]; [browseShown] when the Browse tab is the one on screen.
  void modeChanged({required LibraryMode from, required LibraryMode to, required bool browseShown}) {
    final router = _router;
    if (router == null || from == to) return;
    // What Browse holds for [from]: a switch still waiting for the tab means the stack it would open.
    final current = _pending ? _restore : _shown;
    if (current != null && current.uri.path != Routes.browse) {
      _saved[from] = current;
    } else {
      _saved.remove(from);
    }
    final next = _saved[to];
    if (browseShown) {
      _pending = false;
      _restore = null;
      next == null ? router.go(Routes.browse) : router.restore(next);
    } else {
      _pending = true;
      _restore = next;
    }
  }

  /// For the tab bar, on selecting Browse: opens the stack a background mode switch chose. False when there is
  /// none (select the tab as usual).
  bool openPending() {
    final router = _router;
    if (!_pending || router == null) return false;
    final next = _restore;
    _pending = false;
    _restore = null;
    next == null ? router.go(Routes.browse) : router.restore(next);
    return true;
  }
}

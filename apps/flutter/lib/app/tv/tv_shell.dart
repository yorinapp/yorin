import 'package:collection/collection.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design/tokens.dart';
import '../../design/tv/tv.dart';
import '../../features/library/library_modes.dart' show modeProvider;
import '../../features/search/media_search_service.dart' show searchModesProvider;
import '../../features/search/search_logic.dart' show SearchScope;
import '../../features/tv/tv_rules.dart';
import '../../features/tv/tv_state.dart' show tvSectionsProvider;
import 'tv_pages.dart';
import 'tv_rail.dart';
import 'tv_section.dart';

/// The app on a TV (Android `TvRootScreen`, iOS `TVRootView`): the side menu beside full-screen pages for the remote.
/// Home, Search, Anime, Movies & TV and Manga are TV pages (`features/tv`); Library, Sources and Settings show their
/// shell branch, as phone screens right of the menu, as on Android. A section whose mode is off leaves the menu.
///
/// The remote: Left from a page's leftmost item goes into the menu on the current section; Right from the menu goes
/// back into the page where the user was. Back walks out a level at a time ([tvBackStep]).
class TvShell extends ConsumerStatefulWidget {
  const TvShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<TvShell> createState() => _TvShellState();
}

class _TvShellState extends ConsumerState<TvShell> {
  TvSection _section = TvSection.home;

  /// The section whose page the user last went into (not merely passed on the menu): Search opens on its scope.
  TvSection _lastEntered = TvSection.home;
  SearchScope? _searchScope;
  bool _menuFocused = false;
  final _railScope = FocusScopeNode(debugLabel: 'TvRail', directionalTraversalEdgeBehavior: TraversalEdgeBehavior.stop);
  final _railNodes = {for (final s in TvSection.values) s: FocusNode(debugLabel: 'TvRail ${s.name}')};
  final _pageScopes = {
    for (final s in TvSection.values.where((s) => s.isTvPage))
      s: FocusScopeNode(debugLabel: 'TvPage ${s.name}', directionalTraversalEdgeBehavior: TraversalEdgeBehavior.stop),
  };

  @override
  void initState() {
    super.initState();
    // A TV opens on Home, in its page when it has something to focus, else in the menu.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _select(TvSection.home);
      _enterPage(orMenu: true);
    });
  }

  @override
  void didUpdateWidget(TvShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A deep link into another branch: the menu follows.
    final index = widget.shell.currentIndex;
    if (index != oldWidget.shell.currentIndex && _section.branch != index) {
      _section = TvSection.forBranch(index) ?? _section;
    }
  }

  @override
  void dispose() {
    _railScope.dispose();
    for (final node in [..._railNodes.values, ..._pageScopes.values]) {
      node.dispose();
    }
    super.dispose();
  }

  /// Where Search opens: the scope of the section the user came from, never All; it keeps its scope while the user is
  /// already in Search.
  SearchScope get _scopeForSearch =>
      _searchScope ??= TvRules.searchScopeOnEnter(
        from: _lastEntered,
        appMode: ref.read(modeProvider).mode,
        modesOn: ref.read(searchModesProvider),
      );

  void _select(TvSection section) {
    if (section == TvSection.search && _section != TvSection.search && !TvRules.reselects(current: _lastEntered, pressed: section)) {
      _searchScope = null;
    }
    if (section != _section) setState(() => _section = section);
    final branch = section.branch;
    if (branch != null && branch != widget.shell.currentIndex) widget.shell.goBranch(branch);
  }

  /// Focusing a menu item shows its section. A branch shown for the first time builds a navigator whose first
  /// route takes focus for itself; the menu keeps it, since the user is still moving along the menu.
  void _focusItem(TvSection section) {
    _select(section);
    void keep(int frames) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _section != section) return;
        if (FocusManager.instance.primaryFocus is FocusScopeNode && !_railScope.hasFocus) {
          _railNodes[section]!.requestFocus();
        } else if (frames > 0) {
          keep(frames - 1);
        }
      });
    }

    keep(3);
  }

  void _toMenu() => _railNodes[_section]!.requestFocus();

  /// The navigator of the section's branch, if it has one.
  NavigatorState? get _navigator {
    final branch = _section.isTvPage ? null : _section.branch;
    return branch == null ? null : widget.shell.route.branches[branch].navigatorKey.currentState;
  }

  /// Where focus goes in the page: the item focused last, else its first focusable.
  FocusNode? _pageTarget() {
    final FocusNode? root = _pageScopes[_section] ?? _navigator?.focusNode;
    if (root == null) return null;
    final scope = root is FocusScopeNode
        ? root
        : root.children.whereType<FocusScopeNode>().lastWhereOrNull((s) => s.context != null);
    if (scope == null) return root.traversalDescendants.firstWhereOrNull((n) => n is! FocusScopeNode);
    var last = scope.focusedChild;
    while (last is FocusScopeNode && last.focusedChild != null) {
      last = last.focusedChild;
    }
    if (last != null && last is! FocusScopeNode && last.context != null && last.canRequestFocus) return last;
    return scope.traversalDescendants.firstWhereOrNull((n) => n is! FocusScopeNode);
  }

  /// Focuses the page; a page just switched to may need a few frames to build its focusables.
  void _enterPage({bool orMenu = false, int frames = 10}) {
    _lastEntered = _section;
    final target = _pageTarget();
    if (target != null) {
      target.requestFocus();
      return;
    }
    if (frames > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _enterPage(orMenu: orMenu, frames: frames - 1);
      });
      WidgetsBinding.instance.scheduleFrame();
    } else if (orMenu) {
      _toMenu();
    }
  }

  Object? _onDirection(DirectionalFocusIntent intent) {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) {
      _toMenu();
      return null;
    }
    if (_railScope.hasFocus) {
      if (intent.direction == TraversalDirection.right) {
        _enterPage();
      } else if (intent.direction != TraversalDirection.left) {
        focus.focusInDirection(intent.direction);
      }
      return null;
    }
    final moved = focus.focusInDirection(intent.direction);
    // Left off the page's edge always reaches the menu, on the current section.
    if (intent.direction == TraversalDirection.left && (!moved || _railScope.hasFocus)) {
      _toMenu();
    } else if (!moved && focus is FocusScopeNode) {
      // Nothing in the page has focus (a page just closed, or a link changed the branch): any arrow finds it again.
      _enterPage(orMenu: true);
    }
    return null;
  }

  bool _onBack() {
    final root = Navigator.maybeOf(context, rootNavigator: true);
    final step = tvBackStep(
      pageCanPop: (root?.canPop() ?? false) || (!_menuFocused && (_navigator?.canPop() ?? false)),
      inMenu: _menuFocused,
      atHome: _section == TvSection.home,
    );
    switch (step) {
      case TvBackStep.popPage:
      case TvBackStep.exit:
        return false;
      case TvBackStep.toMenu:
        _toMenu();
      case TvBackStep.toHome:
        _select(TvSection.home);
        _railNodes[TvSection.home]!.requestFocus();
    }
    return true;
  }

  SearchScope _scopeForSearchOr(TvSection section) => section == TvSection.search ? _scopeForSearch : SearchScope.all;

  @override
  Widget build(BuildContext context) {
    final layout = TvLayout.of(context);
    final sections = ref.watch(tvSectionsProvider);
    // A mode switched off while its page shows: back to Home.
    if (!sections.contains(_section)) {
      final home = TvSection.home;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _select(home);
      });
    }
    final page = _section.isTvPage ? ref.watch(tvPageBuilderProvider)(_section, _scopeForSearchOr(_section)) : null;
    final tvPage = page != null;
    return TvBackGuard(
      onBack: _onBack,
      child: TvShortcuts(
        child: Actions(
          actions: {DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(onInvoke: _onDirection)},
          child: ColoredBox(
            color: TvMetrics.background,
            child: Stack(
              children: [
                Positioned.fill(
                  left: layout.contentInset,
                  child: TvAccent(
                    color: _section.accent,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ExcludeFocus(
                            excluding: tvPage,
                            child: Offstage(
                              offstage: tvPage,
                              child: TickerMode(enabled: !tvPage, child: widget.shell),
                            ),
                          ),
                        ),
                        if (tvPage)
                          Positioned.fill(
                            child: FocusScope(
                              node: _pageScopes[_section]!,
                              child: KeyedSubtree(key: ValueKey(_section), child: page),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // The open menu dims the page behind it.
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _menuFocused ? 0.45 : 0,
                      duration: TvMotion.rail,
                      child: const ColoredBox(color: Color(0xFF000000)),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: TvRail(
                    scope: _railScope,
                    nodes: _railNodes,
                    sections: sections,
                    current: _section,
                    expanded: _menuFocused,
                    onFocusChange: (focused) => setState(() => _menuFocused = focused),
                    onFocusItem: _focusItem,
                    onSelectItem: (section) {
                      _select(section);
                      _enterPage();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

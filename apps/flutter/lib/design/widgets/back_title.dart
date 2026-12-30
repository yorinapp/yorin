/// The back button's accessibility label, as UIKit gives it: the previous page's title ("Settings" on a Settings
/// page), "Back" when that page has none. The bars register their page's title ([BackTitles.register]) and
/// [BackTitleObserver] remembers which page each page was pushed from.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../l10n/l10n.dart';

/// Page titles and the pages they were pushed from.
abstract final class BackTitles {
  static final _titles = Expando<String>('backTitle');
  static final _resolved = Expando<String>('backLabel');
  static final _previous = <Route<dynamic>, Route<dynamic>?>{};

  /// The label when the previous page has no title ("Back", in the device's language).
  static String get fallback => currentL10n().coreBack;

  /// Records [title] as [route]'s title (a bar's inline or large title).
  static void register(Route<dynamic>? route, String? title) {
    if (route == null || title == null || title.isEmpty) return;
    _titles[route] = title;
  }

  /// The pages under [route] on its navigator, nearest first, with their titles ([fallback] for an untitled one):
  /// what the back button's long press offers to jump back to, as UIKit's back menu.
  static List<(Route<dynamic>, String)> history(Route<dynamic>? route, {String? fallback}) {
    fallback ??= BackTitles.fallback;
    final navigator = route?.navigator;
    if (route == null || navigator == null) return const [];
    final pages = <(Route<dynamic>, String)>[];
    var previous = _previous[route];
    final seen = <Route<dynamic>>{};
    while (previous != null && seen.add(previous)) {
      if (!identical(previous.navigator, navigator)) break;
      if (previous is PageRoute) pages.add((previous, _titles[previous] ?? fallback));
      previous = _previous[previous];
    }
    return pages;
  }

  /// The title a bar shows, when it is plain text.
  static String? titleOf(Widget? widget) => widget is Text ? (widget.data ?? widget.textSpan?.toPlainText()) : null;

  /// The back button label of [route]: the title of the page under it. A page pushed over the tabs (on the root
  /// navigator) takes the title of the visible tab's top page, as on iOS where it is pushed in that tab's stack.
  static String labelFor(Route<dynamic>? route, {String? fallback}) {
    fallback ??= BackTitles.fallback;
    if (route == null) return fallback;
    final cached = _resolved[route];
    if (cached != null) return cached;
    var previous = _previous[route];
    while (previous != null && previous is! PageRoute) {
      previous = _previous[previous];
    }
    if (previous == null) return fallback;
    final title = _titles[previous] ?? _nestedTitle(previous);
    if (title == null) return fallback;
    _resolved[route] = title;
    return title;
  }

  /// The title of the visible top page of a navigator nested in [route] (the tabs).
  static String? _nestedTitle(Route<dynamic> route) {
    final outer = route.navigator;
    if (outer == null) return null;
    for (final candidate in _previous.keys) {
      final navigator = candidate.navigator;
      if (navigator == null || identical(navigator, outer) || !candidate.isCurrent || !navigator.mounted) continue;
      final title = _titles[candidate];
      if (title == null) continue;
      final context = navigator.context;
      if (!TickerMode.getValuesNotifier(context).value.enabled) continue;
      if (!identical(context.findAncestorStateOfType<NavigatorState>(), outer)) continue;
      return title;
    }
    return null;
  }
}

/// Remembers which page each page was pushed from, for [BackTitles.labelFor]. go_router hands it every tab's
/// navigator too.
class BackTitleObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => BackTitles._previous[route] = previousRoute;

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute == null) return;
    BackTitles._previous[newRoute] = oldRoute == null ? null : BackTitles._previous.remove(oldRoute);
    if (oldRoute != null) _repoint(oldRoute, newRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => BackTitles._previous.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // The page above the removed one now sits on the one below it.
    _repoint(route, BackTitles._previous.remove(route));
  }

  static void _repoint(Route<dynamic> from, Route<dynamic>? to) {
    for (final entry in BackTitles._previous.entries.toList()) {
      if (!identical(entry.value, from)) continue;
      BackTitles._previous[entry.key] = to;
      BackTitles._resolved[entry.key] = null;
    }
  }
}

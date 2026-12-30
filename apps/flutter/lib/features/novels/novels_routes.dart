/// The Novels routes: the paths and arguments every part of the Books feature targets (the title page, a source's
/// listing, Manage sources, and the reader, Project Gutenberg and book servers that the other parts build), and the
/// routes of this part. The reader and Books parts plug their screens in through [NovelRouteBuilders], so this file
/// imports none of them.
library;

import '../sources/source_group_rows.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell_navigation.dart' show ShellNavigation;
import '../../design/widgets/states.dart';
import '../sources/sources_catalog.dart' show SourcesTab;
import '../sources/sources_settings_screen.dart';
import 'browse/novel_source_browse.dart';
import 'details/novel_detail_screen.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// Opens a novel's title page on the current tab's stack, as iOS pushes `NovelDetailView` on the tab's
/// `NavigationStack`: the floating tab bar stays.
void pushNovelDetails(BuildContext context, int novelId) {
  Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => NovelDetailScreen(novelId: novelId)));
}

/// The page a Novels [location] opens on a tab (iOS `Route.novel`, `.novelSource`, `.novelSources`, `.bookServer`,
/// `.gutenberg`, `Routes.swift:102-107`), or null for a location that is not one (the reader covers the tabs).
WidgetBuilder? novelTabPage(String location) {
  final segments = Uri.parse(location).pathSegments;
  if (segments.isEmpty) return null;
  final builders = NovelRouteBuilders.current;
  int? id() => segments.length == 2 ? int.tryParse(segments[1]) : null;
  switch (segments.first) {
    case 'novel':
      final novelId = id();
      return novelId == null ? null : (_) => NovelDetailScreen(novelId: novelId);
    case 'novel-sources' when segments.length == 1:
      return (_) => const SourcesSettingsScreen(jump: SourcesTab.novels);
    case 'novel-source':
      final sourceId = id();
      return sourceId == null ? null : (_) => SwitchingSource(sourceId: sourceId, builder: (id) => NovelSourceBrowseScreen(sourceId: id));
    case 'novel-gutenberg' when segments.length == 1:
      final gutenberg = builders.gutenberg;
      return gutenberg == null ? null : (context) => gutenberg(context);
    case 'novel-server':
      final sourceId = id();
      final server = builders.bookServer;
      return sourceId == null || server == null ? null : (context) => server(context, sourceId);
  }
  return null;
}

/// Opens a Novels page ([NovelRoutes.details], [NovelRoutes.manageSources], [NovelRoutes.source],
/// [NovelRoutes.gutenberg], [NovelRoutes.bookServer]) on the selected tab's own stack, as every iOS `Route` is
/// pushed on the tab's `NavigationStack`: the tab bar stays, a re-tap of the tab pops it, and the tab keeps it.
/// Other locations go through the router.
void pushNovelPage(BuildContext context, String location) {
  final page = novelTabPage(location);
  if (page == null) {
    GoRouter.of(context).push(location);
    return;
  }
  ShellNavigation.tabNavigator(context).push(YorinPageRoute<void>(builder: page));
}

/// Which tab of the reader's sheet to open on (the title page's Bookmarks and Highlights rows).
enum NovelReaderSheetTab { bookmarks, highlights }

/// The `extra` of the reader route.
class NovelReaderArgs {
  const NovelReaderArgs({this.sheet, this.pdfPage});

  /// Opens the reader's sheet on this tab (iOS `NovelReaderLaunch.sheet`).
  final NovelReaderSheetTab? sheet;

  /// A PDF page (0-based) to jump to (iOS `NovelPDFJump`), from the contents.
  final int? pdfPage;
}

abstract final class NovelRoutes {
  /// A novel's title page: `/novel/<novelId>`.
  static String details(int novelId) => '/novel/$novelId';

  /// iOS `Route.novelSources`: the unified Settings › Sources page, at Books (`SettingsSourcesPage(jump: .novels)`).
  /// The standalone plugin manager is only the Extensions hub's Novels tab.
  static const manageSources = '/novel-sources';

  /// One plugin's listing: `/novel-source/<sourceId>`.
  static String source(int sourceId) => '/novel-source/$sourceId';

  /// The reader, full screen: `/novel-reader/<novelId>/<chapterId>`, with a [NovelReaderArgs] as `extra`. Built by
  /// the reader part.
  static String reader(int novelId, int chapterId) => '/novel-reader/$novelId/$chapterId';

  /// Project Gutenberg's listing. Built by the Books part.
  static const gutenberg = '/novel-gutenberg';

  /// A book server's (OPDS catalog) listing: `/novel-server/<sourceId>`. Built by the Books part.
  static String bookServer(int sourceId) => '/novel-server/$sourceId';
}

/// The screens other parts build.
class NovelRouteBuilders {
  const NovelRouteBuilders({this.reader, this.gutenberg, this.bookServer});

  /// The builders the router was made with, for [pushNovelPage].
  static NovelRouteBuilders current = const NovelRouteBuilders();

  final Widget Function(BuildContext context, int novelId, int chapterId, NovelReaderArgs args)? reader;
  final Widget Function(BuildContext context)? gutenberg;
  final Widget Function(BuildContext context, int sourceId)? bookServer;
}

/// All Novels routes, as top-level pages above the tabs (like the reader). Add them to the router's `routes`. Only the
/// reader is opened through them in the app; the other pages open on a tab through [pushNovelPage], and their routes
/// stay for links.
List<GoRoute> novelRoutes(GlobalKey<NavigatorState> rootKey, {NovelRouteBuilders builders = const NovelRouteBuilders()}) {
  int id(GoRouterState state, String name) => int.tryParse(state.pathParameters[name] ?? '') ?? -1;
  NovelRouteBuilders.current = builders;
  return [
    GoRoute(
      path: '/novel/:novelId',
      parentNavigatorKey: rootKey,
      pageBuilder: (context, state) =>
          YorinPage(key: state.pageKey, child: NovelDetailScreen(novelId: id(state, 'novelId'))),
    ),
    GoRoute(
      path: NovelRoutes.manageSources,
      parentNavigatorKey: rootKey,
      pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const SourcesSettingsScreen(jump: SourcesTab.novels)),
    ),
    GoRoute(
      path: '/novel-source/:sourceId',
      parentNavigatorKey: rootKey,
      pageBuilder: (context, state) =>
          YorinPage(
            key: state.pageKey,
            child: SwitchingSource(sourceId: id(state, 'sourceId'), builder: (source) => NovelSourceBrowseScreen(sourceId: source)),
          ),
    ),
    if (builders.reader != null)
      GoRoute(
        path: '/novel-reader/:novelId/:chapterId',
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => YorinPage(
          key: state.pageKey,
          child: builders.reader!(
            context,
            id(state, 'novelId'),
            id(state, 'chapterId'),
            state.extra is NovelReaderArgs ? state.extra! as NovelReaderArgs : const NovelReaderArgs(),
          ),
        ),
      ),
    if (builders.gutenberg != null)
      GoRoute(
        path: NovelRoutes.gutenberg,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: builders.gutenberg!(context)),
      ),
    if (builders.bookServer != null)
      GoRoute(
        path: '/novel-server/:sourceId',
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) =>
            YorinPage(key: state.pageKey, child: builders.bookServer!(context, id(state, 'sourceId'))),
      ),
  ];
}

/// Shown for a route whose part is not wired in this build.
class NovelUnavailableScreen extends StatelessWidget {
  const NovelUnavailableScreen({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: YorinNavigationBar(middle: Text(title)),
        child: Center(child: EmptyStateView(icon: CupertinoIcons.book, title: title, message: context.l10n.novelsUnavailableMessage)),
      );
}

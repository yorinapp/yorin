/// The routes of the Discover and title pages. Add them to the router's `routes`; each is a top-level page above the
/// tabs, so `rootKey` is the root navigator's key.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:go_router/go_router.dart';

import '../browse/browse_mode_content.dart';
import 'detail/media_detail_screen.dart';
import 'discover/catalog_info_screen.dart';
import 'discover/discover_grid_screen.dart';
import 'discover/catalog_actions.dart' show CatalogOpener;
import 'discover/discover_model.dart' show discoverModelProvider;
import 'discover/discover_modern_hero.dart';
import 'discover/discover_screen.dart';
import 'discover/schedule_model.dart' show modernScheduleProvider;
import 'discover/schedule_screen.dart';
import 'discover/see_all/see_all_feed.dart';
import 'catalog/catalog_models.dart';
import 'media_show_paths.dart';
import 'media_target.dart';
import '../../design/widgets/yorin_page_route.dart';

List<GoRoute> mediaShowRoutes(GlobalKey<NavigatorState> rootKey) => [
      GoRoute(
        path: MediaShowPaths.detail,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => YorinPage(
          key: state.pageKey,
          child: MediaDetailScreen(target: state.extra! as MediaTarget),
        ),
      ),
      GoRoute(
        path: MediaShowPaths.catalogInfo,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => YorinPage(
          key: state.pageKey,
          child: CatalogInfoScreen(media: state.extra! as CatalogMedia),
        ),
      ),
      GoRoute(
        path: MediaShowPaths.grid,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => YorinPage(
          key: state.pageKey,
          child: DiscoverGridScreen(feed: state.extra! as SeeAllFeed),
        ),
      ),
      GoRoute(
        path: MediaShowPaths.schedule,
        parentNavigatorKey: rootKey,
        pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const ScheduleScreen()),
      ),
    ];

/// What the Anime mode registers in `browseModeContentProvider[LibraryMode.anime]`: the AniList Discover page. The
/// Sources list is the sources feature's (`BrowseModeContent.sources`).
BrowseModeContent animeBrowseContent({WidgetBuilder? sources}) => BrowseModeContent(
  discover: (context) => const DiscoverScreen(),
  sources: sources,
  // Modern Browse: each anime section is the matching Discover row; pins open the media source (the default).
  modernSection: (context, id, entry) => DiscoverSection.forId(id),
  // The trending carousel over the blurred banner, in the catalog opener its titles use (iOS `.catalogOpener()`).
  modernHero: animeModernHero,
  // iOS: the Discover model again, and the week's schedule, forced.
  modernRefresh: (ref) async {
    ref.invalidate(modernScheduleProvider);
    await Future.wait([
      ref.read(discoverModelProvider.notifier).reload(),
      ref.read(modernScheduleProvider.future).catchError((Object _) => const <AiringEntry>[]),
    ]);
  },
  modernWrap: (child) => CatalogOpener(child: child),
);

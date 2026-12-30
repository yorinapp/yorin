import 'package:go_router/go_router.dart';

import '../sources/source_group_rows.dart';
import '../../app/mode_crossfade.dart';
import '../../app/routes.dart';
import '../../domain/manga.dart';
import '../details/details_screen.dart';
import '../sources/manage_sources_screen.dart';
import '../sources/migration_screens.dart';
import '../sources/repository_page.dart';
import '../sources/source_health_screen.dart';
import 'browse_listing.dart';
import 'source_listing_screen.dart';
import 'tablet_browse.dart' show BrowseRoot;
import '../../design/widgets/yorin_page_route.dart';

/// The Browse tab's routes: sources, a source's listing (`?listing=latest`, `?q=`), and manga details (a
/// `SourceManga` as `extra`, or `?url=&title=` when opened from a link).
GoRoute browseRoute() => GoRoute(
      path: Routes.browse,
      // `TabContent`'s `.id(mode).transition(.opacity)` (`RootView.swift:186-188`): Browse crossfades on a mode switch too.
      pageBuilder: (context, state) => const YorinPage(child: ModeCrossfade(child: BrowseRoot())),
      routes: [
        GoRoute(
          path: 'manage',
          pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const ManageSourcesScreen()),
        ),
        GoRoute(
          path: 'health',
          pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const SourceHealthScreen()),
        ),
        GoRoute(
          path: 'migration',
          pageBuilder: (context, state) => YorinPage(key: state.pageKey, child: const MigrationSourcesScreen()),
          routes: [
            GoRoute(
              path: ':sourceId',
              pageBuilder: (context, state) => YorinPage(
                key: state.pageKey,
                child: MigrationMangaScreen(sourceId: int.tryParse(state.pathParameters['sourceId'] ?? '') ?? -1),
              ),
            ),
          ],
        ),
        // A repository's page: `/browse/repository?url=<index address>`.
        GoRoute(
          path: 'repository',
          pageBuilder: (context, state) =>
              YorinPage(key: state.pageKey, child: RepositoryPage(url: state.uri.queryParameters['url'] ?? '')),
        ),
        GoRoute(
          path: 'source/:sourceId',
          pageBuilder: (context, state) {
            final id = int.tryParse(state.pathParameters['sourceId'] ?? '') ?? -1;
            return YorinPage(
              key: state.pageKey,
              child: SwitchingSource(
                sourceId: id,
                builder: (source) => SourceListingScreen(sourceId: source, initial: Listing.fromQuery(state.uri.queryParameters)),
              ),
            );
          },
          routes: [
            GoRoute(
              path: 'manga',
              pageBuilder: (context, state) {
                final id = int.tryParse(state.pathParameters['sourceId'] ?? '') ?? -1;
                return YorinPage(
                  key: state.pageKey,
                  child: MangaDetailsScreen(sourceId: id, manga: mangaFromRoute(state)),
                );
              },
            ),
          ],
        ),
      ],
    );

/// The details route's manga: the `extra` a listing passed, else one built from `url` and `title` query parameters.
SourceManga? mangaFromRoute(GoRouterState state) {
  if (state.extra case final SourceManga manga) return manga;
  final url = state.uri.queryParameters['url'];
  if (url == null || url.isEmpty) return null;
  return SourceManga(url: url, title: state.uri.queryParameters['title'] ?? '');
}

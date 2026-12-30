import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:yorin/features/details/suggestions/suggestions_providers.dart';
import 'details/suggestions/no_suggestions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yorin/app/routes.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart' show databaseProvider;
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/browse/browse_routes.dart';
import 'package:yorin/features/reader/page_loader.dart';
import 'package:yorin/features/reader/reader_routes.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/l10n/l10n.dart';

/// Overrides that install exactly [sources].
List<Override> sourceOverrides(List<MangaSource> sources) => [
      sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => sources)]),
    ];

/// The Browse branch and the reader under one router, as the app wires them, themed like the app.
Widget browseHarness(List<MangaSource> sources, {String initialLocation = Routes.browse, GoRouter? router}) {
  final rootKey = GlobalKey<NavigatorState>();
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [
      ...sourceOverrides(sources),
      suggestionsServiceProvider.overrideWithValue(NoSuggestions()),
      // The app opens its database in bootstrap; pages that read repositories directly need one here too.
      databaseProvider.overrideWith((ref) {
        final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
        ref.onDispose(db.close);
        return db;
      }),
      // No disk tier: path_provider resolves a real folder on the host, and real file IO never completes under a
      // widget test's fake clock, so the reader would wait on it forever. The memory cache and source still serve.
      pageDiskCacheProvider.overrideWithValue(null),
    ],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp.router(
        theme: cupertinoTheme(palette, dark: false),
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        routerConfig: router ??
            GoRouter(
              navigatorKey: rootKey,
              initialLocation: initialLocation,
              routes: [browseRoute(), readerRoute(rootKey)],
            ),
      ),
    ),
  );
}

/// Pumps through page transitions and source futures. Spinners animate forever, so no pumpAndSettle.
Future<void> settle(WidgetTester tester, {int frames = 8}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A source whose listings, details or pages fail while [failing] is set.
class FlakySource implements MangaSource {
  bool failing = true;
  int popularCalls = 0;

  @override
  int get id => 42;
  @override
  String get name => 'Flaky';
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {};

  Future<T> _maybe<T>(T value) async {
    if (failing) throw Exception('The site did not answer.');
    return value;
  }

  @override
  Future<MangasPage> popular(int page) {
    popularCalls++;
    return _maybe(MangasPage([SourceManga(url: '/m/$page', title: 'Flaky $page')], hasNextPage: page < 2));
  }

  @override
  Future<MangasPage> latest(int page) => popular(page);
  @override
  Future<MangasPage> search(String query, int page) => _maybe(const MangasPage([], hasNextPage: false));
  @override
  Future<SourceManga> details(SourceManga manga) => _maybe(manga);
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => _maybe(const []);
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => _maybe(const []);
  @override
  Future<String> imageUrl(ReaderPage page) => _maybe('');
}

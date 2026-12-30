import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/sources/repository_filter.dart';
import 'package:yorin/features/sources/repository_page.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/features/sources/sources_logic.dart';
import 'package:yorin/l10n/l10n.dart';

const _url = 'https://example.org/index.min.json';

CatalogEntry _e(String name, {String lang = 'en', bool installed = false, bool update = false, bool nsfw = false}) => CatalogEntry(
      id: 'mihon:org.$name',
      runtime: CatalogRuntime.mihon,
      pkg: 'org.$name',
      name: name,
      lang: lang,
      versionName: '1.0',
      repository: _url,
      tabs: const {SourcesTab.manga},
      installed: installed,
      hasUpdate: update,
      nsfw: nsfw,
    );

final _catalog = [
  _e('Alpha'),
  _e('Bravo', installed: true),
  _e('Charlie', installed: true, update: true),
  _e('Pokémon Hub'),
  _e('Spicy', nsfw: true),
  _e('Japan One', lang: 'ja'),
];

Widget _page(List<CatalogEntry> catalog, {Set<String> languages = const {'en'}}) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [
      catalogProvider.overrideWithValue(catalog),
      repoItemsProvider.overrideWithValue(const [RepoItem(url: _url, name: 'Example', runtime: CatalogRuntime.mihon)]),
      installedExtensionsProvider.overrideWithValue(const []),
      enabledLanguagesProvider.overrideWithValue(languages),
    ],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        home: const RepositoryPage(url: _url),
      ),
    ),
  );
}

void main() {
  test('filter: search folds accents, adult is hidden, status cuts lists', () {
    final lists = SourcesLogic.lists(_catalog, tab: null, languages: const {'en', 'ja'});
    final pokemon = const RepositoryFilter(query: 'pokemon').apply(lists);
    expect(pokemon.notInstalled.map((e) => e.name), ['Pokémon Hub']);
    expect(pokemon.installed, isEmpty);
    // Search matches the language name too.
    expect(const RepositoryFilter(query: 'japanese').apply(lists).notInstalled.map((e) => e.name), ['Japan One']);
    expect(const RepositoryFilter().apply(lists).notInstalled.map((e) => e.name), isNot(contains('Spicy')));
    expect(const RepositoryFilter(showsAdult: true).apply(lists).notInstalled.map((e) => e.name), contains('Spicy'));
    expect(const RepositoryFilter(status: RepositoryStatus.updates).apply(lists).installed.map((e) => e.name), ['Charlie']);
    expect(const RepositoryFilter(status: RepositoryStatus.updates).apply(lists).notInstalled, isEmpty);
    expect(const RepositoryFilter(status: RepositoryStatus.notInstalled).apply(lists).installed, isEmpty);
    expect(const RepositoryFilter(language: RepositoryLanguage.only('ja')).apply(lists).notInstalled.map((e) => e.name), ['Japan One']);
  });

  testWidgets('repository page: search, status, language and clear filters', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page(_catalog));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Search extensions'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Bravo'), findsOneWidget);
    // Your languages (en): the Japanese and the adult ones are out.
    expect(find.text('Japan One'), findsNothing);
    expect(find.text('Spicy'), findsNothing);

    // Search "pokemon" finds "Pokémon Hub" and nothing else.
    await tester.enterText(find.byType(CupertinoSearchTextField), 'pokemon');
    await tester.pump();
    expect(find.text('Pokémon Hub'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Bravo'), findsNothing);

    // No match: the empty state and Clear filters.
    await tester.enterText(find.byType(CupertinoSearchTextField), 'zzz');
    await tester.pump();
    expect(find.text('No extensions match'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    await tester.pump();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('No extensions match'), findsNothing);

    // The 18+ chip shows adult extensions.
    await tester.tap(find.text('18+'));
    await tester.pump();
    expect(find.text('Spicy'), findsOneWidget);
    await tester.tap(find.text('18+'));
    await tester.pump();
    expect(find.text('Spicy'), findsNothing);

    // Status: Updates leaves the one updatable installed extension.
    await tester.tap(find.text('All').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Updates').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Charlie'), findsOneWidget);
    expect(find.text('Bravo'), findsNothing);
    expect(find.text('Alpha'), findsNothing);

    // Language: All languages brings the Japanese one in (Status back to All first).
    await tester.tap(find.text('Updates').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('All').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Your languages'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.textContaining('All languages ('));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Japan One'), findsOneWidget);
  });

  testWidgets('a long repository builds only the rows in view', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final many = [for (var i = 0; i < 1500; i++) _e('Source${i.toString().padLeft(4, '0')}')];
    await tester.pumpWidget(_page(many));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Source0000'), findsOneWidget);
    expect(find.text('Source1499'), findsNothing);
    expect(find.byType(RepositoryFilterChip), findsNWidgets(3));
  });
}

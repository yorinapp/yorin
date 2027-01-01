// The Suggestions section's states (boards i-iphone-sugg-states): skeletons without a spinner, the cards with the In
// library mark, the one-line empty and failed rows with Retry, one provider missing, and the switches that keep a
// row from being shown or loaded.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart' show libraryProvider;
import 'package:yorin/data/settings/setting_keys.dart' show BoolKey;
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/suggestions/suggestions_service.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/manga_grid_cell.dart' show InLibraryBadge;
import 'package:yorin/domain/manga.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/domain/suggestions/suggestions.dart';
import 'package:yorin/features/details/suggestions/anime_suggestions.dart';
import 'package:yorin/features/details/suggestions/suggestion_widgets.dart';
import 'package:yorin/features/details/suggestions/suggestions_providers.dart';
import 'package:yorin/features/details/suggestions/suggestions_section.dart';
import 'package:yorin/features/settings/settings_keys.dart';
import 'package:yorin/l10n/app_localizations.dart';
import 'package:yorin/sources/manga_source.dart';

class _Source implements MangaSource {
  @override
  int get id => 77;
  @override
  String get name => 'Example Source';
  @override
  String get lang => 'en';
  @override
  Map<String, String> get headers => const {};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers from lists, counts asks, and can be told to fail.
class _Service extends SuggestionsService {
  _Service({this.source = const [], this.recommendedItems = const [], this.sourceError = false, this.failed = const []})
      : super(http: DioMediaHttp());

  final List<SourceSuggestionItem> source;
  final List<MergedRecommendation> recommendedItems;
  final bool sourceError;
  final List<SuggestionProvider> failed;
  int sourceAsks = 0;
  int recommendedAsks = 0;

  @override
  Future<List<SourceSuggestionItem>> fromSource({
    required MangaSource source,
    required SourceManga series,
    List<String> altTitles = const [],
  }) async {
    sourceAsks++;
    if (sourceError) throw StateError('down');
    return this.source;
  }

  @override
  Future<RecommendedResult> recommended({
    required String title,
    List<String> altTitles = const [],
    SuggestionIds tracked = const SuggestionIds(),
    bool anime = false,
    Set<SuggestionProvider> enabled = const {},
  }) async {
    recommendedAsks++;
    return RecommendedResult(recommendedItems, failed);
  }
}

const _series = (mangaId: 1, sourceId: 77, url: '/series/lantern', title: 'Lantern Atelier');

SourceSuggestionItem _item(String url, String title) =>
    SourceSuggestionItem(manga: SourceManga(url: url, title: title), hits: 1);

MergedRecommendation _rec(String title, List<SuggestionProvider> providers) => MergedRecommendation(
  title: title,
  cover: null,
  ids: {for (final p in providers) p: 1},
  malId: null,
  providers: providers,
  score: 1,
);

Future<_Service> _pump(
  WidgetTester tester,
  _Service service, {
  Map<BoolKey, bool> settings = const {},
}) async {
  final store = SettingsStore(MemorySettingsBackend());
  for (final entry in settings.entries) {
    await store.set(entry.key, entry.value);
  }
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        suggestionsServiceProvider.overrideWithValue(service),
        sourcesProvider.overrideWith((ref) => [_Source()]),
        libraryProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: YorinTheme(
        palette: AppTheme.tachiyomi.palette(dark: true),
        dark: true,
        child: CupertinoApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: const CupertinoPageScaffold(child: SingleChildScrollView(child: SuggestionsSection(series: _series))),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return service;
}

void main() {
  testWidgets('both rows load once the section is open and show their cards', (tester) async {
    final service = await _pump(
      tester,
      _Service(
        source: [_item('/a', 'Ink and Ember'), _item('/b', 'Moonlit Workshop')],
        recommendedItems: [_rec('Brushfire Saga', SuggestionProvider.values), _rec('Atlas of Wands', [SuggestionProvider.anilist])],
      ),
    );
    expect(find.text('Suggestions'), findsOneWidget);
    expect(find.text('From Example Source (EN)'), findsOneWidget);
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.text('Ink and Ember'), findsOneWidget);
    expect(find.text('Brushfire Saga'), findsOneWidget);
    expect(find.text('AL · MU · MAL'), findsOneWidget);
    expect(find.text('AL'), findsOneWidget);
    expect(find.text('See all'), findsNWidgets(2));
    expect(service.sourceAsks, 1);
    expect(service.recommendedAsks, 1);
  });

  testWidgets('collapsed asks nothing, and the choice is remembered', (tester) async {
    final service = await _pump(tester, _Service(), settings: {suggestionsExpandedKey: false});
    expect(find.text('Suggestions'), findsOneWidget);
    expect(find.text('Recommended'), findsNothing);
    expect(service.sourceAsks + service.recommendedAsks, 0);
    await tester.tap(find.text('Suggestions'));
    await tester.pumpAndSettle();
    expect(find.text('Recommended'), findsOneWidget);
    expect(service.recommendedAsks, 1);
  });

  testWidgets('a row that is off is neither shown nor loaded; both off removes the section', (tester) async {
    var service = await _pump(tester, _Service(), settings: {AppSettingKeys.suggestionsFromSource: false});
    expect(find.text('Recommended'), findsOneWidget);
    expect(find.textContaining('From '), findsNothing);
    expect(service.sourceAsks, 0);

    service = await _pump(
      tester,
      _Service(),
      settings: {AppSettingKeys.suggestionsFromSource: false, AppSettingKeys.suggestionsRecommended: false},
    );
    expect(find.text('Suggestions'), findsNothing);

    service = await _pump(tester, _Service(), settings: {AppSettingKeys.suggestions: false});
    expect(find.text('Suggestions'), findsNothing);
    expect(service.sourceAsks + service.recommendedAsks, 0);
  });

  testWidgets('empty reads differently from failed: one line, and Retry only on the failure', (tester) async {
    await _pump(tester, _Service(sourceError: true));
    expect(find.text('Couldn\'t load suggestions'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('No recommendations yet'), findsOneWidget);

    final empty = await _pump(tester, _Service());
    expect(find.text('Nothing similar on Example Source (EN)'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(empty.sourceAsks, 1);
  });

  testWidgets('Retry asks that row again and leaves the other alone', (tester) async {
    final service = await _pump(tester, _Service(sourceError: true));
    expect(service.sourceAsks, 1);
    expect(service.recommendedAsks, 1);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(service.sourceAsks, 2);
    expect(service.recommendedAsks, 1);
  });

  testWidgets('one provider missing: a line names it with its own Retry', (tester) async {
    await _pump(
      tester,
      _Service(recommendedItems: [_rec('Brushfire Saga', [SuggestionProvider.anilist])], failed: const [SuggestionProvider.myanimelist]),
    );
    expect(find.text('Brushfire Saga'), findsOneWidget);
    expect(find.text('MyAnimeList didn\'t answer'), findsOneWidget);
    expect(find.text('Retry'), findsWidgets);
  });

  testWidgets('loading is skeleton cards, never a spinner', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: YorinTheme(
          palette: AppTheme.tachiyomi.palette(dark: true),
          dark: true,
          child: CupertinoApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: const CupertinoPageScaffold(
              child: SuggestionRowView(title: 'From X', subtitle: 'Similar', phase: SuggestionRowPhase.loading, loadingText: 'Searching this source…'),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(SuggestionSkeletonCard), findsNWidgets(SuggestionMetrics.skeletonCount));
    expect(find.byType(CupertinoActivityIndicator), findsNothing);
    expect(find.text('Searching this source…'), findsOneWidget);
  });

  testWidgets('titles already in the library carry the In library mark', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: YorinTheme(
          palette: AppTheme.tachiyomi.palette(dark: true),
          dark: true,
          child: CupertinoApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: const CupertinoPageScaffold(
              child: Row(children: [
                SuggestionCard(title: 'Mine', cover: null, inLibrary: true),
                SuggestionCard(title: 'Not mine', cover: null),
              ]),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(InLibraryBadge), findsOneWidget);
  });

  testWidgets('an anime page gets the Recommended row as a tab, asked as anime', (tester) async {
    MergedRecommendation? tapped;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          suggestionsServiceProvider.overrideWithValue(_Service(recommendedItems: [_rec('Brushfire Saga', [SuggestionProvider.anilist])])),
        ],
        child: YorinTheme(
          palette: AppTheme.tachiyomi.palette(dark: true),
          dark: true,
          child: CupertinoApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: CupertinoPageScaffold(
              child: AnimeSuggestionsTab(series: (title: 'Lantern', anilistId: 5), onOpen: (m) => tapped = m),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Brushfire Saga'), findsOneWidget);
    await tester.tap(find.text('Brushfire Saga'));
    expect(tapped?.title, 'Brushfire Saga');
  });

  testWidgets('each See all opens its own full page; the row stays at 20', (tester) async {
    final items = [for (var i = 0; i < 25; i++) _rec('Saga $i', [SuggestionProvider.anilist])];
    await _pump(
      tester,
      _Service(recommendedItems: items),
      settings: {AppSettingKeys.suggestionsFromSource: false},
    );
    expect(tester.widget<SuggestionRowView>(find.byType(SuggestionRowView)).cards, hasLength(suggestionsRowCap));
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.text('Recommendations'), findsWidgets);
    expect(find.text('By rating'), findsOneWidget);
    expect(find.byType(CupertinoSlidingSegmentedControl<SuggestionRow>), findsNothing);
  });
}

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/search/media_search_service.dart';
import 'package:yorin/features/search/search_hit.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/search/search_screen.dart';
import 'package:yorin/features/search/search_widgets.dart';
import 'package:yorin/sources/manga_source.dart';

class _Source implements MangaSource {
  _Source(this.id, this.name);
  @override
  final int id;
  @override
  final String name;
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => false;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> search(String query, int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> popular(int page) => throw UnimplementedError();
  @override
  Future<MangasPage> latest(int page) => throw UnimplementedError();
  @override
  Future<SourceManga> details(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}

Widget _app(Widget home, List<Override> overrides) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: overrides,
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
    ),
  );
}

List<Override> _sources(List<MangaSource> sources) => [
      sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => sources)]),
    ];

void main() {
  testWidgets('the Manga scope shows the sources card and its footer', (tester) async {
    await tester.pumpWidget(_app(const SearchScreen(), _sources([_Source(1, 'A'), _Source(2, 'B'), _Source(3, 'C')])));
    await tester.pump();
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Search manga'), findsOneWidget);
    for (final title in ['All', 'Manga', 'Anime', 'Movies & TV']) {
      expect(find.text(title), findsWidgets);
    }
    expect(find.text('All enabled sources'), findsOneWidget);
    expect(find.text('3 sources searched'), findsOneWidget);
    expect(find.text('Change which sources are searched in Settings →\u00A0Browse.'), findsOneWidget);
  });

  testWidgets('with no sources the Manga scope asks to install some', (tester) async {
    await tester.pumpWidget(_app(const SearchScreen(), _sources(const [])));
    await tester.pump();
    expect(find.text('No sources yet'), findsOneWidget);
  });

  testWidgets('picking Anime changes the prompt and shows its popular rows from the media service', (tester) async {
    final service = _FakeMedia();
    await tester.pumpWidget(_app(const SearchScreen(), [
      ..._sources([_Source(1, 'A')]),
      mediaSearchServiceProvider.overrideWithValue(service),
    ]));
    await tester.pump();
    await tester.tap(find.widgetWithText(GestureDetector, 'Anime').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Search anime'), findsOneWidget);
    expect(find.text('Popular anime'), findsOneWidget);
    expect(find.text('Frieren'), findsOneWidget);
    expect(service.popularCalls, 1);
  });

  testWidgets('with only Anime on, Search is the anime search with All and Anime, not the manga sources', (tester) async {
    await tester.pumpWidget(_app(const SearchScreen(), [
      ..._sources([_Source(1, 'A')]),
      mediaSearchServiceProvider.overrideWithValue(_FakeMedia()),
      modeProvider.overrideWith(
        () => _FixedMode(const ModeState(
          flags: ModeFlags(media: true, novels: false, hidden: {LibraryMode.manga, LibraryMode.moviesTV}),
          stored: LibraryMode.anime,
        )),
      ),
    ]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Search anime'), findsOneWidget);
    expect(find.text('All'), findsWidgets);
    expect(find.text('Anime'), findsWidgets);
    expect(find.text('Manga'), findsNothing);
    expect(find.text('All enabled sources'), findsNothing);
  });

  testWidgets('with only Manga on, Search is the plain manga search without capsules', (tester) async {
    await tester.pumpWidget(_app(const SearchScreen(), [
      ..._sources([_Source(1, 'A')]),
      modeProvider.overrideWith(() => _FixedMode(const ModeState(flags: ModeFlags(media: false, novels: false)))),
    ]));
    await tester.pump();
    expect(find.text('Search all sources'), findsOneWidget);
    expect(find.text('All'), findsNothing);
    expect(find.text('All enabled sources'), findsOneWidget);
  });

  testWidgets('the Books scope is the novel search, asking for two characters first', (tester) async {
    await tester.pumpWidget(_app(const SearchScreen(), [
      ..._sources([_Source(1, 'A')]),
      modeProvider.overrideWith(
        () => _FixedMode(const ModeState(flags: ModeFlags(media: false, novels: true), stored: LibraryMode.novels)),
      ),
    ]));
    await tester.pump();
    expect(find.text('Search novels'), findsWidgets);
    expect(find.text('Your library and every installed source.'), findsOneWidget);
    expect(find.text('Books'), findsWidgets);
    expect(find.text('All enabled sources'), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('the scope capsules call back with the chosen scope', (tester) async {
    SearchScope? picked;
    await tester.pumpWidget(_app(
      Center(
        child: ScopeCapsules(
          scopes: const [SearchScope.all, SearchScope.manga],
          selected: SearchScope.manga,
          onSelected: (s) => picked = s,
        ),
      ),
      const [],
    ));
    await tester.tap(find.text('All'));
    expect(picked, SearchScope.all);
  });
  testWidgets('the glass search field asks for no autocorrection or predictive bar', (tester) async {
    await tester.pumpWidget(_app(const SearchScreen(), _sources([_Source(1, 'A')])));
    await tester.pump();
    final field = tester.widget<CupertinoTextField>(
      find.descendant(of: find.byType(GlassSearchField), matching: find.byType(CupertinoTextField)),
    );
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
  });

}

class _FakeMedia extends NoMediaSearchService {
  int popularCalls = 0;

  @override
  Future<List<PopularRow>> popular(Set<SearchSection> sections) async {
    popularCalls++;
    return [
      const PopularRow(
        title: 'Popular anime',
        hits: [SearchHit(id: 'a1', title: 'Frieren', key: 'anime|Frieren', kind: SearchSection.anime)],
      ),
    ];
  }
}

class _FixedMode extends ModeNotifier {
  _FixedMode(this.initial);
  final ModeState initial;

  @override
  ModeState build() => initial;

}

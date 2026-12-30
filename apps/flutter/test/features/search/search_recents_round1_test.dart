// Search and Recents parity, round 1: one search per global search page, the popular rows' headers, the scope
// capsules, Recents' pinned section headers, readable width, swipe glyphs and Foundation's relative dates.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_screen.dart';
import 'package:yorin/features/search/global_search_model.dart';
import 'package:yorin/features/search/global_search_screen.dart';
import 'package:yorin/features/search/media/media_search_hits.dart';
import 'package:yorin/features/search/media_search_service.dart';
import 'package:yorin/features/search/search_hit.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/search/search_widgets.dart';
import 'package:yorin/features/search/unified_search_view.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/media/media_models.dart' show MediaItem;

/// Answers every search with one title named after the query.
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
  Future<MangasPage> search(String query, int page) async =>
      MangasPage([SourceManga(url: '/$query', title: 'Result for $query')], hasNextPage: false);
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

/// Popular rows that never finish loading; Movies has no catalog, Anime's header is known.
class _SlowPopular extends NoMediaSearchService {
  final pending = Completer<List<PopularRow>>();

  @override
  Future<List<PopularRow>> popular(Set<SearchSection> sections) => pending.future;

  @override
  Future<PopularRow?> popularHeader(SearchSection section) async =>
      section == SearchSection.anime ? const PopularRow(title: 'Popular anime', hits: [], showAllLocation: '/') : null;
}

void main() {
  group('global search', () {
    late YorinDatabase db;
    setUp(() => db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir)));
    tearDown(() => db.close());

    testWidgets('two pages alive at once each search their own query', (tester) async {
      await tester.pumpWidget(_app(
        const Column(
          children: [
            Expanded(child: GlobalSearchScreen(initialQuery: 'frieren')),
            Expanded(child: GlobalSearchScreen(initialQuery: 'bleach')),
          ],
        ),
        [
          databaseProvider.overrideWithValue(db),
          sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => [_Source(1, 'Alpha')])]),
        ],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Result for frieren'), findsOneWidget);
      expect(find.text('Result for bleach'), findsOneWidget);
    });

    test('every page has its own provider scope', () {
      expect(globalSearchPageScope(0), isNot(globalSearchPageScope(1)));
    });
  });

  group('popular rows', () {
    testWidgets('a loading row shows its header with Show all over a skeleton, never a row without a catalog',
        (tester) async {
      final service = _SlowPopular();
      await tester.pumpWidget(_app(
        const CupertinoPageScaffold(child: SingleChildScrollView(child: SearchPopularRows(scope: SearchScope.all))),
        [
          mediaSearchServiceProvider.overrideWithValue(service),
          searchModesProvider.overrideWithValue(const [SearchScope.manga, SearchScope.anime, SearchScope.moviesTV]),
        ],
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Popular movies'), findsNothing);
      expect(find.text('Popular TV shows'), findsNothing);
      expect(find.text('Popular anime'), findsOneWidget);
      expect(find.text('Show all'), findsOneWidget);
      expect(find.byType(PosterRowSkeleton), findsOneWidget);
      service.pending.complete(const []);
      await tester.pump();
    });
  });

  group('scope capsules', () {
    testWidgets('the chosen capsule scrolls into view on appear', (tester) async {
      tester.view.physicalSize = const Size(320, 200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(
        CupertinoPageScaffold(
          child: Center(
            child: ScopeCapsules(
              scopes: const [SearchScope.all, SearchScope.manga, SearchScope.anime, SearchScope.moviesTV, SearchScope.novels],
              selected: SearchScope.novels,
              onSelected: (_) {},
            ),
          ),
        ),
        const [],
      ));
      await tester.pump();
      await tester.pump();
      final rect = tester.getRect(find.text(SearchScope.novels.title));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(rect.left, greaterThanOrEqualTo(0));
    });

    testWidgets('a tap on the chosen capsule still plays the selection haptic', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') calls.add('${call.arguments}');
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(_app(
        Center(
          child: ScopeCapsules(
            scopes: const [SearchScope.all, SearchScope.manga],
            selected: SearchScope.manga,
            onSelected: (_) {},
          ),
        ),
        const [],
      ));
      await tester.tap(find.text('Manga'));
      expect(calls, ['HapticFeedbackType.selectionClick']);
    });
  });

  test('an anime source hit keeps the source title, English titles or not', () {
    final hit = MediaSearchHits.source(
      MediaItem.fromJson(const {'id': 'x', 'url': '/x', 'title': 'Sousou no Frieren', 'englishTitle': 'Frieren'}),
      sourceId: 7,
      sourceName: 'AllAnime',
    );
    expect(hit.title, 'Sousou no Frieren');
    expect(hit.key, 'anime|Sousou no Frieren');
  });

  group('Recents', () {
    late YorinDatabase db;
    setUp(() => db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir)));
    tearDown(() => db.close());

    testWidgets('section titles are pinned headers, as a plain List', (tester) async {
      final manga = MangaRecord(source: 1, url: '/a', title: 'The Potion Contest', favorite: true, dateAdded: nowMillis() - 27000);
      db.write({'mangas'}, (raw) {
        raw.execute(
          'INSERT INTO mangas (${MangaRecord.columns.skip(1).join(', ')}) VALUES (${List.filled(MangaRecord.columns.length - 1, '?').join(', ')})',
          manga.values,
        );
      });
      await tester.pumpWidget(_app(const RecentsScreen(), [
        databaseProvider.overrideWithValue(db),
        sourceFamiliesProvider.overrideWithValue(const []),
      ]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.ancestor(of: find.text('New additions'), matching: find.byType(PinnedHeaderSliver)), findsOneWidget);
    });

    test('slivers keep to a readable width only on wide windows', () {
      const sliver = SliverToBoxAdapter(child: SizedBox());
      expect(readableSlivers(400, const [sliver]).single, same(sliver));
      final padded = readableSlivers(1020, const [sliver]).single as SliverPadding;
      expect(padded.padding, const EdgeInsets.symmetric(horizontal: 100));
    });
  });

  group('relative dates (Foundation, named)', () {
    final now = DateTime(2026, 12, 16, 12);
    String span(DateTime date) => RecentsLogic.timeSpan(date.millisecondsSinceEpoch, now: now);

    test('counts calendar months and years', () {
      expect(span(DateTime(2026, 11, 20, 12)), '3 weeks ago');
      expect(span(DateTime(2026, 11, 16, 12)), 'last month');
      expect(span(DateTime(2026, 10, 17, 12)), 'last month');
      expect(span(DateTime(2026, 10, 1, 12)), '2 months ago');
      expect(span(DateTime(2025, 12, 16, 12)), 'last year');
      expect(span(DateTime(2024, 12, 20, 12)), 'last year');
      expect(span(DateTime(2023, 1, 1)), '3 years ago');
    });

    test('the future and the named forms', () {
      expect(span(now.add(const Duration(hours: 2))), 'in 2 hours');
      expect(span(now.add(const Duration(minutes: 1))), 'in 1 minute');
      expect(span(DateTime(2026, 12, 17, 12)), 'tomorrow');
      expect(span(DateTime(2026, 12, 9, 12)), 'last week');
      expect(span(now), 'now');
    });

    test('the format style rounds to the nearest unit', () {
      final at = now.subtract(const Duration(hours: 1, minutes: 40));
      expect(RelativeDateText.format(at, now), '1 hour ago');
      expect(RelativeDateText.format(at, now, rounded: true), '2 hours ago');
    });
  });
}

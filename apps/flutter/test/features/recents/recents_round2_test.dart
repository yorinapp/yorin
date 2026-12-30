import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart' show MediaKind;
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/title_aliases.dart';
import 'package:yorin/features/recents/media_recents.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_model.dart';
import 'package:yorin/features/recents/recents_paging.dart';
import 'package:yorin/features/recents/recents_screen.dart';
import 'package:yorin/features/search/search_screen.dart' show GlassSearchField;
import 'package:yorin/sources/manga_source.dart';

void main() {
  group('TitleAliases', () {
    const aliases = TitleAliases(
      english: {'manga|sousou no frieren': "Frieren: Beyond Journey's End", 'anime|shingeki no kyojin': 'Attack on Titan'},
      englishOn: true,
    );

    test('finds the English title by normalised name and kind', () {
      expect(aliases.englishTitle('Sousou no Frieren', TitleKind.manga), "Frieren: Beyond Journey's End");
      expect(aliases.englishTitle('Sousou no Frieren', TitleKind.anime), isNull);
      expect(aliases.englishTitle('Sousou no Frieren', null), isNull);
    });

    test('labels show the English title only while the switch is on, and only for anime among media', () {
      expect(aliases.display('Sousou no Frieren'), "Frieren: Beyond Journey's End");
      expect(const TitleAliases(english: {'manga|sousou no frieren': 'Frieren'}).display('Sousou no Frieren'),
          'Sousou no Frieren');
      expect(aliases.display('Shingeki no Kyojin', kind: TitleKind.ofMedia(MediaKind.anime)), 'Attack on Titan');
      expect(aliases.display('Shingeki no Kyojin', kind: TitleKind.ofMedia(MediaKind.tv)), 'Shingeki no Kyojin');
    });

    test('reads the title_alias cache', () {
      final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
      addTearDown(db.close);
      db.write({'title_alias'}, (raw) {
        raw.execute(
          "INSERT INTO title_alias (title_key, kind, english, source, fetched_at) VALUES ('sousou no frieren', 'manga', 'Frieren', 'anilist', 1)",
        );
        raw.execute(
          "INSERT INTO title_alias (title_key, kind, english, source, fetched_at) VALUES ('nothing', 'manga', NULL, 'anilist', 1)",
        );
      });
      expect(TitleAliases.load(db), {'manga|sousou no frieren': 'Frieren'});
    });
  });

  test('Recents input carries the English titles so search finds either name', () {
    final manga = MangaRecord(id: 7, source: 1, url: '/f', title: 'Sousou no Frieren', favorite: true);
    final chapter = ChapterRecord(id: 1, mangaId: 7, url: '/c1', name: 'Chapter 1');
    final state = RecentsState(
      updates: PagedRows<UpdateEntry>(entries: [UpdateEntry(chapter: chapter, manga: manga)]),
      loaded: true,
    );
    const aliases = TitleAliases(english: {'manga|sousou no frieren': "Frieren: Beyond Journey's End"});
    final input = state.inputWith(aliases);
    expect(input.englishTitles, {'Sousou no Frieren': "Frieren: Beyond Journey's End"});
    expect(input.matches('Sousou no Frieren', 'beyond journey'), isTrue);
    expect(state.inputWith(const TitleAliases()).englishTitles, isEmpty);
  });

  group('MediaUpcomingStore', () {
    ({int episode, DateTime airingAt}) next(int episode) => (episode: episode, airingAt: DateTime(2026, 12, 17));

    test('keeps the schedule for an hour, then asks again', () async {
      var calls = 0;
      final store = MediaUpcomingStore((ids) async {
        calls++;
        return {for (final id in ids) id: next(calls)};
      });
      final t0 = DateTime(2026, 12, 16, 10);
      expect((await store.schedule({1, 2}, now: t0))[1]!.episode, 1);
      await store.schedule({1}, now: t0.add(const Duration(minutes: 59)));
      expect(calls, 1);
      expect((await store.schedule({1, 2}, now: t0.add(const Duration(hours: 1))))[1]!.episode, 2);
      expect(calls, 2);
    });

    test('asks again at once when the library has a new title, and keeps the old schedule when that fails', () async {
      var fail = false;
      var calls = 0;
      final store = MediaUpcomingStore((ids) async {
        calls++;
        if (fail) throw Exception('offline');
        return {for (final id in ids) id: next(1)};
      });
      final t0 = DateTime(2026, 12, 16, 10);
      await store.schedule({1}, now: t0);
      fail = true;
      final schedule = await store.schedule({1, 3}, now: t0.add(const Duration(minutes: 5)));
      expect(calls, 2);
      expect(schedule.keys, [1]);
    });
  });

  testWidgets('the end-of-list row asks for the next page when it appears and after each page', (tester) async {
    var asked = 0;
    Widget row(String id) => CupertinoApp(home: RecentsLoadMoreRow(id: id, onAppear: () => asked++));
    await tester.pumpWidget(row('all-0-0'));
    await tester.pump();
    expect(asked, 1);
    await tester.pumpWidget(row('all-0-0'));
    await tester.pump();
    expect(asked, 1);
    await tester.pumpWidget(row('all-50-0'));
    await tester.pump();
    expect(asked, 2);
  });

  testWidgets('the end-of-list row far below the screen asks for nothing until it comes near', (tester) async {
    var asked = 0;
    Widget row(String id, {required bool near}) =>
        CupertinoApp(home: RecentsLoadMoreRow(id: id, near: near, onAppear: () => asked++));
    await tester.pumpWidget(row('all-0-0', near: false));
    await tester.pump();
    await tester.pumpWidget(row('all-50-0', near: false));
    await tester.pump();
    expect(asked, 0);
    await tester.pumpWidget(row('all-50-0', near: true));
    await tester.pump();
    expect(asked, 1);
  });

  testWidgets('the Recents search is a glass field under the large title', (tester) async {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sourceFamiliesProvider.overrideWithValue(const [])],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: const RecentsScreen()),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Pull the drawer open.
    await tester.drag(find.text('Recents'), const Offset(0, 54));
    await tester.pump();
    final field = find.byType(GlassSearchField);
    expect(field, findsOneWidget);
    expect(tester.getTopLeft(field).dy, greaterThan(tester.getTopLeft(find.text('Recents')).dy));
    expect(RecentsViewType.values, isNotEmpty);
  });
}

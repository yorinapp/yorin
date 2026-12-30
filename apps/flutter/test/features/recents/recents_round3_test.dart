import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/shell_navigation.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/history_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/title_aliases.dart';
import 'package:yorin/features/recents/recent_row.dart';
import 'package:yorin/features/recents/recents_hooks.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_model.dart';
import 'package:yorin/features/recents/recents_options.dart';
import 'package:yorin/features/recents/recents_paging.dart';
import 'package:yorin/features/recents/recents_screen.dart';
import 'package:yorin/sources/manga_source.dart';

class _Downloads implements RecentsDownloads {
  _Downloads(this.states);
  final Map<int, DownloadIndicator> states;
  @override
  bool supports(MangaRecord manga) => true;
  @override
  DownloadIndicator indicator(ChapterRecord chapter) => states[chapter.id] ?? const DownloadNone();
  @override
  void toggle(ChapterRecord chapter, MangaRecord manga) {}
  @override
  void scan(MangaRecord manga, List<ChapterRecord> chapters) {}
}

void main() {
  final manga = MangaRecord(id: 7, source: 1, url: '/f', title: 'Frieren', favorite: true);
  ChapterRecord chapter(int id) => ChapterRecord(id: id, mangaId: 7, url: '/c$id', name: 'Chapter $id');

  test('download states compare by value', () {
    expect(const DownloadRunning(0.5), const DownloadRunning(0.5));
    expect(const DownloadRunning(0.5) == const DownloadRunning(0.6), isFalse);
    expect(const DownloadDone(), const DownloadDone());
    expect(const DownloadDone() == const DownloadQueued(), isFalse);
  });

  test("a row's download states change only with its own chapters", () {
    final item = RecentItem(
      manga: manga,
      chapter: chapter(1),
      kind: RecentKind.update,
      date: 1,
      extra: [RecentChapter(chapter: chapter(2))],
    );
    final before = RowDownloadStates.of(_Downloads({1: const DownloadRunning(0.2), 9: const DownloadRunning(0.1)}), item);
    // Another chapter's progress tick: the same states, so the row does not rebuild.
    expect(RowDownloadStates.of(_Downloads({1: const DownloadRunning(0.2), 9: const DownloadRunning(0.4)}), item), before);
    // Its own chapter's tick, or a folded chapter finishing, does.
    expect(RowDownloadStates.of(_Downloads({1: const DownloadRunning(0.3)}), item) == before, isFalse);
    expect(
      RowDownloadStates.of(_Downloads({1: const DownloadRunning(0.2), 2: const DownloadDone()}), item) == before,
      isFalse,
    );
  });

  test('the sections are worked out again only when their inputs change', () {
    final cache = RecentSectionsCache();
    final model = RecentsState(
      updates: PagedRows<UpdateEntry>(entries: [UpdateEntry(chapter: chapter(1), manga: manga)]),
      loaded: true,
    );
    const aliases = TitleAliases();
    const options = RecentsOptions();
    final first = cache.of(model, aliases, options, '');
    expect(cache.of(model, aliases, options, ''), same(first));
    expect(cache.computations, 1);
    cache.of(model, aliases, options, 'fri');
    expect(cache.computations, 2);
    cache.of(model.copyWith(loaded: true), aliases, options, 'fri');
    expect(cache.computations, 3);
  });

  testWidgets('the Recents search drawer snaps open or closed and stays closed on a scroll to the top', (tester) async {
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
    final position = ShellNavigation.mainScrollPosition(tester.element(find.byType(RecentsScreen)))!;
    // The list opens with the drawer closed: a re-tap keeps it closed under the large title.
    expect(position.pixels, 54);
    expect(ShellNavigation.scrollTopTargets[position]?.call(), 54);

    // A drag that leaves it mostly open snaps it fully open; then a re-tap goes to the very top.
    await tester.drag(find.text('Recents'), const Offset(0, 50));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(ShellNavigation.scrollTopTargets[position]?.call(), isNull);

    // A short drag up from there snaps it back open; a long one closes it.
    await tester.drag(find.text('Recents'), const Offset(0, -30));
    await tester.pumpAndSettle();
    expect(position.pixels, anyOf(0, 54));
    await tester.drag(find.text('Recents'), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(position.pixels, 54);
    expect(ShellNavigation.scrollTopTargets[position]?.call(), 54);
  });
}

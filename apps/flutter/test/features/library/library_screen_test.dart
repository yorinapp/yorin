import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/data/db/repositories/track_repository.dart' show LibraryTrack;
import 'package:yorin/features/library/library_chrome.dart' show LibraryScrollEdge;
import 'package:yorin/design/widgets/yorin_nav_bar.dart' show ScrollEdgeEffect;
import 'package:yorin/features/library/library_hooks.dart';
import 'package:yorin/features/library/library_logic.dart';
import 'package:yorin/features/library/library_providers.dart';
import 'package:yorin/features/library/library_screen.dart';
import 'package:yorin/features/library/library_settings.dart';
import 'package:yorin/app/shell_navigation.dart';
import 'package:yorin/features/library/library_cells.dart' show LibraryGridCell;

LibraryManga _manga(int id, String title, {int unread = 0, int read = 0, int total = 0, int lastRead = 0, List<int> categories = const []}) =>
    LibraryManga(
      manga: MangaRecord(id: id, source: 1, url: '/$id', title: title),
      unread: unread,
      read: read,
      bookmarks: 0,
      totalChapters: total,
      lastRead: lastRead,
      latestFetch: 0,
      categoryIds: categories,
    );

class _Settings extends LibrarySettingsNotifier {
  _Settings(this.value);
  final LibrarySettings value;
  @override
  LibrarySettings build() => value;

  void put(LibrarySettings next) => state = next;
}

Future<void> _pump(
  WidgetTester tester, {
  List<LibraryManga> items = const [],
  List<CategoryRecord> categories = const [],
  LibrarySettings settings = const LibrarySettings(),
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(430, 932);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    ProviderScope(
      // A fresh container per pump: a second _pump in one test would otherwise keep the first one's overrides.
      key: UniqueKey(),
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
        libraryProvider.overrideWith((ref) => Stream.value(items)),
        categoriesProvider.overrideWith((ref) => Stream.value(categories)),
        librarySettingsProvider.overrideWith(() => _Settings(settings)),
        ...overrides,
      ],
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: const LibraryScreen()),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Taps [label] and lets the anchored menu route come on stage: the first frame after a push builds the new route
/// offstage (HeroController measures it), so one bare pump is needed before the transition frame.
Future<void> _openMenu(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('shows the summary, Continue reading and the category with its count', (tester) async {
    await _pump(
      tester,
      items: [
        _manga(1, 'The Potion Contest', unread: 1, read: 3, total: 4, lastRead: 50),
        _manga(2, 'Berserk', unread: 0, total: 10),
      ],
      categories: const [CategoryRecord(id: 1, name: 'Reading', order: 0)],
    );
    expect(find.text('2 series · 1 unread'), findsOneWidget);
    expect(find.text('Continue reading'), findsOneWidget);
    expect(find.text('1 chapter left'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);
    expect(find.text('Reading'), findsOneWidget);
    expect(find.text('Search library'), findsOneWidget);
  });

  testWidgets('an empty library says so', (tester) async {
    await _pump(tester);
    expect(find.text('Your library is empty'), findsOneWidget);
  });

  testWidgets('the mode chip opens the mode menu with Manage modes', (tester) async {
    await _pump(tester, items: [_manga(1, 'A')]);
    expect(find.text('Manga'), findsOneWidget);
    await _openMenu(tester, 'Manga');
    expect(find.text('Anime'), findsOneWidget);
    expect(find.text('Movies & TV'), findsOneWidget);
    expect(find.text('Manage modes…'), findsOneWidget);
  });

  testWidgets('picking a mode switches the Library to it', (tester) async {
    await _pump(tester, items: [_manga(1, 'A')]);
    await _openMenu(tester, 'Manga');
    await tester.tap(find.text('Anime'));
    await tester.pump(const Duration(milliseconds: 300));
    // The large title and the placeholder body of a mode that is not built yet.
    expect(find.text('Anime'), findsWidgets);
    expect(find.text('Anime library'), findsOneWidget);
  });

  testWidgets('no drop-down mode switch: the chip is the only one (iOS has no drop-down title)', (tester) async {
    await _pump(tester, items: [_manga(1, 'A')]);
    expect(find.text('Manga'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.chevron_down), findsNothing);
  });

  testWidgets('with headers that stick the manga bar gets no background; Scroll away has the hard edge', (tester) async {
    await _pump(tester, items: [for (var i = 1; i <= 40; i++) _manga(i, 'Series $i')]);
    // iOS `backedTopBar(sticks: true)` returns the view unchanged: nothing behind the bar, not even a blur, so a
    // pinned header's slab is the only glass there, also after scrolling.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LibraryScrollEdge), findsNothing);
    expect(find.byType(ScrollEdgeEffect), findsNothing);
    await _pump(tester, items: [_manga(1, 'A')], settings: const LibrarySettings(stickyHeaders: false));
    expect(find.byType(LibraryScrollEdge), findsOneWidget);
  });

  testWidgets('filters narrow the overview to its summary; the rows above it stay', (tester) async {
    await _pump(
      tester,
      items: [_manga(1, 'Potion', unread: 2, read: 1, total: 3, lastRead: 50)],
      settings: const LibrarySettings(filters: LibraryFilters(unread: 1)),
      overrides: [
        libraryTopRowsProvider.overrideWithValue(
          LibraryTopRows(habits: (context, ref) => const Text('Habits row')),
        ),
      ],
    );
    expect(find.text('Habits row'), findsOneWidget);
    expect(find.text('1 series · 2 unread'), findsOneWidget);
    expect(find.text('Continue reading'), findsNothing);
  });

  testWidgets('a search without results offers Surprise me', (tester) async {
    await _pump(tester, items: [_manga(1, 'Berserk')]);
    final container = ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)));
    container.read(libraryQueryProvider.notifier).set('zzzz');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('No results for "zzzz"'), findsOneWidget);
    expect(find.text('Check the spelling or try a new search. Or let the library pick something for you.'), findsOneWidget);
    expect(find.text('Surprise me'), findsOneWidget);
  });

  testWidgets('a tracker status shows on the cover when the badge is on, reading does not', (tester) async {
    await _pump(
      tester,
      items: [_manga(1, 'A'), _manga(2, 'B')],
      overrides: [
        libraryTracksByIdProvider.overrideWithValue(const {
          1: [LibraryTrack(syncId: 2, status: 2, title: '')],
          2: [LibraryTrack(syncId: 2, status: 1, title: '')],
        }),
      ],
    );
    await tester.pump(const Duration(milliseconds: 50));
    // Completed draws its check on A only; B's Reading is not marked on covers.
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget);
  });

  testWidgets('a category header collapses nothing it was not asked to; the sort chip names its sort', (tester) async {
    await _pump(tester, items: [_manga(1, 'A')]);
    // Only Default exists with no categories, so there is no header; the sort chip shows with categories.
    expect(find.text('Title'), findsNothing);
    await _pump(
      tester,
      items: [_manga(1, 'A', categories: [1])],
      categories: const [CategoryRecord(id: 1, name: 'Reading', order: 0)],
    );
    expect(find.text('Title'), findsOneWidget);
  });

  testWidgets('selection mode shows the batch actions', (tester) async {
    await _pump(tester, items: [_manga(1, 'A'), _manga(2, 'B')]);
    final container = ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)));
    container.read(librarySelectionProvider.notifier).begin(1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    // The bottom toolbar shows symbols only, as iOS; the names are their labels.
    expect(find.bySemanticsLabel('Move'), findsOneWidget);
    expect(find.bySemanticsLabel('Mark read'), findsOneWidget);
    expect(find.bySemanticsLabel('Mark unread'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove'), findsOneWidget);
  });

  testWidgets('a running update shows the banner', (tester) async {
    await _pump(
      tester,
      items: [_manga(1, 'A')],
      overrides: [libraryUpdateProgressProvider.overrideWithValue(const LibraryUpdateProgress(done: 2, total: 5, current: 'Berserk'))],
    );
    expect(find.text('Updating library'), findsOneWidget);
    expect(find.text('2/5'), findsOneWidget);
  });

  testWidgets('the search field collapses like the bar drawer: a scroll to the top lands just past it', (tester) async {
    await _pump(tester, items: [for (var i = 1; i <= 40; i++) _manga(i, 'Series $i')]);
    final position = ShellNavigation.mainScrollPosition(tester.element(find.byType(LibraryScreen)))!;
    expect(ShellNavigation.scrollTopTargets[position]?.call(), isNull);
    position.jumpTo(400);
    await tester.pump();
    final target = ShellNavigation.scrollTopTargets[position]?.call();
    expect(target, isNotNull);
    expect(target!, greaterThan(40));
    expect(target, lessThan(60));
    // Pulled back to the top, the field shows again and a re-tap goes to the very start.
    position.jumpTo(0);
    await tester.pump();
    expect(ShellNavigation.scrollTopTargets[position]?.call(), isNull);
  });

  testWidgets('collapsing a category folds its covers away over a moment', (tester) async {
    final items = [_manga(1, 'Alpha', categories: [1]), _manga(2, 'Beta')];
    await _pump(tester, items: items, categories: const [CategoryRecord(id: 1, name: 'Reading', order: 0)]);
    expect(find.byType(LibraryGridCell), findsNWidgets(2));
    final container = ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)));
    final settings = container.read(librarySettingsProvider.notifier) as _Settings;
    settings.put(const LibrarySettings(collapsed: {'1'}));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Still folding.
    expect(find.byType(LibraryGridCell), findsNWidgets(2));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LibraryGridCell), findsOneWidget);
  });

  testWidgets('a running update keeps its banner while selecting', (tester) async {
    await _pump(
      tester,
      items: [_manga(1, 'A')],
      overrides: [libraryUpdateProgressProvider.overrideWithValue(const LibraryUpdateProgress(done: 1, total: 3, current: ''))],
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)));
    container.read(librarySelectionProvider.notifier).begin(1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Updating library'), findsOneWidget);
  });
}

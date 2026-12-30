import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/library/library_settings.dart' show LibraryLayout;
import 'package:yorin/features/media_library/media_library.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart' show SettingsSwitch;

MediaLibraryItem _item(int id, {int seen = 0, int unseen = 0, int total = 0, int status = 0, MediaKind kind = MediaKind.tv}) =>
    MediaLibraryItem(id: id, title: 'T$id', seen: seen, unseen: unseen, total: total, status: status, kind: kind);

Future<ProviderContainer> _pumpSheet(WidgetTester tester, LibraryMode mode) async {
  tester.view.physicalSize = const Size(430, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: false);
  final container = ProviderContainer(overrides: [
    settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    mediaCategoriesProvider.overrideWith(
      (ref) => Stream.value(const [MediaCategoryRecord(id: 1, name: 'Watching', order: 0, syncUuid: 'a')]),
    ),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: MediaLibraryOptionsSheet(mode: mode)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return container;
}

Future<void> _segment(WidgetTester tester, String title) async {
  await tester.tap(find.text(title).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('MediaLibraryFilters (the Manga filters with media terms)', () {
    test('watched progress mirrors J2K unread: unwatched, watched, not started, in progress', () {
      final fresh = _item(1, unseen: 3, total: 3);
      final started = _item(2, seen: 1, unseen: 2, total: 3);
      final done = _item(3, seen: 3, total: 3);
      List<int> ids(int watched) => [
        for (final i in const MediaLibraryFilters().copyWith(watched: watched).apply([fresh, started, done])) i.id,
      ];
      expect(ids(0), [1, 2, 3]);
      expect(ids(1), [1, 2]);
      expect(ids(2), [3]);
      expect(ids(3), [1]);
      expect(ids(4), [2]);
    });

    test('downloaded, completed, kind and tracked are tri-state', () {
      final a = _item(1, status: 2, kind: MediaKind.movie);
      final b = _item(2, status: 1);
      const f = MediaLibraryFilters();
      expect(f.copyWith(downloaded: 1).apply([a, b], downloadedIds: {2}).map((i) => i.id), [2]);
      expect(f.copyWith(downloaded: 2).apply([a, b], downloadedIds: {2}).map((i) => i.id), [1]);
      expect(f.copyWith(completed: 1).apply([a, b]).map((i) => i.id), [1]);
      expect(f.copyWith(completed: 2).apply([a, b]).map((i) => i.id), [2]);
      expect(f.copyWith(kind: 1).apply([a, b]).map((i) => i.id), [2]);
      expect(f.copyWith(kind: 2).apply([a, b]).map((i) => i.id), [1]);
      expect(f.copyWith(tracked: 1).apply([a, b], trackedIds: {1}).map((i) => i.id), [1]);
    });

    test('round-trips through its stored form and counts what is on', () {
      const f = MediaLibraryFilters(watched: 4, downloaded: 1, tracked: 2);
      expect(MediaLibraryFilters.decode(f.encode()), f);
      expect(f.activeCount, 3);
      expect(MediaLibraryFilters.decode('junk').activeCount, 0);
    });

    test('the filter bar puts active groups first; Kind only in Movies & TV, Tracked only with tracking', () {
      const f = MediaLibraryFilters(completed: 2);
      final groups = mediaFilterGroups(f, movies: false, hasTracking: false);
      expect(groups.first.key, 'c');
      expect(groups.first.selected, 1);
      expect(groups.map((g) => g.key), isNot(contains('m')));
      expect(groups.map((g) => g.key), isNot(contains('t')));
      expect(mediaFilterGroups(f, movies: true, hasTracking: true).map((g) => g.key), containsAll(['m', 't']));
      expect(applyMediaFilterGroup('u', 1, f).watched, 4);
      expect(applyMediaFilterGroup('r', 0, f).watched, 1);
      expect(applyMediaFilterGroup('c', null, f).completed, 0);
    });
  });

  test('category sorts round-trip, and the arrow follows the order', () {
    final sorts = {3: (MediaLibrarySort.title, true), 7: (MediaLibrarySort.dateAdded, false)};
    expect(MediaCategorySorts.decode(MediaCategorySorts.encode(sorts)), sorts);
    expect(MediaCategorySorts.decode(''), isEmpty);
    expect(MediaLibrarySort.title.ascending(reversed: false), isTrue);
    expect(MediaLibrarySort.lastWatched.ascending(reversed: false), isFalse);
    expect(MediaLibrarySort.lastWatched.ascending(reversed: true), isTrue);
  });

  testWidgets('Anime gets the Manga sheet: Filter, Sort, Display and Categories under "Library"', (tester) async {
    final container = await _pumpSheet(tester, LibraryMode.anime);
    expect(find.text('Library'), findsOneWidget);
    for (final t in ['Filter', 'Sort', 'Display', 'Categories']) {
      expect(find.text(t), findsWidgets);
    }
    // Filter.
    expect(find.text('Unwatched'), findsOneWidget);
    expect(find.text('Downloaded'), findsOneWidget);
    expect(find.text('Tracked'), findsOneWidget);
    expect(find.text('Kind'), findsNothing);

    // Sort: tapping the current sort flips it; the footer as Manga's.
    await _segment(tester, 'Sort');
    expect(find.text('Sorts every category. Each category header can also pick its own sort.'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.arrow_down), findsOneWidget);
    await tester.tap(find.text('Last watched'));
    await tester.pump();
    expect(container.read(mediaLibraryDisplayProvider).reversed, isTrue);
    expect(find.byIcon(CupertinoIcons.arrow_up), findsOneWidget);
    await tester.tap(find.text('Title'));
    await tester.pump();
    expect(container.read(mediaLibraryDisplayProvider).sort, MediaLibrarySort.title);

    // Display: layout, grid size, badges, Library sections (as Manga's), the Categories group, Group anime seasons.
    await _segment(tester, 'Display');
    for (final t in [
      'Layout',
      'Grid size',
      'New episodes badge',
      'Download badge',
      'Tracker status badge',
      'Library sections',
      'Category layout',
      'Show number of items',
      'Category header',
      'Group anime seasons',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(container.read(mediaLibraryDisplayProvider).layout, LibraryLayout.comfortableGrid);
    expect(container.read(mediaLibraryDisplayProvider).categoryLayout, MediaCategoryLayout.tabs);
    expect(find.text('Continue watching'), findsNothing);
    expect(find.text('1 shown'), findsOneWidget);

    // Library sections pushes inside the sheet, where Continue watching is switched off.
    await tester.tap(find.text('Library sections'));
    await tester.pumpAndSettle();
    expect(find.text('Continue watching'), findsOneWidget);
    await tester.tap(find.byType(SettingsSwitch));
    await tester.pumpAndSettle();
    expect(container.read(mediaLibraryDisplayProvider).showsContinue, isFalse);
    // Back to Display (the sheet's own navigator, as its back button does).
    tester.state<NavigatorState>(find.ancestor(of: find.text('Continue watching'), matching: find.byType(Navigator)).first).pop();
    await tester.pumpAndSettle();
    expect(find.text('None'), findsOneWidget);

    // Categories: the inline editor.
    await _segment(tester, 'Categories');
    expect(find.text('Watching'), findsOneWidget);
    expect(find.text('Swipe to rename or delete. Hold and drag to reorder.'), findsOneWidget);
  });

  testWidgets('Movies & TV adds the Kind filter and has no Group anime seasons', (tester) async {
    await _pumpSheet(tester, LibraryMode.moviesTV);
    expect(find.text('Kind'), findsOneWidget);
    await _segment(tester, 'Display');
    expect(find.text('Group anime seasons'), findsNothing);
  });

  test('a reload drops titles that left the library from the selection (iOS formIntersection)', () {
    final container = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    ]);
    addTearDown(container.dispose);
    final n = container.read(mediaSelectionProvider.notifier);
    n.begin(1);
    n.addAll([2, 3]);
    n.prune({1, 3, 9});
    expect(container.read(mediaSelectionProvider), {1, 3});
  });
}

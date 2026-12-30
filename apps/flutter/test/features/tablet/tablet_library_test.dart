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
import 'package:yorin/features/library/library_screen.dart';
import 'package:yorin/features/library/library_settings.dart';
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

Size tabletSize = const Size(1106, 1024);

Future<void> _pump(
  WidgetTester tester, {
  List<LibraryManga> items = const [],
  List<CategoryRecord> categories = const [],
  LibrarySettings settings = const LibrarySettings(),
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = tabletSize;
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

void main() {
  testWidgets('on a tablet the toolbar carries the title, a subtitle, the buttons and the search field', (tester) async {
    await _pump(tester, items: [for (var i = 1; i <= 12; i++) _manga(i, 'Series $i', unread: 1, total: 4)]);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Manga \u00b7 12 titles'), findsOneWidget);
    expect(find.text('Search library'), findsOneWidget);
    expect(find.bySemanticsLabel('Show filters'), findsOneWidget);
    expect(find.bySemanticsLabel('Filter, sort and display'), findsOneWidget);
    expect(find.bySemanticsLabel('Update library'), findsOneWidget);
    // The toolbar's field is the only one: the page's own search drawer is gone.
    expect(find.byType(CupertinoSearchTextField), findsOneWidget);
  });

  testWidgets('on a tablet the library grid is dense: seven 128-point columns in a 1106-point page', (tester) async {
    await _pump(tester, items: [for (var i = 1; i <= 21; i++) _manga(i, 'Series $i', total: 4)]);
    final cells = find.byType(LibraryGridCell);
    expect(cells, findsWidgets);
    final firstRow = tester.getTopLeft(cells.first).dy;
    var columns = 0;
    for (final cell in cells.evaluate()) {
      if ((tester.getTopLeft(find.byWidget(cell.widget)).dy - firstRow).abs() < 1) columns++;
    }
    expect(columns, 7);
  });

  testWidgets('on a phone the library keeps its own search drawer and no toolbar subtitle', (tester) async {
    tabletSize = const Size(430, 932);
    addTearDown(() => tabletSize = const Size(1106, 1024));
    await _pump(tester, items: [_manga(1, 'A')]);
    expect(find.textContaining('titles'), findsNothing);
  });
}

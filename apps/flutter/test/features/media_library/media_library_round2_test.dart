// Library round 2: Anime and Movies & TV mirror the Manga library (paging, headers, the taken-name alert, the Tracked
// group), and the Manga covers' spoken badges.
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
import 'package:yorin/features/library/library_cells.dart' show CoverBadgeData;
import 'package:yorin/features/library/library_logic.dart' show TrackStatusBadge;
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_library/media_library.dart';

MediaLibraryItem _item(int id) => MediaLibraryItem(id: id, title: 'T$id', seen: 0, unseen: 0, total: 0, status: 0, kind: MediaKind.anime);

Widget _app(ProviderContainer container, Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return UncontrolledProviderScope(
    container: container,
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
    ),
  );
}

void main() {
  test('Manga covers speak their badges (iOS spokenLabel)', () {
    const badges = CoverBadgeData(unread: 12, showUnread: 2, downloaded: true, status: TrackStatusBadge.reading, stalled: true);
    expect(badges.spokenLabel('Berserk'), 'Berserk, 12 unread, downloaded, ${TrackStatusBadge.reading.title}, Stalled');
    expect(const CoverBadgeData(unread: 3).spokenLabel('Berserk'), 'Berserk');
    expect(const CoverBadgeData(local: true).spokenLabel('X'), 'X, local');
  });

  testWidgets('Tabs and Title only page through the categories, pushing from the side they lie on', (tester) async {
    final data = MediaLibraryData(
      loaded: true,
      items: [_item(1), _item(2)],
      tabs: [
        MediaLibraryTab(id: 10, name: 'Watching', items: [_item(1)]),
        MediaLibraryTab(id: 20, name: 'Plan to watch', items: [_item(2)]),
      ],
    );
    final container = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
      mediaLibraryDataProvider(LibraryMode.anime).overrideWithValue(data),
    ]);
    addTearDown(container.dispose);
    late WidgetRef captured;
    await tester.pumpWidget(_app(container, Consumer(builder: (context, ref, _) {
      captured = ref;
      return const SizedBox();
    })));

    expect(MediaLibraryPaging.pages(captured, LibraryMode.anime), isTrue);
    expect(MediaLibraryPaging.pages(captured, LibraryMode.novels), isFalse);

    MediaLibraryPaging.step(captured, LibraryMode.anime, 1);
    expect(container.read(mediaSelectedTabProvider(LibraryMode.anime)), 20);
    expect(container.read(mediaPageSwitchProvider(LibraryMode.anime))?.forward, isTrue);

    // Past the last category nothing changes.
    MediaLibraryPaging.step(captured, LibraryMode.anime, 1);
    expect(container.read(mediaSelectedTabProvider(LibraryMode.anime)), 20);

    MediaLibraryPaging.step(captured, LibraryMode.anime, -1);
    expect(container.read(mediaSelectedTabProvider(LibraryMode.anime)), 10);
    expect(container.read(mediaPageSwitchProvider(LibraryMode.anime))?.forward, isFalse);
  });

  testWidgets('a media category header: count always in the paged layouts, no picker, Update category in the sort menu', (tester) async {
    final container = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    ]);
    addTearDown(container.dispose);
    var updated = 0;
    final pages = <int>[];
    await tester.pumpWidget(_app(
      container,
      CupertinoPageScaffold(
        child: Center(
          child: MediaCategoryHeader(
            name: 'Watching',
            count: 4,
            showCount: false,
            collapsible: false,
            collapsed: false,
            sort: MediaLibrarySort.title,
            ascending: true,
            onToggle: () {},
            onSetSort: (_) {},
            onUpdate: () => updated++,
            onPage: pages.add,
          ),
        ),
      ),
    ));
    expect(find.text('4'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.chevron_down), findsNothing);

    final semantics = tester.getSemantics(find.bySemanticsLabel('Watching'));
    final actions = semantics.getSemanticsData().customSemanticsActionIds ?? const [];
    expect(actions.length, 3);

    await tester.tap(find.text('Title'));
    await tester.pumpAndSettle();
    expect(find.text('Update category'), findsOneWidget);
    await tester.tap(find.text('Update category'));
    await tester.pumpAndSettle();
    expect(updated, 1);
  });

  testWidgets('the media Categories tab refuses a taken name with "That name is taken"', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
      mediaCategoriesProvider.overrideWith(
        (ref) => Stream.value(const [MediaCategoryRecord(id: 1, name: 'Watching', order: 0, syncUuid: 'a')]),
      ),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(_app(container, const MediaLibraryOptionsSheet(mode: LibraryMode.anime)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Categories').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(find.byType(CupertinoTextField).last, 'watching');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('That name is taken'), findsOneWidget);
    expect(find.text('Another category already has this name.'), findsOneWidget);
  });
}

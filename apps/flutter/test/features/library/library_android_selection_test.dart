// Android's library selection (Mihon LibraryTab / LibraryToolbar): Download (the next chapters, unread, bookmarked)
// and Migrate in the bottom bar, "Select inverse" beside "Select all". iOS has none of them.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/chapter_repository.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/sources/manga_source.dart' show sourceByIdProvider;
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/library/library_downloads.dart';
import 'package:yorin/features/library/library_providers.dart';
import 'package:yorin/features/library/library_screen.dart';

ChapterRecord _chapter(int id, int order, {bool read = false, bool bookmark = false}) =>
    ChapterRecord(id: id, mangaId: 1, url: '/c$id', name: 'C$id', sourceOrder: order, read: read, bookmark: bookmark);

class _Gateway implements DownloadsGateway {
  _Gateway(this.busy);
  final Map<int, Set<int>> busy;
  final queued = <int, List<int>>{};

  @override
  bool get available => true;
  @override
  Stream<Map<int, ChapterDownloadStatus>> watch(int mangaId) =>
      Stream.value({for (final id in busy[mangaId] ?? const <int>{}) id: const ChapterDownloadStatus(DownloadState.queued)});
  @override
  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) =>
      queued[manga.id!] = [for (final c in chapters) c.id!];
  @override
  void delete(List<ChapterRecord> chapters, MangaRecord manga, {required String sourceName}) {}
  @override
  void cancel(ChapterRecord chapter) {}
  @override
  Future<int?> downloadedPageCount(ChapterRecord chapter, MangaRecord manga) async => null;
}

LibraryManga _item(int id, {int source = 1}) => LibraryManga(
      manga: MangaRecord(id: id, source: source, url: '/$id', title: 'T$id'),
      unread: 1,
      read: 0,
      bookmarks: 0,
      totalChapters: 1,
      lastRead: 0,
      latestFetch: 0,
      categoryIds: const [],
    );

void main() {
  group('the Download menu picks', () {
    // Source order 0 is the newest chapter; reading starts at the highest order.
    final chapters = [
      _chapter(1, 5, read: true),
      _chapter(2, 4),
      _chapter(3, 3, bookmark: true),
      _chapter(4, 2),
      _chapter(5, 1, bookmark: true, read: true),
      _chapter(6, 0),
    ];
    List<int> ids(LibraryDownloadAction a, [Set<int> busy = const {}]) => [for (final c in a.pick(chapters, busy)) c.id!];

    test('the next unread chapters, oldest first', () {
      expect(ids(LibraryDownloadAction.next1), [2]);
      expect(ids(LibraryDownloadAction.next5), [2, 3, 4, 6]);
      expect(ids(LibraryDownloadAction.unread), [2, 3, 4, 6]);
    });

    test('queued or downloaded chapters are skipped before the count is taken', () {
      expect(ids(LibraryDownloadAction.next1, {2}), [3]);
      expect(ids(LibraryDownloadAction.next25, {2, 3}), [4, 6]);
    });

    test('bookmarked takes read ones too', () {
      expect(ids(LibraryDownloadAction.bookmarked), [3, 5]);
      expect(ids(LibraryDownloadAction.bookmarked, {3}), [5]);
    });
  });

  test('select inverse selects what was not selected', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final selection = container.read(librarySelectionProvider.notifier)..begin(2);
    selection.invert({1, 2, 3});
    expect(container.read(librarySelectionProvider).ids, {1, 3});
    selection.invert({1, 2, 3});
    expect(container.read(librarySelectionProvider).ids, {2});
  });

  test('downloading the selection queues each series, skipping the local source and busy chapters', () async {
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final first = MangaRepository(db).save(MangaRecord(source: 1, url: '/a', title: 'A', favorite: true));
    final second = MangaRepository(db).save(MangaRecord(source: 1, url: '/b', title: 'B', favorite: true));
    final local = MangaRepository(db).save(MangaRecord(source: 0, url: '/l', title: 'L', favorite: true));
    final repo = ChapterRepository(db);
    for (final m in [first, second, local]) {
      repo.insertAll([
        for (var i = 0; i < 3; i++) ChapterRecord(mangaId: m.id!, url: '${m.url}/$i', name: 'C$i', sourceOrder: i),
      ]);
    }
    final firstChapters = repo.chaptersOf(first.id!);
    final gateway = _Gateway({first.id!: {firstChapters.firstWhere((c) => c.sourceOrder == 2).id!}});
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      downloadsGatewayProvider.overrideWithValue(gateway),
      sourceByIdProvider.overrideWith((ref, id) => null),
    ]);
    addTearDown(container.dispose);
    await downloadLibrarySelection(container, [first.id!, second.id!, local.id!], LibraryDownloadAction.next1);
    // First: the oldest is busy, so the next one is queued; second: its oldest; the local source: nothing.
    expect(gateway.queued[first.id!], [firstChapters.firstWhere((c) => c.sourceOrder == 1).id]);
    expect(gateway.queued[second.id!], hasLength(1));
    expect(gateway.queued.containsKey(local.id!), isFalse);
  });

  Future<ProviderContainer> pump(WidgetTester tester, TargetPlatform platform) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
          libraryProvider.overrideWith((ref) => Stream.value([_item(1), _item(2), _item(3)])),
          categoriesProvider.overrideWith((ref) => Stream.value(const <CategoryRecord>[])),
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
    final container = ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)));
    container.read(librarySelectionProvider.notifier).begin(1);
    await tester.pump(const Duration(milliseconds: 100));
    return container;
  }

  testWidgets('on Android the selection has Select inverse, Download and Migrate', (tester) async {
    final container = await pump(tester, TargetPlatform.android);
    expect(find.bySemanticsLabel('Download'), findsOneWidget);
    expect(find.bySemanticsLabel('Migrate'), findsOneWidget);
    await tester.tap(find.text('Select inverse'));
    await tester.pump();
    expect(container.read(librarySelectionProvider).ids, {2, 3});
  });

  testWidgets('on iPhone it has none of them', (tester) async {
    await pump(tester, TargetPlatform.iOS);
    expect(find.text('Select inverse'), findsNothing);
    expect(find.bySemanticsLabel('Download'), findsNothing);
    expect(find.bySemanticsLabel('Migrate'), findsNothing);
    expect(find.bySemanticsLabel('Remove'), findsOneWidget);
  });
}

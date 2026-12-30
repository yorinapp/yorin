import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart' show AppTheme;
import 'package:yorin/features/details/chapter_row.dart';
import 'package:yorin/features/details/chapter_swipe.dart';
import 'package:yorin/features/details/details_hooks.dart';
import 'package:yorin/features/recents/row_swipe_actions.dart';
import 'package:yorin/features/settings/settings_keys.dart';

Widget _row({ChapterSwipeAction? right, ChapterSwipeAction? left, ChapterDownloadStatus? download, bool bookmarked = false}) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return YorinTheme(
    palette: palette,
    dark: false,
    child: CupertinoApp(
      theme: cupertinoTheme(palette, dark: false),
      home: CupertinoPageScaffold(
        child: ChapterRow(
          chapter: ChapterRecord(id: 1, mangaId: 1, url: '/1', name: 'One', bookmark: bookmarked),
          title: 'One',
          onTap: () {},
          download: download,
          onDownload: () {},
          onToggleRead: () {},
          onToggleBookmark: () {},
          swipeRight: right ?? ChapterSwipeAction.toggleRead,
          swipeLeft: left ?? ChapterSwipeAction.toggleBookmark,
        ),
      ),
    ),
  );
}

void main() {
  test('Android\'s names and defaults: right reads, left bookmarks', () {
    expect(AppSettingKeys.chapterSwipeRight.name, 'pref_chapter_swipe_start_action');
    expect(AppSettingKeys.chapterSwipeLeft.name, 'pref_chapter_swipe_end_action');
    final c = ProviderContainer(overrides: [
      settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
    ]);
    addTearDown(c.dispose);
    expect(c.read(chapterSwipeRightProvider), ChapterSwipeAction.toggleRead);
    expect(c.read(chapterSwipeLeftProvider), ChapterSwipeAction.toggleBookmark);
    expect(ChapterSwipeAction.parse('Download', ChapterSwipeAction.toggleRead), ChapterSwipeAction.download);
    expect(ChapterSwipeAction.parse('nonsense', ChapterSwipeAction.toggleRead), ChapterSwipeAction.toggleRead);
  });

  test('a chosen action is read from the store', () async {
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(AppSettingKeys.chapterSwipeRight, 'Disabled');
    await store.set(AppSettingKeys.chapterSwipeLeft, 'Download');
    final c = ProviderContainer(overrides: [settingsStoreProvider.overrideWithValue(AsyncData(store))]);
    addTearDown(c.dispose);
    expect(c.read(chapterSwipeRightProvider), ChapterSwipeAction.disabled);
    expect(c.read(chapterSwipeLeftProvider), ChapterSwipeAction.download);
  });

  testWidgets('by default the row has a read button on the right swipe and a bookmark on the left', (tester) async {
    await tester.pumpWidget(_row());
    final swipe = tester.widget<RowSwipeActions>(find.byType(RowSwipeActions));
    expect(swipe.leading.single.label, 'Read');
    expect(swipe.trailing.single.label, 'Bookmark');
  });

  testWidgets('the swaps and Disabled change which edge has a button', (tester) async {
    await tester.pumpWidget(_row(right: ChapterSwipeAction.toggleBookmark, left: ChapterSwipeAction.disabled));
    final swipe = tester.widget<RowSwipeActions>(find.byType(RowSwipeActions));
    expect(swipe.leading.single.label, 'Bookmark');
    expect(swipe.trailing, isEmpty);
  });

  testWidgets('both edges disabled leaves no swipe at all', (tester) async {
    await tester.pumpWidget(_row(right: ChapterSwipeAction.disabled, left: ChapterSwipeAction.disabled));
    expect(find.byType(RowSwipeActions), findsNothing);
  });

  testWidgets('Download swipes download, or delete once downloaded; no downloads package, no button', (tester) async {
    await tester.pumpWidget(_row(left: ChapterSwipeAction.download, download: ChapterDownloadStatus.none));
    expect(tester.widget<RowSwipeActions>(find.byType(RowSwipeActions)).trailing.single.label, 'Download');
    await tester.pumpWidget(_row(left: ChapterSwipeAction.download, download: const ChapterDownloadStatus(DownloadState.downloaded)));
    expect(tester.widget<RowSwipeActions>(find.byType(RowSwipeActions)).trailing.single.label, 'Delete download');
    await tester.pumpWidget(_row(left: ChapterSwipeAction.download));
    expect(tester.widget<RowSwipeActions>(find.byType(RowSwipeActions)).trailing, isEmpty);
  });
}

// Parity capture of the Library tab root, as `design-reference/ios/library-manga-*.png` (the iOS libnav seed: The
// Potion Contest in Default, Reading 1-2 and Webtoons in Reading) and the mode menu open
// (`mode-switch-*.png`). Copy this file for another screen: the demo data as overrides, `tab:` for a tab root, and
// `prepare:` to scroll or open something before the shot. Writes to `design-reference/flutter-ios/`.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/repositories/manga_repository.dart';
import 'package:yorin/features/library/library_screen.dart';

import 'parity_harness.dart';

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

/// The iOS libnav seed, without its covers (no network in a test).
final _library = [
  _manga(1, 'The Potion Contest', unread: 1, read: 0, total: 1, lastRead: 100),
  for (var i = 1; i <= 14; i++)
    _manga(10 + i, i <= 2 ? 'Reading $i' : 'Webtoon $i', unread: 2, read: 1, total: 3, lastRead: i <= 6 ? 90 - i : 0, categories: [1]),
];

final _overrides = [
  libraryProvider.overrideWith((ref) => Stream.value(_library)),
  categoriesProvider.overrideWith((ref) => Stream.value(const [CategoryRecord(id: 1, name: 'Reading', order: 0)])),
];

void main() {
  setUpAll(loadParityFonts);

  parityCapture('library-manga', tab: ParityTab.library, overrides: _overrides, (context) => const LibraryScreen());

  parityCapture(
    'mode-switch',
    tab: ParityTab.library,
    overrides: _overrides,
    (context) => const LibraryScreen(),
    prepare: (tester) async {
      await tester.tap(find.text('Manga').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}

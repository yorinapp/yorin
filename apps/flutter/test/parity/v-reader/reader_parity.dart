// Shared demo data of the reader parity captures: "Strip Test", Chapter 01 of 30 pages, each a tall page of green
// bands on black, as the iPhone app's reader debug seed (`design-reference/ios/reader-*.png`).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/page_loader.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_screen.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/sources/demo/demo_images.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import '../../features/harness.dart';

/// The page of the seed: 200 x 1200, bands a quarter of the width tall, green on black.
final _page = bmpDataUri(encodeBmp(200, 1200, (x, y) => (y ~/ 50).isEven ? 0x9FF0C2 : 0x000000));

class StripTestSource extends DemoSource {
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async =>
      [for (var i = 0; i < 30; i++) ReaderPage(index: i, url: 'strip:$i', imageUrl: _page)];
}

final stripSource = StripTestSource();

final stripArgs = ReaderArgs(
  sourceId: stripSource.id,
  manga: const SourceManga(url: '/strip-test', title: 'Strip Test'),
  chapters: const [
    SourceChapter(url: '/strip-test/2', name: 'Chapter 02', chapterNumber: 2),
    SourceChapter(url: '/strip-test/1', name: 'Chapter 01', chapterNumber: 1),
  ],
  chapterIndex: 1,
);

List<Override> readerOverrides() => [
      ...sourceOverrides([stripSource]),
      pageDiskCacheProvider.overrideWithValue(null),
    ];

ProviderContainer readerContainer(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(ReaderScreen)));

/// Sets the reading mode and shows (or hides) the menu.
Future<void> readerPrepare(WidgetTester tester, {required ReadingMode mode, bool menu = true}) async {
  // The tap zones show when a new reader first opens; the iOS captures are past that.
  await tester.pump(const Duration(seconds: 3));
  final notifier = readerContainer(tester).read(readerProvider(stripArgs).notifier);
  notifier.setMode(mode);
  await tester.pump(const Duration(milliseconds: 100));
  notifier.setMenu(menu);
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

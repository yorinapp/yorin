
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/downloads/download_network.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/novels/reader/novel_volume_keys.dart';
import 'package:yorin/features/reader/page_loader.dart';
import 'package:yorin/features/reader/paged_viewer.dart';
import 'package:yorin/features/reader/reader_android_options.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_items.dart';
import 'package:yorin/features/reader/reader_page_image.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/reader/webtoon_viewer.dart';
import 'package:yorin/sources/demo/demo_images.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import '../harness.dart';

class _FixedOptions extends ReaderAndroidOptionsNotifier {
  _FixedOptions(this.options);
  final ReaderAndroidOptions options;
  @override
  ReaderAndroidOptions build() => options;
}

class _Network implements DownloadNetwork {
  _Network({required this.expensive});
  final bool expensive;
  @override
  NetworkState get current => NetworkState(online: true, expensive: expensive);
  @override
  Stream<NetworkState> get changes => const Stream.empty();
  @override
  Future<bool> isCharging() async => true;
  @override
  Future<bool> allowsAutomatic({required bool onlyOnWifi}) async => true;
}

class _BmpSource extends DemoSource {
  @override
  Future<String> imageUrl(ReaderPage page) async => 'https://example.test/${page.index}.bmp';
}

KeyEvent _key(LogicalKeyboardKey key, {bool up = false}) => up
    ? KeyUpEvent(physicalKey: PhysicalKeyboardKey.audioVolumeUp, logicalKey: key, timeStamp: Duration.zero)
    : KeyDownEvent(physicalKey: PhysicalKeyboardKey.audioVolumeUp, logicalKey: key, timeStamp: Duration.zero);

void main() {
  group('options', () {
    test('defaults are the native ones', () {
      const o = ReaderAndroidOptions();
      expect(o.fullscreen, isTrue);
      expect(o.alwaysShowChapterTransition, isTrue);
      expect(o.loadAheadOnlyOverWifi, isTrue);
      expect(o.dualPageRotate, isFalse);
      expect(o.dualPageSplitWebtoon, isFalse);
      expect(o.webtoonDisableZoomOut, isFalse);
      expect(o.invertTappingWebtoon, 'NONE');
    });

    test('they round trip through the store under the native key names', () async {
      final store = SettingsStore(MemorySettingsBackend());
      const old = ReaderAndroidOptions();
      final changed = old.copyWith(
        fullscreen: false,
        alwaysShowChapterTransition: false,
        loadAheadOnlyOverWifi: false,
        dualPageRotate: true,
        dualPageRotateInvert: true,
        dualPageSplitWebtoon: true,
        dualPageInvertWebtoon: true,
        dualPageRotateWebtoon: true,
        dualPageRotateInvertWebtoon: true,
        webtoonDisableZoomOut: true,
        invertTappingWebtoon: 'BOTH',
      );
      await changed.save(store, old);
      expect(store.get(ReaderAndroidKeys.fullscreen), isFalse);
      expect(ReaderAndroidKeys.fullscreen.name, 'fullscreen');
      expect(ReaderAndroidKeys.dualPageRotateInvertWebtoon.name, 'pref_dual_page_rotate_invert_webtoon');
      expect(ReaderAndroidKeys.loadAheadOnlyOverWifi.name, 'pref_reader_load_ahead_only_over_wifi');
      expect(ReaderAndroidKeys.invertTappingWebtoon.name, 'reader_tapping_inverted_webtoon');
      final loaded = ReaderAndroidOptions.load(store);
      expect(loaded.fullscreen, isFalse);
      expect(loaded.alwaysShowChapterTransition, isFalse);
      expect(loaded.loadAheadOnlyOverWifi, isFalse);
      expect(loaded.dualPageRotate && loaded.dualPageRotateInvert, isTrue);
      expect(loaded.dualPageSplitWebtoon && loaded.dualPageInvertWebtoon, isTrue);
      expect(loaded.dualPageRotateWebtoon && loaded.dualPageRotateInvertWebtoon, isTrue);
      expect(loaded.webtoonDisableZoomOut, isTrue);
      expect(loaded.invertTappingWebtoon, 'BOTH');
    });

    test('rotating wins over splitting, and the invert turns the other way', () {
      const rotate = ReaderAndroidOptions(dualPageSplit: true, dualPageRotate: true);
      expect(rotate.pagedSplits, isFalse);
      expect(rotate.pagedRotation, 1);
      expect(const ReaderAndroidOptions(dualPageRotate: true, dualPageRotateInvert: true).pagedRotation, 3);
      expect(const ReaderAndroidOptions(dualPageSplit: true).pagedSplits, isTrue);
      expect(const ReaderAndroidOptions().pagedRotation, 0);
      const strip = ReaderAndroidOptions(dualPageSplitWebtoon: true, dualPageRotateWebtoon: true, dualPageRotateInvertWebtoon: true);
      expect(strip.stripSplits, isFalse);
      expect(strip.stripFit.quarterTurns, 3);
    });

    test('the long strip has its own tap inversion', () {
      const o = ReaderAndroidOptions(invertTappingWebtoon: 'VERTICAL');
      expect(o.tapInversionFor(ReadingMode.webtoon, 'HORIZONTAL'), 'VERTICAL');
      expect(o.tapInversionFor(ReadingMode.continuousVertical, 'HORIZONTAL'), 'VERTICAL');
      expect(o.tapInversionFor(ReadingMode.rightToLeft, 'HORIZONTAL'), 'HORIZONTAL');
    });

    test('off Wi-Fi only a few pages load ahead and the next chapter waits', () {
      const o = ReaderAndroidOptions();
      expect(o.pagesAhead(10, onWifi: true), 10);
      expect(o.pagesAhead(10, onWifi: false), 4);
      expect(o.pagesAhead(2, onWifi: false), 2);
      expect(o.mayLoadChapterAhead(onWifi: false), isFalse);
      expect(o.mayLoadChapterAhead(onWifi: true), isTrue);
      const off = ReaderAndroidOptions(loadAheadOnlyOverWifi: false);
      expect(off.pagesAhead(10, onWifi: false), 10);
      expect(off.mayLoadChapterAhead(onWifi: false), isTrue);
    });
  });

  group('transitions', () {
    List<ReaderItem> items() => [
          for (var i = 0; i < 2; i++) PageItem(chapter: 1, index: i, page: ReaderPage(index: i, url: 'a$i')),
          const TransitionItem(from: 1, to: 0),
          PageItem(chapter: 0, index: 0, page: const ReaderPage(index: 0, url: 'b0')),
          const TransitionItem(from: 0),
        ];

    test('a transition into a loaded adjacent chapter goes', () {
      final out = ReaderItems.withoutSeamlessTransition(items(), 0, hasGap: (_, _) => false, position: 1);
      expect(out.length, 4);
      expect(out.whereType<TransitionItem>().single.from, 0);
    });

    test('it stays when chapters are missing between, or it is on screen', () {
      expect(ReaderItems.withoutSeamlessTransition(items(), 0, hasGap: (_, _) => true, position: 1).length, 5);
      expect(ReaderItems.withoutSeamlessTransition(items(), 0, hasGap: (_, _) => false, position: 2).length, 5);
      expect(ReaderItems.withoutSeamlessTransition(items(), 0, hasGap: (_, _) => false, position: 3).length, 5);
    });
  });

  group('reader controller on Android', () {
    final demo = DemoSource();

    Future<(ProviderContainer, ReaderArgs)> open({required ReaderAndroidOptions options, bool expensive = false}) async {
      debugReaderOnAndroid = true;
      addTearDown(() => debugReaderOnAndroid = null);
      final manga = await demo.details(const SourceManga(url: '/manga/0', title: ''));
      final chapters = await demo.chapters(manga);
      final args = ReaderArgs(sourceId: demo.id, manga: manga, chapters: chapters, chapterIndex: chapters.length - 1);
      final container = ProviderContainer(overrides: [
        ...sourceOverrides([demo]),
        readerAndroidOptionsProvider.overrideWith(() => _FixedOptions(options)),
        downloadNetworkProvider.overrideWithValue(_Network(expensive: expensive)),
      ]);
      addTearDown(container.dispose);
      container.listen(readerProvider(args), (_, _) {});
      await pumpEventQueue();
      return (container, args);
    }

    test('"Always show chapter transition" off leaves no card between loaded chapters', () async {
      final (container, args) = await open(options: const ReaderAndroidOptions(alwaysShowChapterTransition: false));
      final count = demo.pageCountOf(0, 1);
      container.read(readerProvider(args).notifier).setPage(count - 1);
      await pumpEventQueue();
      final state = container.read(readerProvider(args));
      expect(state.isLoaded(args.chapterIndex - 1), isTrue);
      // The first chapter's last page is followed by the next chapter's first page.
      expect(state.items[count], isA<PageItem>());
      expect((state.items[count] as PageItem).chapter, args.chapterIndex - 1);
      expect(state.items.whereType<TransitionItem>().length, 1);
    });

    test('with it on (the default) the card stays', () async {
      final (container, args) = await open(options: const ReaderAndroidOptions());
      final count = demo.pageCountOf(0, 1);
      container.read(readerProvider(args).notifier).setPage(count - 1);
      await pumpEventQueue();
      expect(container.read(readerProvider(args)).items[count], isA<TransitionItem>());
    });

    test('"Load ahead only on Wi-Fi" keeps the next chapter back on a cellular connection', () async {
      final (container, args) = await open(options: const ReaderAndroidOptions(), expensive: true);
      container.read(readerProvider(args).notifier).setPage(demo.pageCountOf(0, 1) - 1);
      await pumpEventQueue();
      expect(container.read(readerProvider(args)).isLoaded(args.chapterIndex - 1), isFalse);
    });

    test('on Wi-Fi, or with the setting off, it loads', () async {
      final (wifi, wifiArgs) = await open(options: const ReaderAndroidOptions());
      wifi.read(readerProvider(wifiArgs).notifier).setPage(demo.pageCountOf(0, 1) - 1);
      await pumpEventQueue();
      expect(wifi.read(readerProvider(wifiArgs)).isLoaded(wifiArgs.chapterIndex - 1), isTrue);
      final (cell, cellArgs) = await open(options: const ReaderAndroidOptions(loadAheadOnlyOverWifi: false), expensive: true);
      cell.read(readerProvider(cellArgs).notifier).setPage(demo.pageCountOf(0, 1) - 1);
      await pumpEventQueue();
      expect(cell.read(readerProvider(cellArgs)).isLoaded(cellArgs.chapterIndex - 1), isTrue);
    });
  });

  group('wide pages', () {
    test('the strip fit changes only wide pages', () {
      const rotate = StripFit(quarterTurns: 1);
      expect(rotate.shape(const Size(200, 100)), const Size(100, 200));
      expect(rotate.shape(const Size(100, 200)), const Size(100, 200));
      const split = StripFit(split: true);
      // Two halves, one above the other: half the width, twice the height.
      expect(split.shape(const Size(200, 100)), const Size(100, 200));
      expect(StripFit.none.shape(const Size(200, 100)), const Size(200, 100));
      expect(const StripFit(split: true, quarterTurns: 3).appliesTo(const Size(10, 10)), isFalse);
    });

    late PageLoader loader;
    late List<PageItem> pages;
    Future<void> prepare(WidgetTester tester, List<(int, int)> sizes) async {
      final source = _BmpSource();
      loader = PageLoader(
        source: source,
        fetch: (url, headers) async {
          final i = int.parse(url.split('/').last.split('.').first);
          return encodeBmp(sizes[i].$1, sizes[i].$2, (x, y) => 0);
        },
      );
      pages = [for (var i = 0; i < sizes.length; i++) PageItem(chapter: 0, index: i, page: ReaderPage(index: i, url: 'p$i'))];
      await tester.runAsync(() => Future.wait([for (final p in pages) loader.load(p.page)]));
    }

    test('a strip slot takes the turned or split shape', () async {
      final source = _BmpSource();
      final wide = PageLoader(source: source, fetch: (url, headers) async => encodeBmp(200, 100, (x, y) => 0));
      const page = ReaderPage(index: 0, url: 'p0');
      await wide.load(page);
      double height(StripFit fit) => ReaderPageImage.slotHeight(wide, page, width: 300, placeholder: 0, fit: fit);
      expect(height(StripFit.none), 150);
      expect(height(const StripFit(quarterTurns: 1)), 600);
      expect(height(const StripFit(split: true)), 600);
    });

    testWidgets('the paged reader turns a wide page and leaves a tall one', (tester) async {
      await prepare(tester, [(200, 100), (100, 200)]);
      Future<void> pump(int turns) async {
        await tester.pumpWidget(CupertinoApp(
          home: SizedBox(
            width: 400,
            height: 600,
            child: PagedViewer(
              items: pages,
              loader: loader,
              mode: ReadingMode.leftToRight,
              position: 0,
              onShown: (_) {},
              transition: (_, _) => const SizedBox(),
              rotateQuarterTurns: turns,
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 50));
      }

      await pump(0);
      expect(find.byType(RotatedBox), findsNothing);
      await pump(1);
      expect(find.byType(RotatedBox), findsOneWidget);
      expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 1);
      await pump(3);
      expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 3);
    });

    testWidgets('the long strip turns and splits wide pages on their own, and zoom out follows the setting', (tester) async {
      await prepare(tester, [(200, 100), (100, 200)]);
      Future<void> pump(StripFit fit, {bool zoomOut = false}) async {
        await tester.pumpWidget(CupertinoApp(
          home: SizedBox(
            width: 300,
            height: 600,
            child: WebtoonViewer(
              items: pages,
              loader: loader,
              controller: ScrollController(),
              position: 0,
              onShown: (_) {},
              transition: (_, _) => const SizedBox(),
              fit: fit,
              allowZoomOut: zoomOut,
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 50));
      }

      await pump(StripFit.none);
      expect(find.byType(RotatedBox), findsNothing);
      expect(tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).minScale, 1);
      await pump(const StripFit(quarterTurns: 1), zoomOut: true);
      expect(find.byType(RotatedBox), findsOneWidget);
      expect(tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).minScale, WebtoonViewer.zoomOutMin);
      await pump(const StripFit(split: true));
      expect(find.byType(RotatedBox), findsNothing);
      // The split page is two clipped halves, each a window on the whole page.
      expect(find.byType(OverflowBox), findsNWidgets(2));
    });
  });

  group('volume keys in the book reader', () {
    test('down turns forward, up back, and the key is consumed', () {
      final turns = <bool>[];
      void turn({required bool forward}) => turns.add(forward);
      expect(NovelVolumeKeys.handle(_key(LogicalKeyboardKey.audioVolumeDown), enabled: true, turn: turn), isTrue);
      expect(NovelVolumeKeys.handle(_key(LogicalKeyboardKey.audioVolumeUp), enabled: true, turn: turn), isTrue);
      expect(turns, [true, false]);
    });

    test('the key up is consumed without turning, so the volume does not change', () {
      var turns = 0;
      expect(NovelVolumeKeys.handle(_key(LogicalKeyboardKey.audioVolumeDown, up: true), enabled: true, turn: ({required forward}) => turns++), isTrue);
      expect(turns, 0);
    });

    test('off, or another key, is left alone', () {
      var turns = 0;
      void turn({required bool forward}) => turns++;
      expect(NovelVolumeKeys.handle(_key(LogicalKeyboardKey.audioVolumeDown), enabled: false, turn: turn), isFalse);
      expect(NovelVolumeKeys.handle(_key(LogicalKeyboardKey.arrowLeft), enabled: true, turn: turn), isFalse);
      expect(turns, 0);
    });
  });
}

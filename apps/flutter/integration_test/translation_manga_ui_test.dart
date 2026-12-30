// The comic reader's translation on a device: globe menu > Translate page, blur until translated, the Original /
// Translated switch, Retranslate, a vertical Japanese page, webtoon mode and the Minimal overlay's button. Real ML Kit
// text recognition on generated pages; the translation itself is a fixed dictionary (the real service is covered by
// manga_translation_test.dart).
//
//   flutter test integration_test/translation_manga_ui_test.dart -d <emulator> --flavor plain
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/app/routes.dart';
import 'package:yorin/data/translation/manga_translation.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/reader/page_loader.dart';
import 'package:yorin/features/reader/reader_args.dart';
import 'package:yorin/features/reader/reader_controller.dart';
import 'package:yorin/features/reader/reader_settings.dart';
import 'package:yorin/features/reader/reading_mode.dart';
import 'package:yorin/features/translation/translation_service.dart';
import 'package:yorin/sources/demo/demo_source.dart';

import 'support/demo_pages.dart';
import 'support/translation_ui_support.dart';

class _PagesSource extends DemoSource {
  _PagesSource(this.uris);
  final List<String> uris;

  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async => [
    for (var i = 0; i < uris.length; i++) ReaderPage(index: i, url: 'demo-page:$i', imageUrl: uris[i]),
  ];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('comic reader: translate, blur, toggle, retranslate, vertical page, webtoon, minimal', (tester) async {
    final pages = (await tester.runAsync(demoMangaPages))!;
    final source = _PagesSource([for (final p in pages) pngDataUri(p)]);
    final engine = DictEngine(
      dictionary: {
        '天気ですね': "It's nice weather today.",
        'どこへ': 'Where are you going?',
        'market': "I'm going to the market!",
        '散歩': 'Shall we go for a walk?',
        'いいですね': 'Sounds good! Let us go.',
        '市場': 'We have arrived at the market.',
        '新鮮': 'Look, fresh fish!',
      },
    );
    final args = ReaderArgs(
      sourceId: source.id,
      manga: const SourceManga(url: '/demo-comic', title: 'Demo comic'),
      chapters: const [SourceChapter(url: '/demo-comic/1', name: 'Chapter 1', chapterNumber: 1)],
      chapterIndex: 0,
    );
    final app = await bootApp(tester, overrides: [
      demoSourcesProvider.overrideWithValue([source]),
      pageDiskCacheProvider.overrideWithValue(null),
      mangaPageStoreProvider.overrideWithValue(MemoryMangaPageStore()),
      mangaTranslationHostProvider.overrideWith((ref) {
        final real = MangaTranslationHost(
          pages: MangaPageTranslator(
            translator: ref.watch(translatorProvider),
            ocr: ref.watch(mangaOcrProvider),
            renderer: ref.watch(mangaRendererProvider),
            store: ref.watch(mangaPageStoreProvider),
          ),
          engineFor: (_) async => engine,
          style: () => const MangaStyle(),
          minConfidence: () => 0.5,
          fastOcr: () => false,
          ahead: () => 1,
          blur: () => blur,
          setBlur: (v) => blur = v,
        );
        return real;
      }),
    ]);
    unawaited(app.container.read(routerProvider).push(Routes.reader, extra: args));
    await pumpFor(tester, const Duration(seconds: 5));
    final notifier = app.container.read(readerProvider(args).notifier);
    notifier.setMode(ReadingMode.rightToLeft);
    await pumpFor(tester, const Duration(seconds: 1));
    await shot(tester, 'manga-1-original');

    // Menu > globe > Translate page > sheet > Translate.
    notifier.setMenu(true);
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byIcon(CupertinoIcons.globe));
    await pumpFor(tester, const Duration(seconds: 1));
    await shot(tester, 'manga-2-globe-menu');
    await tapText(tester, 'Translate this page');
    await shot(tester, 'manga-3-translate-sheet');
    engine.delay = const Duration(seconds: 4);
    await tapText(tester, 'Translate');
    // Blur until translated, switched on while the page translates.
    await pumpFor(tester, const Duration(milliseconds: 1500));
    notifier.setMenu(false);
    await shot(tester, 'manga-4-translating-banner');
    engine.delay = Duration.zero;
    final loader = app.container.read(pageLoaderProvider(source.id))!;
    await pumpUntil(tester, () => loader.hasTranslation(ReaderPage(index: 0, url: 'demo-page:0', imageUrl: source.uris[0])), timeout: const Duration(seconds: 90));
    await pumpFor(tester, const Duration(seconds: 2));
    await shot(tester, 'manga-5-translated');

    // Original / Translated switch.
    notifier.setMenu(true);
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byIcon(CupertinoIcons.globe));
    await pumpFor(tester, const Duration(seconds: 1));
    await tapText(tester, 'Show original');
    notifier.setMenu(false);
    await shot(tester, 'manga-6-original-again');

    // Retranslate (OCR is reused) with Blur until translated on and a slow service.
    notifier.setMenu(true);
    await pumpFor(tester, const Duration(seconds: 1));
    await tester.tap(find.byIcon(CupertinoIcons.globe));
    await pumpFor(tester, const Duration(seconds: 1));
    await tapText(tester, 'Show translation');
    notifier.setMenu(true);
    await tester.tap(find.byIcon(CupertinoIcons.globe));
    await pumpFor(tester, const Duration(seconds: 1));
    await tapText(tester, 'Blur until translated');
    notifier.setMenu(true);
    await tester.tap(find.byIcon(CupertinoIcons.globe));
    await pumpFor(tester, const Duration(seconds: 1));
    engine.delay = const Duration(seconds: 5);
    await tapText(tester, 'Retranslate page');
    notifier.setMenu(false);
    await pumpFor(tester, const Duration(milliseconds: 1200));
    await shot(tester, 'manga-7-blurred-while-translating');
    engine.delay = Duration.zero;
    await pumpFor(tester, const Duration(seconds: 8));
    await shot(tester, 'manga-8-retranslated');

    // The vertical Japanese page (page 2, translated ahead).
    notifier.setPage(1);
    await pumpFor(tester, const Duration(seconds: 2));
    await pumpUntil(tester, () => loader.hasTranslation(ReaderPage(index: 1, url: 'demo-page:1', imageUrl: source.uris[1])), timeout: const Duration(seconds: 60));
    await pumpFor(tester, const Duration(seconds: 2));
    await shot(tester, 'manga-9-vertical-page');

    // Webtoon mode.
    notifier.setMode(ReadingMode.webtoon);
    await pumpFor(tester, const Duration(seconds: 3));
    await shot(tester, 'manga-10-webtoon');

    // The Minimal overlay has the globe too.
    notifier.setMode(ReadingMode.rightToLeft);
    app.container.read(readerSettingsProvider.notifier).update((s) => s.copyWith(overlayStyle: ReaderOverlayStyle.minimal));
    notifier.setMenu(true);
    await pumpFor(tester, const Duration(seconds: 2));
    await shot(tester, 'manga-11-minimal-overlay');
    expect(find.byIcon(CupertinoIcons.globe), findsWidgets);
  }, timeout: const Timeout(Duration(minutes: 12)));
}

bool blur = false;

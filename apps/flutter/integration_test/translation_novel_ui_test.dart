// The book reader's Translate chapter on a device, in paged and in continuous mode: a generated EPUB, the real Google
// endpoint (English to Spanish), the More menu, the three views. The web view only shows in a device screenshot, so
// the host takes them on each `SHOT <name>` line.
//
//   flutter test integration_test/translation_novel_ui_test.dart -d <emulator> --flavor plain
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:yorin/features/novels/reader/novel_reader_model.dart';
import 'package:yorin/app/router.dart';
import 'package:yorin/data/db/providers.dart' show novelRepositoryProvider;
import 'package:yorin/data/translation/translation_settings.dart';
import 'package:yorin/features/novels/books/book_importer.dart';
import 'package:yorin/features/novels/novels_routes.dart';
import 'package:yorin/features/novels/reader/novel_reader_settings.dart';
import 'package:yorin/features/novels/reader/novel_reader_storage.dart';

import 'support/translation_ui_support.dart';

const _paragraphs = [
  [
    'The lighthouse keeper woke before dawn, as he had done every morning for thirty years.',
    'He lit the stove, put the kettle on, and listened to the sea breathing against the rocks below.',
    'Today the fog was thicker than usual, and the foghorn answered itself from far across the water.',
    'He pulled on his heavy coat and climbed the narrow stairs to check the lamp one last time.',
    'Halfway up, he heard a small knock at the door, soft and uncertain, like a question.',
  ],
  [
    'A young woman stood outside with a lantern and a bag that was too large for her shoulders.',
    '"I am looking for the ferry," she said. "They told me it leaves from this island."',
    'The keeper smiled. "The ferry has not run since the spring storms. But you are welcome to tea."',
    'She hesitated, then stepped inside, and the room filled with the smell of salt and woodsmoke.',
  ],
  [
    'By noon the fog had lifted, and the whole bay glittered like a spilled box of coins.',
    'They walked the length of the pier together, speaking little, watching the gulls wheel overhead.',
    'In the evening he lit the great lamp, and its beam swept over the water, slow and patient.',
  ],
];

Uint8List _epub() {
  final a = Archive();
  void add(String name, String text, {bool store = false}) {
    final data = utf8.encode(text);
    a.addFile(store ? ArchiveFile.noCompress(name, data.length, data) : ArchiveFile(name, data.length, data));
  }

  add('mimetype', 'application/epub+zip', store: true);
  add('META-INF/container.xml', '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>');
  final manifest = StringBuffer('<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>');
  final spine = StringBuffer();
  final nav = StringBuffer();
  for (var i = 0; i < _paragraphs.length; i++) {
    manifest.write('<item id="c$i" href="ch$i.xhtml" media-type="application/xhtml+xml"/>');
    spine.write('<itemref idref="c$i"/>');
    nav.write('<li><a href="ch$i.xhtml">Chapter ${i + 1}</a></li>');
    add(
      'OEBPS/ch$i.xhtml',
      '<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter ${i + 1}</title></head><body><h1>Chapter ${i + 1}</h1>${[for (final p in _paragraphs[i]) '<p>$p</p>'].join()}</body></html>',
    );
  }
  add('OEBPS/nav.xhtml', '<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body><nav epub:type="toc"><ol>$nav</ol></nav></body></html>');
  add('OEBPS/content.opf', '<?xml version="1.0" encoding="utf-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">yorin-demo-lighthouse</dc:identifier><dc:title>The Lighthouse Keeper</dc:title><dc:creator>Demo Author</dc:creator><dc:language>en</dc:language></metadata><manifest>$manifest</manifest><spine>$spine</spine></package>');
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> run(WidgetTester tester, {required bool continuous}) async {
    final tag = continuous ? 'continuous' : 'paged';
    final file = (await tester.runAsync(() async {
      final d = await Directory.systemTemp.createTemp('yorin-book-ui');
      return File('${d.path}/lighthouse.epub')..writeAsBytesSync(_epub());
    }))!;
    final app = await bootApp(tester, prepare: (s) async {
      await s.set(TranslationKeys.target, 'es');
      final storage = NovelReaderStorage(s);
      storage.save(
        NovelReaderSettings.decode(jsonEncode({'mode': continuous ? 'scroll' : 'paged'}))!,
        novelId: 0,
        perTitle: false,
      );
      storage.continuousOn = continuous;
    });
    final importer = (await tester.runAsync(() => app.container.read(novelImporterProvider.future)))!;
    final book = (await tester.runAsync(() => importer.importBook(file)))!;
    final chapters = app.container.read(novelRepositoryProvider).chaptersOf(book.novelId);
    unawaited(app.container.read(routerProvider).push(NovelRoutes.reader(book.novelId, chapters.first.id!), extra: const NovelReaderArgs()));
    await pumpFor(tester, const Duration(seconds: 10));
    await shot(tester, 'book-$tag-1-original');

    Future<void> more() async {
      final model = NovelReaderModel.debugCurrent!;
      if (!model.chromeVisible) {
        model.bridge.onMessage!({'type': 'tapCentre'});
        await pumpFor(tester, const Duration(milliseconds: 1200));
      }
      final dpr = tester.view.devicePixelRatio;
      // The More button of the top bar (the bars are Flutter widgets above the web view).
      await tester.tapAt(Offset(980 / dpr, 228 / dpr));
      await pumpFor(tester, const Duration(milliseconds: 900));
    }

    await more();
    await shot(tester, 'book-$tag-2-more-menu');
    await tapText(tester, 'Translate chapter');
    await shot(tester, 'book-$tag-3-translate-sheet');
    await tapText(tester, 'Translate');
    await pumpFor(tester, const Duration(seconds: 3));
    await shot(tester, 'book-$tag-4-translating');
    // Done when the banner is gone (the real endpoint answers in a few seconds).
    await pumpUntil(tester, () => find.textContaining('Translating').evaluate().isEmpty, timeout: const Duration(seconds: 90));
    await pumpFor(tester, const Duration(seconds: 2));
    await shot(tester, 'book-$tag-5-translated');

    await more();
    await tapText(tester, 'Side by side');
    await shot(tester, 'book-$tag-6-side-by-side');
    await more();
    await tapText(tester, 'Original');
    await shot(tester, 'book-$tag-7-original-again');
  }

  testWidgets('book reader, paged mode', (tester) async => run(tester, continuous: false), timeout: const Timeout(Duration(minutes: 8)));
  testWidgets('book reader, continuous mode', (tester) async => run(tester, continuous: true), timeout: const Timeout(Duration(minutes: 8)));
}

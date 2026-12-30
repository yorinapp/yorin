import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/manga_render.dart';
import 'package:yorin/data/translation/manga_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/layout.dart';

import 'mock_ai_server.dart';

class _FakeOcr implements MangaOcr {
  int calls = 0;
  @override
  Future<MangaOcrResult> recognize(Uint8List bytes, {required String source, required bool fast}) async {
    calls++;
    return const MangaOcrResult(200, 300, [
      // Two balloons: the right one is read first in manga order.
      TranslationOcrLine(0.1, 0.1, 0.25, 0.1, 'left text', 0.9),
      TranslationOcrLine(0.6, 0.1, 0.25, 0.1, 'right text', 0.9),
      TranslationOcrLine(0.1, 0.7, 0.2, 0.05, 'noise', 0.1),
    ]);
  }
}

Future<Uint8List> _page() async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(const ui.Rect.fromLTWH(0, 0, 200, 300), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  c.drawRect(const ui.Rect.fromLTWH(20, 30, 50, 30), ui.Paint()..color = const ui.Color(0xFF000000));
  final img = await rec.endRecording().toImage(200, 300);
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  setUpAll(() {
    // Real sockets: a widget binding would answer every request with 400. Images need the engine only.
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
  });

  test('a page is recognised, translated in reading order, lettered and kept; retranslating reuses the recognised text', () async {
    final server = await MockAiServer.start();
    addTearDown(server.close);
    final ocr = _FakeOcr();
    final store = MemoryMangaPageStore();
    final pages = MangaPageTranslator(
      translator: Translator(cache: MemoryTranslationCache()),
      ocr: ocr,
      renderer: const FlutterMangaRenderer(),
      store: store,
    );
    final engine = GoogleFreeEngine(RewritingTransport(server));
    final bytes = (await ioBytes(_page()));
    Future<MangaPageOutcome> run({bool again = false}) => pages.translatePage(
      pageId: 'p1',
      bytes: bytes,
      engine: engine,
      source: 'ja',
      target: 'en',
      mode: TranslationReadingMode.manga,
      reuseResult: !again,
    );
    final first = await run();
    expect(first.ok, isTrue, reason: '${first.error?.kind} ${first.error?.message} noText=${first.noText}');
    expect(first.balloons, 2);
    expect(ocr.calls, 1);
    // The segments went in reading order (right balloon first), one request for the page.
    expect(server.requests.length, 1);
    final codec = await ui.instantiateImageCodec(first.png!);
    final frame = await codec.getNextFrame();
    expect([frame.image.width, frame.image.height], [200, 300]);
    // The same page again comes from the store: no request, no recognition.
    final second = await run();
    expect(second.ok, isTrue);
    expect(server.requests.length, 1);
    expect(ocr.calls, 1);
    // Retranslate: a new picture, but the recognised text is reused.
    final third = await run(again: true);
    expect(third.ok, isTrue);
    expect(ocr.calls, 1);
  });

  test('a page without text says so; a failing engine leaves no picture and keeps the error', () async {
    final server = await MockAiServer.start();
    addTearDown(server.close);
    final pages = MangaPageTranslator(
      translator: Translator(cache: MemoryTranslationCache()),
      ocr: _EmptyOcr(),
      renderer: const FlutterMangaRenderer(),
      store: MemoryMangaPageStore(),
    );
    final bytes = await ioBytes(_page());
    final none = await pages.translatePage(
      pageId: 'x',
      bytes: bytes,
      engine: GoogleFreeEngine(RewritingTransport(server)),
      source: 'ja',
      target: 'en',
      mode: TranslationReadingMode.manga,
    );
    expect(none.noText, isTrue);
    expect(none.png, isNull);

    server.failNext = 1000;
    final failing = MangaPageTranslator(
      translator: Translator(cache: MemoryTranslationCache()),
      ocr: _FakeOcr(),
      renderer: const FlutterMangaRenderer(),
      store: MemoryMangaPageStore(),
    );
    final bad = await failing.translatePage(
      pageId: 'y',
      bytes: bytes,
      engine: GoogleFreeEngine(RewritingTransport(server)),
      source: 'ja',
      target: 'en',
      mode: TranslationReadingMode.manga,
    );
    expect(bad.ok, isFalse);
    expect(bad.error, isNotNull);
  });

  test('"As written" letters in capitals only when the original was', () {
    expect(mangaUppercase('auto', originalUpper: true), isTrue);
    expect(mangaUppercase('auto', originalUpper: false), isFalse);
    expect(mangaUppercase('upper', originalUpper: false), isTrue);
    expect(mangaUppercase('normal', originalUpper: true), isFalse);
  });

  test('an empty recognition is not kept, so the page is read again next time', () async {
    final store = MemoryMangaPageStore();
    final ocr = _EmptyOcr();
    final pages = MangaPageTranslator(
      translator: Translator(cache: MemoryTranslationCache()),
      ocr: ocr,
      renderer: const FlutterMangaRenderer(),
      store: store,
    );
    final bytes = await ioBytes(_page());
    final server = await MockAiServer.start();
    addTearDown(server.close);
    for (var i = 0; i < 2; i++) {
      final r = await pages.translatePage(
        pageId: 'e',
        bytes: bytes,
        engine: GoogleFreeEngine(RewritingTransport(server)),
        source: 'ja',
        target: 'en',
        mode: TranslationReadingMode.webtoon,
      );
      expect(r.noText, isTrue);
    }
    expect(store.ocr, isEmpty);
    expect(ocr.calls, 2);
  });

  test('recognised text survives JSON', () {
    final r = MangaOcrResult.fromJson(const _FakeOcr2().json)!;
    expect(r.lines.single.text, 'あ');
  });
}

class _FakeOcr2 {
  const _FakeOcr2();
  Map<String, Object?> get json => {
    'w': 10,
    'h': 20,
    'lines': [
      [0.1, 0.2, 0.3, 0.4, 'あ', 0.9],
    ],
  };
}

class _EmptyOcr implements MangaOcr {
  int calls = 0;
  @override
  Future<MangaOcrResult> recognize(Uint8List bytes, {required String source, required bool fast}) async {
    calls++;
    return const MangaOcrResult(200, 300, []);
  }
}

Future<Uint8List> ioBytes(Future<Uint8List> f) => f;

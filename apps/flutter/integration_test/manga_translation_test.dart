// Manga translation on a real device or emulator: a generated page with Japanese and English balloons goes through
// ML Kit text recognition, the online engine (the real free endpoint) and the lettering. Prints the pages as
// base64 PNG between markers so the host can save them:
//
//   flutter test integration_test/manga_translation_test.dart -d <emulator> --dart-define=TRANSLATE_TARGET=en
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/translation/manga_ocr_mlkit.dart';
import 'package:yorin/data/translation/manga_render.dart';
import 'package:yorin/data/translation/manga_translation.dart';
import 'package:yorin/data/translation/translation_cache.dart';
import 'package:yorin/data/translation/translation_engines.dart';
import 'package:yorin/data/translation/translation_http.dart';
import 'package:yorin/data/translation/translator.dart';
import 'package:yorin/domain/translation/layout.dart';

const _target = String.fromEnvironment('TRANSLATE_TARGET', defaultValue: 'en');
const _source = String.fromEnvironment('OCR_SOURCE', defaultValue: 'auto');

Future<List<int>> _page() async {
  const w = 700.0, h = 1000.0;
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(const ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFFDDE8F2));
  for (var i = 0; i < 12; i++) {
    c.drawLine(ui.Offset(0, i * 90.0), ui.Offset(w, i * 90.0 + 140), ui.Paint()..color = const ui.Color(0xFFB9CBDD)..strokeWidth = 6);
  }
  void balloon(ui.Rect r, String text, {double size = 44}) {
    c.drawOval(r, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    c.drawOval(r, ui.Paint()..color = const ui.Color(0xFF000000)..style = ui.PaintingStyle.stroke..strokeWidth = 4);
    final p = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: size, color: const ui.Color(0xFF000000), height: 1.25)),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: r.width * 0.78);
    p.paint(c, ui.Offset(r.center.dx - p.width / 2, r.center.dy - p.height / 2));
  }

  balloon(const ui.Rect.fromLTWH(360, 60, 300, 260), '今日は\nいい天気\nですね');
  balloon(const ui.Rect.fromLTWH(40, 380, 420, 250), 'どこへ\n行くのですか？');
  balloon(const ui.Rect.fromLTWH(220, 700, 440, 240), 'I am going to\nthe market!', size: 40);
  final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
  return (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void _emit(String name, List<int> png) {
  final b64 = base64Encode(png);
  debugPrintSynchronously('PNG-BEGIN $name');
  for (var i = 0; i < b64.length; i += 800) {
    debugPrintSynchronously('PNG ${b64.substring(i, i + 800 > b64.length ? b64.length : i + 800)}');
  }
  debugPrintSynchronously('PNG-END $name');
}

void main() {
  testWidgets('a generated page is recognised, translated and lettered', (tester) async {
    await tester.runAsync(() async {
      final bytes = Uint8List.fromList(await _page());
      _emit('original', bytes);
      final ocr = MlKitMangaOcr();
      final recognised = await ocr.recognize(bytes, source: _source, fast: false);
      debugPrintSynchronously('OCR lines: ${[for (final l in recognised.lines) l.text]}');
      final pages = MangaPageTranslator(
        translator: Translator(cache: MemoryTranslationCache()),
        ocr: ocr,
        renderer: const FlutterMangaRenderer(),
        store: MemoryMangaPageStore(),
      );
      final out = await pages.translatePage(
        pageId: 'demo',
        bytes: bytes,
        engine: GoogleFreeEngine(DioTranslationTransport()),
        source: _source,
        target: _target,
        mode: TranslationReadingMode.manga,
      );
      debugPrintSynchronously('OUTCOME ok=${out.ok} balloons=${out.balloons} noText=${out.noText} error=${out.error?.message}');
      expect(out.ok, isTrue);
      _emit('translated-$_target', out.png!);
      await ocr.close();
    });
  }, timeout: const Timeout(Duration(minutes: 4)));
}

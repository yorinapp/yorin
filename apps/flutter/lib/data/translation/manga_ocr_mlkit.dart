/// Text recognition with Google ML Kit (Android and iOS): the script follows the From language, and tall webtoon
/// pages are read in tiles (manga_ocr_tiles.dart).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

import '../../domain/translation/layout.dart';
import 'manga_ocr_tiles.dart';
import 'manga_translation.dart';

/// The ML Kit script for a language code, null for `auto`.
TextRecognitionScript? mangaScriptFor(String source, {bool? ios}) {
  // The text recognition plugin links only the Latin recogniser on iOS (the other scripts need extra Swift packages).
  // iPhone reads pages with Vision instead (manga_ocr_vision.dart), so this is the fallback there.
  if (ios ?? Platform.isIOS) return source == 'auto' ? null : TextRecognitionScript.latin;
  return _androidScriptFor(source);
}

TextRecognitionScript? _androidScriptFor(String source) => switch (source) {
  'auto' => null,
  'ja' => TextRecognitionScript.japanese,
  'ko' => TextRecognitionScript.korean,
  'zh-Hans' || 'zh-Hant' => TextRecognitionScript.chinese,
  'hi' || 'mr' || 'ne' => TextRecognitionScript.devanagiri,
  _ => TextRecognitionScript.latin,
};

class MlKitMangaOcr implements MangaOcr {
  final _recognizers = <TextRecognitionScript, TextRecognizer>{};

  TextRecognizer _for(TextRecognitionScript s) => _recognizers.putIfAbsent(s, () => TextRecognizer(script: s));

  @override
  Future<MangaOcrResult> recognize(Uint8List bytes, {required String source, required bool fast}) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    codec.dispose();
    final width = image.width;
    final height = image.height;
    final tiles = mangaOcrTiles(width, height);
    final dir = await getTemporaryDirectory();
    final files = <File>[];
    try {
      // One file per tile: the page itself, or a crop of it for a tall webtoon page.
      for (final (top, h) in tiles) {
        final file = File('${dir.path}/yorin-ocr-${DateTime.now().microsecondsSinceEpoch}-$top.img');
        await file.writeAsBytes(tiles.length == 1 ? bytes : await _crop(image, top, h), flush: true);
        files.add(file);
      }
      final fixed = mangaScriptFor(source);
      // Detect: the Japanese recogniser reads kana, kanji and Latin; Korean and plain Latin are the fallbacks.
      final scripts = fixed != null
          ? [fixed]
          : Platform.isIOS
              ? [TextRecognitionScript.latin]
              : [TextRecognitionScript.japanese, TextRecognitionScript.korean, TextRecognitionScript.latin];
      for (final script in (fast ? scripts.take(1) : scripts)) {
        final read = <List<TranslationOcrLine>>[];
        for (var t = 0; t < tiles.length; t++) {
          final (top, h) = tiles[t];
          final recognised = await _for(script)
              .processImage(InputImage.fromFilePath(files[t].path))
              .timeout(const Duration(seconds: 45));
          read.add([
            for (final block in recognised.blocks)
              for (final line in block.lines)
                if (line.text.trim().isNotEmpty)
                  TranslationOcrLine(
                    (line.boundingBox.left / width).clamp(0.0, 1.0),
                    ((top + line.boundingBox.top) / height).clamp(0.0, 1.0),
                    (line.boundingBox.width / width).clamp(0.0, 1.0),
                    (line.boundingBox.height / height).clamp(0.0, 1.0),
                    line.text,
                    line.confidence ?? 1.0,
                  ),
          ]);
        }
        final lines = mangaJoinTiles(read);
        if (lines.isNotEmpty) return MangaOcrResult(width, height, lines);
      }
      return MangaOcrResult(width, height, const []);
    } finally {
      image.dispose();
      for (final f in files) {
        unawaited(f.delete().then((_) {}, onError: (Object _) {}));
      }
    }
  }

  /// Rows [top] … [top] + [h] of [image] as PNG bytes.
  static Future<Uint8List> _crop(ui.Image image, int top, int h) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      ui.Rect.fromLTWH(0, top.toDouble(), image.width.toDouble(), h.toDouble()),
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), h.toDouble()),
      ui.Paint(),
    );
    final picture = recorder.endRecording();
    final tile = await picture.toImage(image.width, h);
    picture.dispose();
    try {
      final png = await tile.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List();
    } finally {
      tile.dispose();
    }
  }

  Future<void> close() async {
    for (final r in _recognizers.values) {
      await r.close();
    }
    _recognizers.clear();
  }
}

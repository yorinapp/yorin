/// Text recognition with Apple's Vision framework on iPhone (the native app's `MangaOCR`): the From language picks
/// Vision's recogniser (Japanese, Korean and Chinese included), `auto` lets Vision detect it, and tall webtoon pages are
/// read in overlapping tiles on the native side (`packages/yorin_native_chrome`, `VisionOcr.swift`).
library;

import 'package:flutter/services.dart';

import '../../domain/translation/layout.dart';
import 'manga_translation.dart';

const _channel = MethodChannel('yorin_native_chrome/vision_ocr');

class VisionMangaOcr implements MangaOcr {
  VisionMangaOcr([MethodChannel? channel]) : _ch = channel ?? _channel;

  final MethodChannel _ch;

  @override
  Future<MangaOcrResult> recognize(Uint8List bytes, {required String source, required bool fast}) async {
    final reply = await _ch.invokeMapMethod<String, Object?>('recognize', {
      'bytes': bytes,
      'source': source,
      'quality': fast ? 'fast' : 'accurate',
    });
    if (reply == null) return const MangaOcrResult(0, 0, []);
    final rows = (reply['lines'] as List?) ?? const [];
    return MangaOcrResult(reply['width'] as int, reply['height'] as int, [
      for (final r in rows.cast<List<Object?>>())
        if ((r[4] as String).trim().isNotEmpty)
          TranslationOcrLine(
            (r[0] as num).toDouble(),
            (r[1] as num).toDouble(),
            (r[2] as num).toDouble(),
            (r[3] as num).toDouble(),
            r[4] as String,
            (r[5] as num).toDouble(),
          ),
    ]);
  }
}

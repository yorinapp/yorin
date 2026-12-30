/// Translating one comic or manga page (docs/translation-engine.md, Manga and comics): text recognition, balloons in
/// reading order from the shared core, translation with the neighbouring balloons as context, then covering and
/// lettering (manga_render.dart). The recognised text is kept on disk so "Retranslate" reuses it, and so is the
/// translated page.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../domain/translation/layout.dart';
import '../../domain/translation/llm.dart';
import '../../domain/translation/segments.dart';
import 'translation_engines.dart';
import 'translator.dart';

/// What the recogniser saw on a page.
class MangaOcrResult {
  const MangaOcrResult(this.width, this.height, this.lines);

  final int width;
  final int height;
  final List<TranslationOcrLine> lines;

  Map<String, Object?> toJson() => {
    'w': width,
    'h': height,
    'lines': [
      for (final l in lines) [l.x, l.y, l.w, l.h, l.text, l.confidence],
    ],
  };

  static MangaOcrResult? fromJson(Object? json) {
    if (json is! Map) return null;
    final lines = json['lines'];
    if (json['w'] is! int || json['h'] is! int || lines is! List) return null;
    return MangaOcrResult(json['w'] as int, json['h'] as int, [
      for (final l in lines)
        if (l is List && l.length == 6)
          TranslationOcrLine(
            (l[0] as num).toDouble(),
            (l[1] as num).toDouble(),
            (l[2] as num).toDouble(),
            (l[3] as num).toDouble(),
            l[4] as String,
            (l[5] as num).toDouble(),
          ),
    ]);
  }
}

abstract interface class MangaOcr {
  /// Reads [bytes] (an image file). [source] is a language code or `auto`; [fast] trades accuracy for speed.
  Future<MangaOcrResult> recognize(Uint8List bytes, {required String source, required bool fast});
}

/// How translated text is drawn.
class MangaStyle {
  const MangaStyle({this.font = '', this.textCase = 'auto', this.bold = true, this.size = 0, this.colors = 'page'});

  /// `""` = Comic, `clean`, `narrow`, `serif`, or a font family name.
  final String font;

  /// `auto` (like the original), `upper` or `normal`.
  final String textCase;
  final bool bold;

  /// 0 = like the original; else the size in points on a phone-wide page (14, 18, 24).
  final int size;

  /// `page` (the original's colours and outline) or `plain` (black or white by the balloon).
  final String colors;

  String get signature => '$font|$textCase|$bold|$size|$colors';
}

/// What [MangaRenderer.layout] finds on a page.
class MangaLayout {
  const MangaLayout(this.lines, this.balloons);

  final List<TranslationOcrLine> lines;
  final List<TranslationBalloon> balloons;
}

abstract interface class MangaRenderer {
  /// The page's balloons from its recognised [lines], read with the page's pixels: stray outline marks are taken
  /// off the lines, and a group that spans touching balloons is split per balloon. Returns the lines the balloons
  /// index and the balloons in reading order.
  Future<MangaLayout> layout(
    Uint8List bytes, {
    required List<TranslationOcrLine> lines,
    required TranslationReadingMode mode,
    required double minConfidence,
  });

  /// The page with each balloon's original letters cleared and its translation lettered: PNG bytes. [texts] are in
  /// balloon order; [lines] are the page's recognised lines (the balloons' `lines` index them). [skipEffects] leaves
  /// sound effects as drawn.
  Future<Uint8List> render(
    Uint8List bytes, {
    required List<TranslationBalloon> balloons,
    required List<String> texts,
    required List<TranslationOcrLine> lines,
    required String target,
    required TranslationReadingMode mode,
    required MangaStyle style,
    bool skipEffects = true,
  });
}

/// Where recognised text and finished pages are kept (not backed up; cleared with the translation cache).
abstract interface class MangaPageStore {
  Future<MangaOcrResult?> readOcr(String key);
  Future<void> writeOcr(String key, MangaOcrResult result);
  Future<Uint8List?> readPage(String key);
  Future<void> writePage(String key, Uint8List png);
}

class DiskMangaPageStore implements MangaPageStore {
  DiskMangaPageStore(this.directory);

  final Directory directory;

  File _file(String key, String ext) => File('${directory.path}/${key.substring(0, 2)}/$key.$ext');

  @override
  Future<MangaOcrResult?> readOcr(String key) async {
    try {
      final f = _file(key, 'ocr.json');
      return await f.exists() ? MangaOcrResult.fromJson(jsonDecode(await f.readAsString())) : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeOcr(String key, MangaOcrResult result) async {
    try {
      final f = _file(key, 'ocr.json');
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(result.toJson()));
    } on Object {
      // Not kept: the next retranslation reads the page again.
    }
  }

  @override
  Future<Uint8List?> readPage(String key) async {
    try {
      final f = _file(key, 'png');
      return await f.exists() ? await f.readAsBytes() : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writePage(String key, Uint8List png) async {
    try {
      final f = _file(key, 'png');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(png);
    } on Object {
      // Not kept: the page is made again when needed.
    }
  }
}

class MemoryMangaPageStore implements MangaPageStore {
  final ocr = <String, MangaOcrResult>{};
  final pages = <String, Uint8List>{};

  @override
  Future<MangaOcrResult?> readOcr(String key) async => ocr[key];
  @override
  Future<void> writeOcr(String key, MangaOcrResult result) async => ocr[key] = result;
  @override
  Future<Uint8List?> readPage(String key) async => pages[key];
  @override
  Future<void> writePage(String key, Uint8List png) async => pages[key] = png;
}

class MangaPageOutcome {
  const MangaPageOutcome({this.png, this.noText = false, this.error, this.cancelled = false, this.balloons = 0});

  /// The translated page; null when there was nothing to translate or the translation failed.
  final Uint8List? png;
  final bool noText;
  final TranslationException? error;
  final bool cancelled;
  final int balloons;

  bool get ok => png != null;
}

class MangaPageTranslator {
  MangaPageTranslator({required this.translator, required this.ocr, required this.renderer, required this.store});

  final Translator translator;
  final MangaOcr ocr;
  final MangaRenderer renderer;
  final MangaPageStore store;

  /// A stable key for a page, from the caller's own page identity.
  static String pageKey(String id) => sha256.convert(utf8.encode(id)).toString();

  Future<MangaPageOutcome> translatePage({
    required String pageId,
    required Uint8List bytes,
    required TranslationEngine engine,
    required String source,
    required String target,
    required TranslationReadingMode mode,
    MangaStyle style = const MangaStyle(),
    double minConfidence = translationMangaMinConfidence,
    bool fastOcr = false,
    bool reuseOcr = true,
    bool reuseResult = true,
    bool Function()? isCancelled,
  }) async {
    // Versioned: v2 reads tall webtoon pages in tiles, and letters with the original's look.
    final key = pageKey('ocr2:$pageId');
    final resultKey = pageKey('r2|$pageId|$source|$target|${engine.engineId}|${engine.model}|${mode.name}|${style.signature}|$minConfidence');
    if (reuseResult) {
      final done = await store.readPage(resultKey);
      if (done != null) return MangaPageOutcome(png: done);
    }
    var recognised = reuseOcr ? await store.readOcr(key) : null;
    if (recognised == null) {
      try {
        recognised = await ocr.recognize(bytes, source: source, fast: fastOcr);
      } on Object {
        return const MangaPageOutcome(
          error: TranslationException(TranslationErrorKind.unavailable, 'Text recognition failed'),
        );
      }
      // An empty result is not kept: a failed read is tried again next time.
      if (recognised.lines.isNotEmpty) await store.writeOcr(key, recognised);
    }
    if (isCancelled?.call() ?? false) return const MangaPageOutcome(cancelled: true);
    final layout = await renderer.layout(bytes, lines: recognised.lines, mode: mode, minConfidence: minConfidence);
    final balloons = layout.balloons;
    if (balloons.isEmpty) return const MangaPageOutcome(noText: true);
    // Balloon text is plain text; a segment per balloon, in reading order, so neighbours are the LLM's context.
    final segments = [for (final b in balloons) protectSegment(b.text, TranslationFormat.plain)];
    final outcome = await translator.translate(
      engine: engine,
      texts: [for (final s in segments) s.text],
      source: source,
      target: target,
      kind: TranslationContentKind.manga,
      isCancelled: isCancelled,
      // Retranslate asks the service again: the cached answers are the ones being replaced.
      useCache: reuseResult,
    );
    if (outcome.cancelled) return const MangaPageOutcome(cancelled: true);
    if (!outcome.complete) return MangaPageOutcome(error: outcome.error, balloons: balloons.length);
    final texts = [
      for (var i = 0; i < balloons.length; i++) restoreSegment(segments[i], outcome.texts[i]!, TranslationFormat.plain),
    ];
    final png = await renderer.render(
      bytes,
      balloons: balloons,
      texts: texts,
      lines: layout.lines,
      target: target,
      mode: mode,
      style: style,
      skipEffects: minConfidence > 0,
    );
    await store.writePage(resultKey, png);
    return MangaPageOutcome(png: png, balloons: balloons.length);
  }
}

/// What the comic reader needs, injected so the reader has no providers: the page translator, the engine for a mode
/// and the pictures settings.
class MangaTranslationHost {
  MangaTranslationHost({
    required this.pages,
    required this.engineFor,
    this.release = _noRelease,
    required this.style,
    required this.minConfidence,
    required this.fastOcr,
    required this.ahead,
    required this.blur,
    required this.setBlur,
  });

  final MangaPageTranslator pages;
  final Future<TranslationEngine> Function(String mode) engineFor;

  /// Frees what the engine holds (an on-device AI model) when the reader or player closes.
  final void Function() release;
  final MangaStyle Function() style;
  final double Function() minConfidence;
  final bool Function() fastOcr;

  /// `translation.manga.ahead`: pages translated after the one in view.
  final int Function() ahead;

  /// "Blur until translated".
  final bool Function() blur;
  final void Function(bool value) setBlur;
}

void _noRelease() {}

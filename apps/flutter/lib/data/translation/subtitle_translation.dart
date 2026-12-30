/// Translates a whole subtitle file cue by cue (docs/translation-engine.md, Subtitles): protect each cue, translate
/// from the current position first and the rest after, write the file back in its own format. Progress hands out the
/// partly translated file so the player can show the first minutes while the rest fills in.
library;

import '../../domain/translation/llm.dart';
import '../../domain/translation/segments.dart';
import '../../domain/translation/subtitle_file.dart';
import 'translation_engines.dart';
import 'translator.dart';

/// The cue's start in milliseconds from its timing line (`00:01:02,500 --> …`, `1:02.500 --> …`) or ASS head
/// (`Dialogue: 0,0:01:02.50,…`); null when it can't be read.
int? subtitleCueStartMs(String head, TranslationFormat format) {
  String? stamp;
  if (format == TranslationFormat.ass) {
    final fields = head.split(',');
    if (fields.length > 1) stamp = fields[1];
  } else {
    final i = head.indexOf('-->');
    if (i > 0) stamp = head.substring(0, i);
  }
  if (stamp == null) return null;
  final m = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?\s*$').firstMatch(stamp.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1) ?? '0');
  final min = int.parse(m.group(2)!);
  final sec = int.parse(m.group(3)!);
  final fracText = m.group(4) ?? '0';
  // ASS has centiseconds, SRT/VTT milliseconds: read the digits as a fraction of a second.
  final frac = (int.parse(fracText) * 1000 / _pow10(fracText.length)).round();
  return ((h * 60 + min) * 60 + sec) * 1000 + frac;
}

int _pow10(int n) {
  var r = 1;
  for (var i = 0; i < n; i++) {
    r *= 10;
  }
  return r;
}

class SubtitleProgress {
  const SubtitleProgress({required this.file, required this.translatedCues, required this.totalCues, this.upToMs});

  /// The file as it stands: translated cues, the rest in the original language.
  final String file;
  final int translatedCues;
  final int totalCues;

  /// The end of the translated stretch counted from the start position, null when everything is done.
  final int? upToMs;
}

class SubtitleOutcome {
  const SubtitleOutcome({required this.file, required this.complete, this.error, this.upToMs, required this.cancelled});

  final String file;
  final bool complete;
  final bool cancelled;
  final TranslationException? error;

  /// Where the translated stretch ends when it isn't complete.
  final int? upToMs;
}

class SubtitleTranslator {
  SubtitleTranslator(this.translator);

  final Translator translator;

  /// [text] is the decoded subtitle file in [format] (srt, vtt or ass). Cues from [startMs] on go first.
  Future<SubtitleOutcome> translate({
    required TranslationEngine engine,
    required String text,
    required TranslationFormat format,
    required String source,
    required String target,
    int startMs = 0,
    void Function(SubtitleProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final file = TranslationSubtitleFile(text, format);
    final raw = file.cues;
    final starts = [for (final h in file.cueHeads) subtitleCueStartMs(h, format)];
    final segments = [for (final r in raw) protectSegment(r, format)];
    final n = raw.length;
    final result = List<String>.of(raw);
    final done = List<bool>.filled(n, false);

    // Cues from the position on first, then the ones before it.
    var firstAfter = 0;
    while (firstAfter < n && (starts[firstAfter] ?? 0) < startMs) {
      firstAfter++;
    }
    if (firstAfter >= n) firstAfter = 0;
    final order = [for (var i = 0; i < n; i++) (firstAfter + i) % n];

    var translated = 0;
    for (var i = 0; i < n; i++) {
      if (segments[i].text.isEmpty) {
        done[i] = true;
        translated++;
      }
    }

    int? upTo() {
      for (var k = 0; k < n; k++) {
        if (!done[order[k]]) return starts[order[k]] ?? 0;
      }
      return null;
    }

    void report() => onProgress?.call(
      SubtitleProgress(file: file.write(result), translatedCues: translated, totalCues: n, upToMs: upTo()),
    );

    final outcome = await translator.translate(
      engine: engine,
      texts: [for (final k in order) segments[k].text],
      source: source,
      target: target,
      kind: TranslationContentKind.subtitles,
      isCancelled: isCancelled,
      onTexts: (items) {
        for (final (k, t) in items) {
          final i = order[k];
          if (segments[i].text.isEmpty || done[i]) continue;
          result[i] = restoreSegment(segments[i], t, format);
          done[i] = true;
          translated++;
        }
        report();
      },
    );
    final complete = outcome.complete && done.every((d) => d);
    return SubtitleOutcome(
      file: file.write(result),
      complete: complete,
      error: outcome.error,
      cancelled: outcome.cancelled,
      upToMs: complete ? null : upTo(),
    );
  }
}

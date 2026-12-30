/// The translator: segments in, the same number of texts out, in order. Cache first, then batches (a few at a time,
/// each retried once); when a batch fails twice the rest stays untranslated and the outcome says so, so a partial
/// result is never shown as complete (docs/translation-engine.md, Behaviour 6).
library;

import 'dart:async';

import '../../domain/translation/batch.dart';
import '../../domain/translation/languages.dart';
import '../../domain/translation/llm.dart';
import '../../domain/translation/segments.dart';
import 'translation_cache.dart';
import 'translation_engines.dart';

class TranslationOutcome {
  const TranslationOutcome(this.texts, this.error, this.cancelled);

  /// One entry per input; null where it is not translated (a failed batch and everything after it, or a cancel).
  final List<String?> texts;
  final TranslationException? error;
  final bool cancelled;

  bool get complete => error == null && !cancelled && texts.every((t) => t != null);

  /// How many inputs, counted from the first, are translated without a gap.
  int get contiguous {
    var i = 0;
    while (i < texts.length && texts[i] != null) {
      i++;
    }
    return i;
  }
}

class Translator {
  Translator({required this.cache});

  final TranslationCache cache;

  /// Translates [texts] (protected segment text) from [source] (`auto` for Detect) to [target] with [engine].
  /// [onTexts] gets each finished group of `(index, translation)` as it lands (cache hits first), so a caller can
  /// write a partial file or show paragraphs early. [isCancelled] stops after the running requests (an on-device model
  /// also stops the request it runs).
  Future<TranslationOutcome> translate({
    required TranslationEngine engine,
    required List<String> texts,
    required String source,
    required String target,
    required TranslationContentKind kind,
    void Function(List<(int, String)> done)? onTexts,
    bool Function()? isCancelled,
    bool useCache = true,
  }) async {
    final out = List<String?>.filled(texts.length, null);
    final keys = [
      for (final t in texts) translationCacheKey(t, source, target, engine.engineId, engine.model),
    ];
    final firstHits = <(int, String)>[];
    final pending = <TranslationSegmentText>[];
    for (var i = 0; i < texts.length; i++) {
      if (translationTrim(texts[i]).isEmpty) {
        out[i] = texts[i];
        continue;
      }
      final hit = useCache ? await cache.get(keys[i]) : null;
      if (hit != null) {
        out[i] = hit;
        firstHits.add((i, hit));
      } else {
        pending.add(TranslationSegmentText(i, texts[i]));
      }
    }
    if (firstHits.isNotEmpty) onTexts?.call(firstHits);
    if (pending.isEmpty) return TranslationOutcome(out, null, false);

    final batches = batchSegments(pending, engine.batchOptions);
    final byId = {for (final s in pending) s.id: s.text};
    TranslationException? error;
    var cancelled = false;
    var next = 0;

    try {
      await engine.prepare(source, target);
    } on TranslationException catch (e) {
      return TranslationOutcome(out, e, false);
    }

    Future<void> worker() async {
      while (error == null && !cancelled) {
        if (isCancelled?.call() ?? false) {
          cancelled = true;
          return;
        }
        if (next >= batches.length) return;
        final batch = batches[next++];
        final request = TranslationRequest(
          texts: [for (final id in batch.ids) byId[id]!],
          context: [for (final id in batch.contextIds) byId[id] ?? texts[id]],
          source: source,
          target: target,
          kind: kind,
          isCancelled: isCancelled,
        );
        List<String>? result;
        TranslationException? failure;
        for (var attempt = 0; attempt < 2 && result == null; attempt++) {
          try {
            result = [for (final t in await engine.translate(request)) translationScriptOutput(t, target)];
          } on TranslationException catch (e) {
            // Stopped because the caller cancelled: no retry, and no error to show.
            if (isCancelled?.call() ?? false) {
              cancelled = true;
              return;
            }
            failure = e;
            // A key or language problem won't change on a second try.
            if (e.kind == TranslationErrorKind.auth || e.kind == TranslationErrorKind.unsupported) break;
            if (attempt == 0) await Future<void>.delayed(const Duration(milliseconds: 400));
          }
        }
        if (result == null) {
          error ??= failure ?? const TranslationException(TranslationErrorKind.other, 'Failed');
          return;
        }
        final done = <(int, String)>[];
        for (var i = 0; i < batch.ids.length; i++) {
          final index = batch.ids[i];
          out[index] = result[i];
          done.add((index, result[i]));
          if (engine.cacheable(byId[index]!, result[i])) unawaited(cache.put(keys[index], result[i]));
        }
        onTexts?.call(done);
      }
    }

    final workers = engine.concurrency < 1 ? 1 : engine.concurrency;
    await Future.wait([for (var i = 0; i < workers && i < batches.length; i++) worker()]);
    return TranslationOutcome(out, error, cancelled);
  }
}

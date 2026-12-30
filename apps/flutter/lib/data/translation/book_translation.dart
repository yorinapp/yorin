/// Translates a chapter's blocks (docs/translation-engine.md, Books): the paragraph in view and a few ahead first,
/// then the rest of the chapter from there, then what lies before. Blocks come from the reader's DOM
/// (`data-b` elements); results are block HTML for the reader to put in place.
library;

import '../../domain/translation/layout.dart';
import '../../domain/translation/llm.dart';
import '../../domain/translation/segments.dart';
import 'translation_engines.dart';
import 'translator.dart';

class BookOutcome {
  const BookOutcome({
    required this.html,
    required this.complete,
    required this.cancelled,
    this.error,
    this.upToBlock,
  });

  /// Translated block HTML by block index.
  final Map<int, String> html;
  final bool complete;
  final bool cancelled;
  final TranslationException? error;

  /// The block the translated stretch ends before, null when everything is done.
  final int? upToBlock;
}

class BookTranslator {
  BookTranslator(this.translator);

  final Translator translator;

  Future<BookOutcome> translate({
    required TranslationEngine engine,
    required List<TranslationBookBlock> blocks,
    required String source,
    required String target,
    int position = 0,
    int ahead = translationBooksDefaultAhead,
    void Function(Map<int, String> done)? onBlocks,
    bool Function()? isCancelled,
  }) async {
    final segments = {
      for (final s in bookSegments(blocks))
        if (s.segment != null) s.index: s.segment!,
    };
    final indexes = segments.keys.toList()..sort();
    final window = bookAheadWindow(blocks, position, const {}, ahead).where(segments.containsKey).toList();
    final inWindow = window.toSet();
    final rest = [
      ...indexes.where((i) => i >= position && !inWindow.contains(i)),
      ...indexes.where((i) => i < position),
    ];
    final html = <int, String>{};
    TranslationException? error;
    var cancelled = false;

    Future<void> run(List<int> order) async {
      if (order.isEmpty || error != null || cancelled) return;
      final outcome = await translator.translate(
        engine: engine,
        texts: [for (final i in order) segments[i]!.text],
        source: source,
        target: target,
        kind: TranslationContentKind.book,
        isCancelled: isCancelled,
        onTexts: (items) {
          final batch = <int, String>{};
          for (final (k, t) in items) {
            final i = order[k];
            if (html.containsKey(i)) continue;
            batch[i] = html[i] = restoreSegment(segments[i]!, t, TranslationFormat.html);
          }
          if (batch.isNotEmpty) onBlocks?.call(batch);
        },
      );
      error ??= outcome.error;
      cancelled = cancelled || outcome.cancelled;
    }

    await run(window);
    await run(rest);
    final order = [...window, ...rest];
    int? upTo;
    for (final i in order) {
      if (!html.containsKey(i)) {
        upTo = i;
        break;
      }
    }
    return BookOutcome(html: html, complete: upTo == null && error == null && !cancelled, cancelled: cancelled, error: error, upToBlock: upTo);
  }
}

/// What the book reader needs, injected so the reader model has no providers: the translator, the engine for a mode
/// and the book settings.
class NovelTranslationHost {
  NovelTranslationHost({
    required this.books,
    required this.engineFor,
    this.release = _noRelease,
    required this.ahead,
    required this.show,
    required this.setShow,
    required this.rtl,
  });

  final BookTranslator books;
  final Future<TranslationEngine> Function(String mode) engineFor;

  /// Frees what the engine holds (an on-device AI model) when the reader or player closes.
  final void Function() release;

  /// `translation.books.ahead`.
  final int Function() ahead;

  /// `translation.books.show`: `translated`, `original` or `both`.
  final String Function() show;
  final void Function(String value) setShow;

  /// Whether a target language is written right to left.
  final bool Function(String code) rtl;
}

void _noRelease() {}

/// The reader's scrubber: for a book the whole book (every chapter a stretch as wide as its words, with ticks between
/// chapters); for a web novel the open chapter. Pure, so the arithmetic is tested. Port of `scrub.ts`.
library;

import '../../l10n/l10n.dart';

class ScrubChapter {
  const ScrubChapter({required this.id, required this.name});
  final int id;
  final String name;
}

class ScrubSegment {
  const ScrubSegment({required this.id, required this.name, required this.start, required this.end});
  final int id;
  final String name;

  /// 0..1 of the whole book where the chapter starts and ends.
  final double start;
  final double end;
}

abstract final class NovelScrub {
  /// Lays chapters end to end by `weight(id)` (words; a chapter of unknown length gets [fallback]).
  static List<ScrubSegment> segments(List<ScrubChapter> chapters, int? Function(int id) weight, {required int fallback}) {
    final weights = [
      for (final c in chapters)
        () {
          final v = weight(c.id);
          return v != null && v > 0 ? v : fallback;
        }(),
    ];
    final sum = weights.fold(0, (a, b) => a + b);
    final total = sum < 1 ? 1 : sum;
    var at = 0;
    final out = <ScrubSegment>[];
    for (var i = 0; i < chapters.length; i++) {
      final start = at / total;
      at += weights[i];
      out.add(ScrubSegment(id: chapters[i].id, name: chapters[i].name, start: start, end: at / total));
    }
    return out;
  }

  static double _clamp(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

  /// The whole-book position of [inChapter] (0..1) in chapter [id]; 0 when the chapter is not in the list.
  static double toBook(List<ScrubSegment> segments, int id, double inChapter) {
    for (final s in segments) {
      if (s.id == id) return s.start + (s.end - s.start) * _clamp(inChapter);
    }
    return 0;
  }

  /// The chapter at a whole-book position and the position inside it.
  static ({ScrubSegment segment, double inChapter})? fromBook(List<ScrubSegment> segments, double value) {
    if (segments.isEmpty) return null;
    final position = _clamp(value);
    var index = 0;
    for (var i = 0; i < segments.length; i++) {
      if (position < segments[i].end || i == segments.length - 1) {
        index = i;
        break;
      }
    }
    final s = segments[index];
    final span = s.end - s.start;
    return (segment: s, inChapter: span > 0 ? _clamp((position - s.start) / span) : 0);
  }

  /// Tick positions between chapters (not the ends), thinned so that none is closer than [minimum] to the last.
  static List<double> ticks(List<ScrubSegment> segments, {double minimum = 0.006}) {
    final out = <double>[];
    for (final s in segments.skip(1)) {
      if (out.isEmpty || s.start - out.last >= minimum) out.add(s.start);
    }
    return out;
  }
}

/// The chapter opening the reader draws: a small kicker ("Chapter 5") over the title. Only chapters with a number
/// (web and light novels) get one; "Chapter 5: The Stair" and "5. The Stair" become kicker "Chapter 5" and title
/// "The Stair". A book's chapters keep the title as the book wrote it. Port of `opening.ts`.
abstract final class NovelChapterOpening {
  static ({String kicker, String title}) of({required String name, double? number, required bool isBook}) {
    if (isBook || number == null || !number.isFinite || number < 0) return (kicker: '', title: name);
    final text = number == number.roundToDouble() ? number.toInt().toString() : number.toString();
    final escaped = RegExp.escape(text);
    var stripped = name;
    for (final pattern in [
      '^\\s*(?:chapter|ch\\.?|episode|ep\\.?)\\s*$escaped\\b\\s*[:.\\-–—]?\\s*',
      '^\\s*$escaped\\s*[:.\\-–—]\\s+',
    ]) {
      stripped = stripped.replaceAll(RegExp(pattern, caseSensitive: false), '');
    }
    stripped = stripped.trim();
    return (kicker: currentL10n().coreChapterNumber(text), title: stripped.isEmpty ? name : stripped);
  }
}

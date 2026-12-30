/// The book reader's continuous scroll and auto-scroll (iOS `NovelCore/NovelContinuous.swift`). Pure, for tests.
library;

import 'dart:math' as math;

import 'novel_reading.dart';
import '../../l10n/l10n.dart';

/// The order of chapters in a continuous scroll (the reader shows the open chapter, then the next ones below it behind
/// a divider) and what it means when the reading line crosses into another one.
abstract final class NovelContinuous {
  /// The index in [chapterIds] of the chapter to append below the loaded ones: the one after the last loaded chapter.
  /// null at the end of the book, when nothing is loaded yet, or when the last loaded chapter is not in the book.
  static int? nextToAppend(List<int> chapterIds, List<int> loaded) {
    if (loaded.isEmpty) return null;
    final at = chapterIds.indexOf(loaded.last);
    if (at < 0 || at + 1 >= chapterIds.length) return null;
    return at + 1;
  }

  /// The index in [chapterIds] of the chapter to put above the loaded ones (so the scroll can go back up): the one
  /// before the first loaded chapter. null at the start of the book or when nothing is loaded.
  static int? previousToPrepend(List<int> chapterIds, List<int> loaded) {
    if (loaded.isEmpty) return null;
    final at = chapterIds.indexOf(loaded.first);
    if (at <= 0) return null;
    return at - 1;
  }

  /// The chapters passed when the line moves from [from] to [to] (a fast scroll can skip a short one). Nothing is
  /// finished going up. null when either is not in the book or they are the same chapter.
  static NovelCrossing? crossing(int from, int to, List<int> order) {
    if (from == to) return null;
    final start = order.indexOf(from);
    final end = order.indexOf(to);
    if (start < 0 || end < 0) return null;
    if (end < start) return const NovelCrossing(finished: [], backwards: true);
    return NovelCrossing(finished: order.sublist(start, end), backwards: false);
  }

  /// The divider's small line: "about 9 min", from the chapter's words (empty when nothing is known).
  static String dividerDetail(int words, double wordsPerMinute) {
    if (words <= 0) return '';
    final minutes = NovelReadingMath.minutes(words.toDouble(), wordsPerMinute: wordsPerMinute).round();
    return minutes < 1 ? 'under 1 min' : 'about $minutes min';
  }
}

/// What the reading line crossing into another chapter means for the read marks.
class NovelCrossing {
  const NovelCrossing({required this.finished, required this.backwards});

  /// Chapters that were read to their end: every chapter passed on the way down (not the one crossed into).
  final List<int> finished;

  /// True when the line moved up, back into a chapter above.
  final bool backwards;

  @override
  bool operator ==(Object other) =>
      other is NovelCrossing && other.backwards == backwards && other.finished.join(',') == finished.join(',');

  @override
  int get hashCode => Object.hash(backwards, finished.join(','));

  @override
  String toString() => 'NovelCrossing(finished: $finished, backwards: $backwards)';
}

/// Auto-scroll in the scroll modes: the speed steps 1 to 10 and what they mean in words a minute. The shared reader
/// scrolls `step` x 0.12 lines a second, so step 3 is about 220 words a minute.
abstract final class NovelAutoScroll {
  static const lowest = 1;
  static const highest = 10;
  static const steps = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
  static const defaultStep = 3;

  /// Words a minute at step 1 (a line of about 9 words, 0.12 lines a second).
  static const wordsPerMinutePerStep = 73;

  static int clamped(int step) => math.min(highest, math.max(lowest, step));

  /// The step a start uses: the saved one, or the default when the saved speed is 0 (off).
  static int startStep(int saved) => saved <= 0 ? defaultStep : clamped(saved);

  static int wordsPerMinute(int step) => clamped(step) * wordsPerMinutePerStep;

  /// "Speed 3 · about 219 words a minute".
  static String label(int step) => currentL10n().coreAutoScrollSpeed(clamped(step), wordsPerMinute(step));
}

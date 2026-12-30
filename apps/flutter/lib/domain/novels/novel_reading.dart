/// Reading-time arithmetic and chapter naming for the Novels screens, the same on every platform
/// (docs/NOVELS_PLAN.md, "Behaviour" 4): 230 words a minute until the reader's own speed is known.
library;

import 'markup.dart';
import '../../l10n/l10n.dart';

abstract final class NovelReadingMath {
  static const defaultWordsPerMinute = 230.0;

  /// Reading time needed before the measured speed replaces the default.
  static const measuredAfterMs = 10 * 60 * 1000;

  /// Sanity limits on the measured speed, so a skimmed chapter does not give absurd estimates.
  static const minWordsPerMinute = 80.0;
  static const maxWordsPerMinute = 600.0;

  /// Words in a chapter nothing is known about (about 9 minutes at 230 wpm).
  static const fallbackChapterWords = 2070;

  /// The speed to use: the measured one after 10 minutes of reading, else the default.
  static double wordsPerMinute({required double wordsRead, required int readMs}) {
    if (readMs < measuredAfterMs || wordsRead <= 0) return defaultWordsPerMinute;
    final measured = wordsRead / (readMs / 60000);
    return measured.clamp(minWordsPerMinute, maxWordsPerMinute).toDouble();
  }

  /// Words in a chapter's HTML (tags dropped, entities left as they are: the count is an estimate).
  static int wordCount(String html) {
    var count = 0;
    var inTag = false;
    var inWord = false;
    for (final r in html.runes) {
      if (r == 0x3C) {
        inTag = true;
        inWord = false;
      } else if (r == 0x3E) {
        inTag = false;
      } else if (!inTag) {
        if (isSpaceRune(r)) {
          inWord = false;
        } else if (!inWord) {
          inWord = true;
          count++;
        }
      }
    }
    return count;
  }

  static double minutes(double words, {double wordsPerMinute = defaultWordsPerMinute}) =>
      (words < 0 ? 0 : words) / (wordsPerMinute < 1 ? 1 : wordsPerMinute);

  /// Swift `rounded()`: halves away from zero.
  static int _round(double v) => v.round();

  /// "6 min left", "about 3 h left", "1 h 20 min left"; empty at zero.
  static String timeLeftLabel(double minutes) {
    final rounded = _round(minutes);
    if (minutes <= 0.05 || rounded <= 0) {
      return minutes > 0 ? currentL10n().coreTimeLeftUnderMinute : '';
    }
    if (rounded < 60) return currentL10n().coreTimeLeftMinutes(rounded);
    final hours = rounded ~/ 60;
    final rest = rounded % 60;
    if (hours >= 10 || rest == 0) {
      return currentL10n().coreTimeLeftAboutHours(hours + (rest >= 30 && hours >= 10 ? 1 : 0));
    }
    return rest < 5 ? currentL10n().coreTimeLeftAboutHours(hours) : currentL10n().coreTimeLeftHoursMinutes(hours, rest);
  }

  /// "40% · 6 min left in chapter".
  static String chapterStatus({required double progression, required int chapterWords, required double wordsPerMinute}) {
    final clamped = progression.clamp(0.0, 1.0).toDouble();
    final percent = '${_round(clamped * 100)}%';
    final left = timeLeftLabel(minutes(chapterWords * (1 - clamped), wordsPerMinute: wordsPerMinute));
    return left.isEmpty ? percent : currentL10n().coreTimeLeftInChapter(percent, left);
  }

  /// "15%" for a progress value; null under 0.5%, which would read as "0%" for a book that was opened.
  static String? percentLabel(double progress) {
    final percent = _round(progress.clamp(0.0, 1.0) * 100);
    return percent > 0 ? '$percent%' : null;
  }

  /// "15% · about 3 h left" for the title page; no "0%" at the very start.
  static String bookStatus({required double progress, required double minutesLeft}) {
    final left = timeLeftLabel(minutesLeft);
    final percent = percentLabel(progress);
    if (percent == null) return left.isEmpty ? currentL10n().coreJustStarted : left;
    return left.isEmpty ? percent : '$percent · $left';
  }
}

/// Volume and number from a plugin's chapter name ("Vol. 3 Ch. 12", "Volume 2 - Chapter 7.5").
abstract final class NovelChapterNaming {
  static double? volume(String name) => _number(r'\bvol(?:ume)?\.?\s*', name);

  static double? chapterNumber(String name) => _number(r'\b(?:ch(?:apter)?|ep(?:isode)?)\.?\s*', name);

  static double? _number(String prefix, String name) {
    final match = RegExp('$prefix(\\d+(?:\\.\\d+)?)', caseSensitive: false).firstMatch(name);
    return match == null ? null : double.tryParse(match.group(1)!);
  }
}

/// Chapters grouped by volume for the title page. Chapters with no volume form one unnamed group.
class NovelVolumeGroup<T> {
  const NovelVolumeGroup({required this.volume, required this.items});

  /// null for chapters with no volume.
  final double? volume;
  final List<T> items;

  String get title {
    final v = volume;
    if (v == null) return currentL10n().coreChapters;
    return currentL10n().coreVolume(v == v.roundToDouble() ? '${v.toInt()}' : '$v');
  }
}

abstract final class NovelChapterGrouping {
  /// Groups in the order of first appearance (the list's own order); a book with no volumes at all gives one group
  /// with `volume == null`, which the screens show without a header.
  static List<NovelVolumeGroup<T>> groups<T>(List<T> items, double Function(T) volume) {
    final order = <double?>[];
    final buckets = <double?, List<T>>{};
    for (final item in items) {
      final value = volume(item);
      final double? key = value >= 0 ? value : null;
      if (!buckets.containsKey(key)) order.add(key);
      buckets.putIfAbsent(key, () => []).add(item);
    }
    return [for (final key in order) NovelVolumeGroup(volume: key, items: buckets[key] ?? const [])];
  }
}

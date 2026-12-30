/// The chapter rows' time estimates (iOS `ReadingPace`, `ChapterTimeEstimate`): seconds per page as the median over
/// the most recent chapters read, a default until there is history, and "~6 min" for each unread chapter whose page
/// count is known (opened before, or the series' median).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/records.dart';
import '../../data/db/repositories/stats_repository.dart';
import '../../l10n/l10n.dart';
import 'details_database.dart';

class ReadingPace {
  const ReadingPace({required this.secondsPerPage, this.secondsPerChapter, this.isPersonal = false});

  static const defaultSecondsPerPage = 6.0;
  static const recentChapters = 30;
  static const minimumSamples = 3;
  static const fallback = ReadingPace(secondsPerPage: defaultSecondsPerPage);

  final double secondsPerPage;
  final double? secondsPerChapter;
  final bool isPersonal;

  factory ReadingPace.from(List<ReadingPaceSample> samples) {
    final recent = samples.take(recentChapters).toList();
    final rates = <double>[
      for (final s in recent)
        if (s.lastPageRead >= 1 && s.timeRead > 0)
          if (s.timeRead / 1000 / (s.lastPageRead + 1) case final rate when rate >= 0.5 && rate <= 120) rate,
    ];
    final chapters = <double>[
      for (final s in recent)
        if (s.read)
          if (s.timeRead / 1000 case final t when t >= 20 && t <= 3 * 3600) t,
    ];
    final perPage = rates.length >= minimumSamples ? median(rates) : null;
    return ReadingPace(
      secondsPerPage: perPage ?? defaultSecondsPerPage,
      secondsPerChapter: chapters.length >= minimumSamples ? median(chapters) : null,
      isPersonal: perPage != null,
    );
  }

  double? seconds(int? pages) => pages == null ? secondsPerChapter : (pages > 0 ? pages * secondsPerPage : null);

  /// "~6 min", "<1 min", "~1 h 10 min".
  static String label(double seconds, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final minutes = (seconds / 60).round();
    if (minutes < 1) return s.detailsPaceUnderMinute;
    if (minutes < 60) return s.detailsPaceMinutes(minutes);
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? s.detailsPaceHours(hours) : s.detailsPaceHoursMinutes(hours, rest);
  }

  static double? median(List<double> values) {
    if (values.isEmpty) return null;
    final sorted = [...values]..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isEven ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle];
  }

  /// The label for each unread chapter that has one, by chapter id. [downloaded] gives page counts from files.
  static Map<int, String> labels(
    List<ChapterRecord> chapters,
    ReadingPace pace, {
    Map<int, int> downloaded = const {},
    L10n? l10n,
  }) {
    final s = l10n ?? currentL10n();
    int? known(ChapterRecord c) => c.lastPageRead > 0 || c.pagesLeft > 0 ? c.lastPageRead + 1 + c.pagesLeft : null;
    final counts = <int, int>{
      for (final c in chapters)
        if (c.id != null)
          if (downloaded[c.id] ?? known(c) case final pages? when pages > 0) c.id!: pages,
    };
    final med = median([for (final v in counts.values) v.toDouble()])?.round();
    final labels = <int, String>{};
    for (final c in chapters) {
      if (c.read || c.id == null) continue;
      final started = c.lastPageRead > 0;
      final pages = started ? c.pagesLeft : (counts[c.id] ?? med);
      if (pages == null || pages <= 0) continue;
      final seconds = pace.seconds(pages);
      if (seconds == null) continue;
      labels[c.id!] = started ? s.detailsPaceLeft(label(seconds, l10n: s)) : label(seconds, l10n: s);
    }
    return labels;
  }
}

/// The reader's pace from the reading history.
final readingPaceProvider = FutureProvider.autoDispose<ReadingPace>((ref) async {
  final db = await ref.watch(appDatabaseProvider.future);
  return ReadingPace.from(StatsRepository(db).readingPaceSamples());
});

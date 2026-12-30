/// The pure logic of the Reading plan (iOS `MangaCore/ReadingPlan.swift`, `contracts/fixtures/reading-plan/README.md`):
/// a daily goal built from the Binge queue, the goal streak and the optional reading lock. Times are milliseconds
/// since the epoch; days are local dates (`YYYY-MM-DD`).
library;

abstract final class ReadingPlan {
  static const dayMillis = 86400000;

  /// Chapters a day per queued series.
  static const countMin = 1;
  static const countMax = 20;

  /// A stored count as the plan reads it: null (absent or below 1) is not in today's plan; above 20 is 20.
  static int? dailyCount(int? raw) {
    if (raw == null || raw < 1) return null;
    return raw > countMax ? countMax : raw;
  }

  /// The local date of an instant as `YYYY-MM-DD`.
  static String localDay(DateTime at) {
    final d = at.toLocal();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// Days as a count since 1970-01-01 (civil calendar), so runs are plain arithmetic; null for a malformed day.
  static int? ordinal(String day) {
    final parts = day.split('-').map(int.tryParse).toList();
    if (parts.length != 3 || day.length != 10 || parts.any((p) => p == null)) return null;
    var year = parts[0]!;
    final month = parts[1]!, dom = parts[2]!;
    if (month < 1 || month > 12 || dom < 1 || dom > 31) return null;
    if (month <= 2) year -= 1;
    final era = (year >= 0 ? year : year - 399) ~/ 400;
    final yoe = year - era * 400;
    final doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) ~/ 5 + dom - 1;
    final doe = yoe * 365 + yoe ~/ 4 - yoe ~/ 100 + doy;
    return era * 146097 + doe - 719468;
  }

  static PlanProgress planProgress({required List<PlanQueueEntry> queue, required List<PlanFinished> finishedToday}) {
    final chapters = <String, Set<String>>{};
    for (final item in finishedToday) {
      chapters.putIfAbsent(item.series, () => {}).add(item.chapter);
    }
    final rows = <PlanProgressRow>[];
    final skipped = <String>[];
    for (final entry in queue) {
      final count = dailyCount(entry.dailyCount);
      if (count == null) continue;
      final read = chapters[entry.series]?.length ?? 0;
      final left = entry.left < 0 ? 0 : entry.left;
      final target = count < read + left ? count : read + left;
      if (target == 0) {
        skipped.add(entry.series);
        continue;
      }
      rows.add(PlanProgressRow(series: entry.series, done: read < target ? read : target, target: target));
    }
    final done = rows.fold<int>(0, (a, r) => a + r.done);
    final target = rows.fold<int>(0, (a, r) => a + r.target);
    return PlanProgress(
      rows: rows,
      skipped: skipped,
      done: done,
      target: target,
      met: target > 0 && rows.every((r) => r.done == r.target),
    );
  }

  /// The current run of met days (ending today, or yesterday while today's isn't met yet) and the longest.
  static PlanStreak streak({required DateTime now, required Iterable<String> metDays}) {
    final today = ordinal(localDay(now)) ?? 0;
    final days = {for (final d in metDays) ?ordinal(d)}.where((o) => o <= today).toList()..sort();
    var longest = 0, run = 0;
    int? previous;
    for (final day in days) {
      run = previous == day - 1 ? run + 1 : 1;
      if (run > longest) longest = run;
      previous = day;
    }
    final set = days.toSet();
    var cursor = set.contains(today) ? today : today - 1;
    var current = 0;
    while (set.contains(cursor)) {
      current++;
      cursor--;
    }
    return PlanStreak(current: current, longest: longest);
  }

  static PlanLockState lockState({
    required int now,
    required bool lockOn,
    required bool goalMet,
    int? unlockedUntil,
    required bool inChapter,
  }) {
    if (!lockOn || !goalMet) return PlanLockState.open;
    if (unlockedUntil != null && now < unlockedUntil) return PlanLockState.unlocked;
    return inChapter ? PlanLockState.open : PlanLockState.locked;
  }

  /// The start of the next local day, in milliseconds.
  static int unlockUntil(DateTime now) {
    final local = now.toLocal();
    return DateTime(local.year, local.month, local.day + 1).millisecondsSinceEpoch;
  }

  static PinReset pinReset({required int requestedAt, required int now}) {
    final readyAt = requestedAt + dayMillis;
    final remaining = (readyAt - now).clamp(0, dayMillis);
    return PinReset(readyAt: readyAt, ready: now >= readyAt, remainingMs: remaining);
  }

  /// 4 to 6 ASCII digits.
  static bool pinValid(String pin) => RegExp(r'^[0-9]{4,6}$').hasMatch(pin);
}

class PlanQueueEntry {
  const PlanQueueEntry({required this.series, this.dailyCount, required this.left});
  final String series;
  final int? dailyCount;

  /// Chapters unread right now.
  final int left;
}

class PlanFinished {
  const PlanFinished({required this.series, required this.chapter});
  final String series;
  final String chapter;
}

class PlanProgressRow {
  const PlanProgressRow({required this.series, required this.done, required this.target});
  final String series;
  final int done;
  final int target;
}

class PlanProgress {
  const PlanProgress({required this.rows, required this.skipped, required this.done, required this.target, required this.met});
  final List<PlanProgressRow> rows;
  final List<String> skipped;
  final int done;
  final int target;
  final bool met;
}

class PlanStreak {
  const PlanStreak({this.current = 0, this.longest = 0});
  final int current;
  final int longest;

  @override
  bool operator ==(Object other) => other is PlanStreak && other.current == current && other.longest == longest;

  @override
  int get hashCode => Object.hash(current, longest);
}

enum PlanLockState { open, locked, unlocked }

class PinReset {
  const PinReset({required this.readyAt, required this.ready, required this.remainingMs});
  final int readyAt;
  final bool ready;
  final int remainingMs;
}

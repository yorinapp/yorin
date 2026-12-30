/// Saves active reading time per local day while a reader is open (iOS keeps a `ReadingClock` per reader and saves
/// with `AppDatabase.addReadingTime`). Create one per reader session: call [activity] on each page turn, [pause]
/// when the app goes away or the reader closes, [resume] when it is back in front.
library;

import '../../data/db/repositories/stats_repository.dart';
import 'habit_logic.dart';

class ReadingTimeRecorder {
  ReadingTimeRecorder(this._stats, {ReadingClock? clock}) : clock = clock ?? ReadingClock();

  final StatsRepository _stats;
  final ReadingClock clock;

  void activity([DateTime? now]) => clock.activity(now ?? DateTime.now());

  void resume([DateTime? now]) => clock.resume(now ?? DateTime.now());

  /// Counts up to now, stops, and saves what was counted.
  void pause([DateTime? now]) {
    clock.pause(now ?? DateTime.now());
    flush();
  }

  /// Saves the time counted so far (call every so often so a crash loses little).
  void flush() {
    final pending = clock.takePending();
    if (pending.isNotEmpty) _stats.addReadingTime(pending);
  }
}

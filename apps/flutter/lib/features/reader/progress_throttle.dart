/// Reading progress is written at most every [interval] seconds, except at a chapter's end (iOS
/// `ProgressWriteThrottle`).
library;

sealed class ThrottleDecision {
  const ThrottleDecision();
}

class WriteNow extends ThrottleDecision {
  const WriteNow();
}

class WriteLater extends ThrottleDecision {
  const WriteLater(this.delay);
  final Duration delay;
}

class ProgressWriteThrottle {
  ProgressWriteThrottle({this.interval = const Duration(seconds: 3)});

  final Duration interval;
  DateTime? _lastWrite;

  ThrottleDecision decide(DateTime now, {bool force = false}) {
    final last = _lastWrite;
    if (force || last == null) {
      _lastWrite = now;
      return const WriteNow();
    }
    final elapsed = now.difference(last);
    if (elapsed >= interval || elapsed.isNegative) {
      _lastWrite = now;
      return const WriteNow();
    }
    return WriteLater(interval - elapsed);
  }

  /// A write made outside [decide] (a flush).
  void wrote(DateTime now) => _lastWrite = now;
}

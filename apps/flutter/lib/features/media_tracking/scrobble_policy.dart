/// Which player events become Trakt / Simkl scrobbles, per episode, as Android's `ScrobblePolicy` (one per player
/// session, pure; port of `TV/ScrobblePolicy.swift`):
/// - play: `start`; pause: `pause` (only after a start);
/// - the app's watched threshold: `stop` at no less than 80%, so the trackers record the play when the app does;
/// - closing or switching episode before that: `stop` capped at 79% (the trackers keep it as paused);
/// - nothing more for an episode once it was stopped as watched; repeats within [minGap] are dropped (Simkl locks
///   scrobbles for 20 s).
library;

enum ScrobbleAction { start, pause, stop }

class ScrobbleSend {
  const ScrobbleSend(this.action, this.progress, this.episodeId);
  final ScrobbleAction action;
  final double progress;
  final int episodeId;

  @override
  bool operator ==(Object other) =>
      other is ScrobbleSend && other.action == action && other.progress == progress && other.episodeId == episodeId;

  @override
  int get hashCode => Object.hash(action, progress, episodeId);

  @override
  String toString() => 'ScrobbleSend(${action.name}, $progress, $episodeId)';
}

class ScrobblePolicy {
  ScrobblePolicy({this.minGap = 5000});

  static const watchedProgress = 80.0;

  /// Milliseconds.
  final int minGap;

  int? _episodeId;
  bool _started = false;
  bool _finished = false;
  ScrobbleAction? _lastAction;
  int _lastAt = -(1 << 60);
  double _lastProgress = 0;

  static double percent({required int positionMs, required int durationMs}) {
    if (durationMs <= 0) return 0;
    return (positionMs * 100 / durationMs).clamp(0, 100).toDouble();
  }

  List<ScrobbleSend> onPlay(int episodeId, {required double progress, required int now}) {
    final out = _switchTo(episodeId, progress);
    if (_finished) return out;
    if (_lastAction == ScrobbleAction.start && now - _lastAt < minGap) return out;
    _started = true;
    return [...out, _record(ScrobbleAction.start, progress, now)];
  }

  List<ScrobbleSend> onPause(int episodeId, {required double progress, required int now}) {
    if (episodeId != _episodeId || !_started || _finished || _lastAction == ScrobbleAction.pause || now - _lastAt < minGap) {
      return const [];
    }
    return [_record(ScrobbleAction.pause, progress, now)];
  }

  List<ScrobbleSend> onWatched(int episodeId, {required double progress, required int now}) {
    final out = _switchTo(episodeId, progress);
    if (_finished) return out;
    _finished = true;
    return [...out, _record(ScrobbleAction.stop, progress < watchedProgress ? watchedProgress : progress, now)];
  }

  List<ScrobbleSend> onClose({required double progress, required int now}) {
    if (!_started || _finished) return const [];
    _finished = true;
    final capped = progress < watchedProgress - 1 ? progress : watchedProgress - 1;
    return [_record(ScrobbleAction.stop, capped, now)];
  }

  /// A new episode stops the previous one first.
  List<ScrobbleSend> _switchTo(int episodeId, double progress) {
    if (episodeId == _episodeId) return const [];
    final out = <ScrobbleSend>[];
    final previous = _episodeId;
    if (_started && !_finished && previous != null) {
      out.add(ScrobbleSend(
        ScrobbleAction.stop,
        _lastProgress < watchedProgress - 1 ? _lastProgress : watchedProgress - 1,
        previous,
      ));
    }
    _episodeId = episodeId;
    _started = false;
    _finished = false;
    _lastAction = null;
    _lastProgress = progress;
    return out;
  }

  ScrobbleSend _record(ScrobbleAction action, double progress, int now) {
    _lastAction = action;
    _lastAt = now;
    _lastProgress = progress;
    return ScrobbleSend(action, progress, _episodeId ?? 0);
  }
}

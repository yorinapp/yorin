/// Finding the cues on screen, and two-tap subtitle sync (port of `MediaCore/CueIndex.swift`).
library;

import 'subtitle_parser.dart';

/// Finds the cues on screen at a playback position in O(log n + k), overlapping cues included.
///
/// Timing adjustment: a cue at time `t` is shown at `t × skew + delay`, so a positive delay shows subtitles later
/// and a skew of 25 / 23.976 fixes a frame-rate mismatch.
class CueIndex {
  /// `cues` are sorted by start (stable) if they are not already.
  factory CueIndex(List<SubtitleCue> cues) {
    final sorted = SubtitleParser.sortStable(cues);
    final maxEnd = <int>[];
    int? running;
    for (final cue in sorted) {
      running = running == null || cue.endMs > running ? cue.endMs : running;
      maxEnd.add(running);
    }
    return CueIndex._(sorted, maxEnd);
  }

  CueIndex._(this.cues, this._maxEnd);

  final List<SubtitleCue> cues;

  /// `_maxEnd[i]` is the latest end among `cues[0...i]`, which bounds the backwards scan.
  final List<int> _maxEnd;

  /// Cues with `start ≤ t < end` for the adjusted time, in start order.
  List<SubtitleCue> active(int positionMs, {int delayMs = 0, double skew = 1.0}) {
    final query = (positionMs - delayMs) / (skew > 0 ? skew : 1.0);
    var low = 0;
    var high = cues.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (cues[mid].startMs <= query) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final result = <SubtitleCue>[];
    var index = low - 1;
    while (index >= 0 && _maxEnd[index] > query) {
      if (cues[index].endMs > query) result.add(cues[index]);
      index--;
    }
    return result.reversed.toList();
  }
}

/// Two-tap subtitle sync: the user taps when two known cues should appear.
abstract final class SubtitleSync {
  /// Solves `tap = cue × skew + delay` from two taps. With one distinct point (or an implausible skew outside
  /// 0.5–2) only the delay is solved and skew stays 1.
  static ({int delayMs, double skew}) solve({
    required int cueAMs,
    required int tapAMs,
    required int cueBMs,
    required int tapBMs,
  }) {
    if (cueAMs != cueBMs) {
      final skew = (tapBMs - tapAMs) / (cueBMs - cueAMs);
      if (skew >= 0.5 && skew <= 2) {
        return (delayMs: (tapAMs - cueAMs * skew).round(), skew: skew);
      }
    }
    return (delayMs: tapAMs - cueAMs, skew: 1.0);
  }
}

/// Turns the engine's on-screen text of a plain embedded track (mpv's `sub-text`, AVPlayer's legible output) into
/// cues, so it goes through the same `CueIndex`, delay and style as downloaded tracks (port of iOS
/// `LegibleCueCollector`). A delivery ends the open cue and starts the next; an empty one just ends it.
class LegibleCueCollector {
  /// How long an open cue shows before its end is known.
  static const provisionalMs = 6000;

  /// Gaps longer than this mean a seek, not a cue's length.
  static const maxCueMs = 20000;

  final Map<int, SubtitleCue> _finished = {};
  ({int startMs, String text})? _open;

  void receive(List<String> lines, {required int atMs}) {
    final open = _open;
    if (open != null && atMs > open.startMs && atMs - open.startMs <= maxCueMs) {
      _finished[open.startMs] = SubtitleCue(startMs: open.startMs, endMs: atMs, text: open.text);
    }
    _open = null;
    final text = lines.map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n');
    if (text.isNotEmpty) _open = (startMs: atMs, text: text);
  }

  /// Finished cues plus the open one with a provisional end.
  List<SubtitleCue> get cues {
    final all = [..._finished.values];
    final open = _open;
    if (open != null && !_finished.containsKey(open.startMs)) {
      all.add(SubtitleCue(startMs: open.startMs, endMs: open.startMs + provisionalMs, text: open.text));
    }
    all.sort((a, b) => a.startMs.compareTo(b.startMs));
    return all;
  }

  void reset() {
    _finished.clear();
    _open = null;
  }
}

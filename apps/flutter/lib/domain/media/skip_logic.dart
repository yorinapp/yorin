/// Opening / ending / recap skipping (port of `MediaCore/SkipLogic.swift`).
library;

import 'media_models.dart';
import 'media_text.dart';
import '../../l10n/l10n.dart';

/// The three auto-skip switches. Openings cover `op` and `mixed-op`, endings `ed` and `mixed-ed`.
class SkipToggles {
  const SkipToggles({this.op = false, this.ed = false, this.recap = false});

  final bool op;
  final bool ed;
  final bool recap;

  @override
  bool operator ==(Object other) => other is SkipToggles && other.op == op && other.ed == ed && other.recap == recap;

  @override
  int get hashCode => Object.hash(op, ed, recap);
}

abstract final class SkipLogic {
  /// The last second of a segment is left alone: skipping there saves nothing and the seek could land past it.
  static const tailMarginMs = 1000;

  /// Maps a provider's type string. Recap is checked first; `mixed-op` is an opening even though "mixed" contains
  /// "ed". Unknown types (previews and the like) give null and are dropped.
  static SkipType? classify(String raw) {
    final type = trimSpaces(raw).toLowerCase();
    if (type == 'recap') return SkipType.recap;
    if (type.startsWith('mixed')) return type.endsWith('-ed') ? SkipType.mixedEd : SkipType.mixedOp;
    switch (type) {
      case 'op':
      case 'opening':
      case 'intro':
        return SkipType.op;
      case 'ed':
      case 'ending':
      case 'outro':
      case 'credits':
        return SkipType.ed;
      default:
        return null;
    }
  }

  static bool isEnding(SkipType type) => type == SkipType.ed || type == SkipType.mixedEd;

  static String label(SkipType type) => switch (type) {
    SkipType.recap => currentL10n().coreSkipRecap,
    SkipType.ed || SkipType.mixedEd => currentL10n().coreSkipEnding,
    SkipType.op || SkipType.mixedOp => currentL10n().coreSkipOpening,
  };

  static bool isEnabled(SkipType type, SkipToggles toggles) => switch (type) {
    SkipType.recap => toggles.recap,
    SkipType.ed || SkipType.mixedEd => toggles.ed,
    SkipType.op || SkipType.mixedOp => toggles.op,
  };

  /// Whether `positionMs` is inside the segment, ignoring its last second.
  static bool covers(SkipSegment segment, int positionMs) =>
      positionMs >= segment.startMs && positionMs < segment.endMs - tailMarginMs;

  /// The segment to auto-skip now, or null. `firedStarts` holds the starts already skipped this episode (each
  /// fires once, so seeking back into an opening plays it); callers insert the returned start and clear the set on
  /// episode change. Nothing fires while a resume prompt or resume seek is pending.
  static SkipSegment? autoSkipAt({
    required int positionMs,
    required List<SkipSegment> segments,
    required SkipToggles toggles,
    required Set<int> firedStarts,
    required bool resumePending,
  }) {
    if (resumePending) return null;
    for (final segment in segments) {
      if (isEnabled(segment.type, toggles) &&
          !firedStarts.contains(segment.startMs) &&
          covers(segment, positionMs)) {
        return segment;
      }
    }
    return null;
  }

  /// The segment whose "Skip …" pill should show: one covering the position that is not about to be auto-skipped.
  static SkipSegment? pillSegment({
    required int positionMs,
    required List<SkipSegment> segments,
    required SkipToggles toggles,
    required Set<int> firedStarts,
    required bool resumePending,
  }) {
    final auto = autoSkipAt(
      positionMs: positionMs,
      segments: segments,
      toggles: toggles,
      firedStarts: firedStarts,
      resumePending: resumePending,
    );
    for (final segment in segments) {
      if (segment != auto && covers(segment, positionMs)) return segment;
    }
    return null;
  }

  /// Drops empty or out-of-range segments, clamps them into `[0, duration]` (when the duration is known) and
  /// sorts by start.
  static List<SkipSegment> sanitize(List<SkipSegment> segments, int durationMs) {
    final kept = <SkipSegment>[];
    for (final segment in segments) {
      var start = segment.startMs < 0 ? 0 : segment.startMs;
      var end = segment.endMs;
      if (durationMs > 0) {
        if (start >= durationMs) continue;
        if (end > durationMs) end = durationMs;
      }
      if (end > start) kept.add(segment.copyWith(startMs: start, endMs: end));
    }
    return stableSorted(kept, (a, b) => a.startMs.compareTo(b.startMs));
  }
}

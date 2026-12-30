/// Time labels and scrim stops, ported from iOS `PlayerGestureMath.time` and `PlayerScrim`.
abstract final class PlayerFormat {
  /// "4:05", "1:02:03"; negative times show as "0:00".
  static String time(Duration value) {
    final total = value.isNegative ? 0 : value.inSeconds;
    final hours = total ~/ 3600;
    final minutes = total % 3600 ~/ 60;
    final seconds = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:${two(minutes)}:${two(seconds)}' : '$minutes:${two(seconds)}';
  }

  /// "+10s", "−10s".
  static String seekLabel(int seconds) => seconds < 0 ? '−${-seconds}s' : '+${seconds}s';

  /// The fraction of [duration] at [position], clamped to 0…1 (0 while the duration is unknown).
  static double fraction(Duration position, Duration duration) {
    if (duration <= Duration.zero) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }
}

/// One scrim stop: black at [opacity] at [location] (0 top, 1 bottom).
typedef ScrimStop = ({double opacity, double location});

/// The controls' scrim: 0.7 black at the top fading to a light 0.18 dim over 70 points (150 in landscape), the dim
/// through the middle, then down to 0.8 black over the bottom 80 (190). Each band meets the next at the same opacity,
/// so no strip shows.
abstract final class PlayerScrim {
  static const middle = 0.18;

  static List<ScrimStop> stops({required double height, required bool landscape}) {
    if (height <= 0) return const [(opacity: middle, location: 0), (opacity: middle, location: 1)];
    final top = ((landscape ? 150 : 70) / height).clamp(0.0, 0.45);
    final bottom = (1 - (landscape ? 190 : 80) / height).clamp(top, 1.0);
    return [
      (opacity: 0.7, location: 0),
      (opacity: middle, location: top),
      (opacity: middle, location: bottom),
      (opacity: 0.8, location: 1),
    ];
  }
}

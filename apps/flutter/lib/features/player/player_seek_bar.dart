import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../design/theme.dart';
import 'player_format.dart';
import 'player_glass.dart';
import '../../l10n/l10n.dart';

/// iOS `PlayerSeekBar`: buffered and played layers on a 4 pt track, and a 14 pt thumb that grows while dragged with
/// the target time above it. The seek happens when the finger lifts.
class PlayerSeekBar extends StatefulWidget {
  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.onSeek,
    required this.onScrubbing,
    this.preview,
    this.skips = const [],
  });

  /// Skip segments (intro, outro, recap) as start and end: a yellow notch range on the track for each.
  final List<(Duration, Duration)> skips;

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<bool> onScrubbing;

  /// The remote's scrub target on a TV (held Left or Right): the thumb moves there with the time above it until the
  /// seek is committed. Null when not scrubbing with the remote.
  final Duration? preview;

  static const trackHeight = 4.0;
  static const thumb = 14.0;

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  Duration? _drag;

  Duration _at(double x, double width) {
    if (width <= 0 || widget.duration <= Duration.zero) return Duration.zero;
    final fraction = (x / width).clamp(0.0, 1.0);
    return Duration(milliseconds: (fraction * widget.duration.inMilliseconds).round());
  }

  void _update(double x, double width) {
    if (_drag == null) widget.onScrubbing(true);
    setState(() => _drag = _at(x, width));
  }

  /// VoiceOver/TalkBack swipe up or down: ±10 s, as iOS's adjustable action.
  Duration _stepped(int seconds) {
    var target = widget.position + Duration(seconds: seconds);
    if (target < Duration.zero) target = Duration.zero;
    if (widget.duration > Duration.zero && target > widget.duration) target = widget.duration;
    return target;
  }

  void _end(double width) {
    final target = _drag;
    setState(() => _drag = null);
    widget.onScrubbing(false);
    if (target != null) widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.palette.primary;
    return Semantics(
      label: context.l10n.mediaPlaybackPosition,
      value: PlayerFormat.time(widget.position),
      increasedValue: PlayerFormat.time(_stepped(10)),
      decreasedValue: PlayerFormat.time(_stepped(-10)),
      onIncrease: () => widget.onSeek(_stepped(10)),
      onDecrease: () => widget.onSeek(_stepped(-10)),
      child: SizedBox(
        height: 28,
        child: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          final shown = _drag ?? widget.preview ?? widget.position;
          final x = PlayerFormat.fraction(shown, widget.duration) * width;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _update(d.localPosition.dx, width),
            onHorizontalDragUpdate: (d) => _update(d.localPosition.dx, width),
            onHorizontalDragEnd: (_) => _end(width),
            onHorizontalDragCancel: () => _end(width),
            onTapUp: (d) {
              final target = _at(d.localPosition.dx, width);
              widget.onSeek(target);
            },
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              CustomPaint(
                size: Size(width, 28),
                painter: _TrackPainter(
                  played: PlayerFormat.fraction(shown, widget.duration),
                  buffered: PlayerFormat.fraction(widget.buffered, widget.duration),
                  playedColor: primary,
                  skips: [
                    for (final (start, end) in widget.skips)
                      (PlayerFormat.fraction(start, widget.duration), PlayerFormat.fraction(end, widget.duration)),
                  ],
                ),
              ),
              Positioned(
                left: x - PlayerSeekBar.thumb / 2,
                child: AnimatedScale(
                  scale: _drag == null && widget.preview == null ? 1 : 1.35,
                  duration: const Duration(milliseconds: 120),
                  curve: Curves.easeOut,
                  child: Container(
                    width: PlayerSeekBar.thumb,
                    height: PlayerSeekBar.thumb,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFFFFF),
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 3)],
                    ),
                  ),
                ),
              ),
              if (_drag != null || widget.preview != null)
                Positioned(
                  left: x,
                  top: -32,
                  child: FractionalTranslation(
                    translation: const Offset(-0.5, 0),
                    child: PlayerGlass(
                      tint: 0.5,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Text(PlayerFormat.time(shown), style: _pillStyle),
                    ),
                  ),
                ),
            ]),
          );
        }),
      ),
    );
  }
}

const _pillStyle = TextStyle(
  color: Color(0xFFFFFFFF),
  fontSize: 12,
  fontWeight: FontWeight.w600,
  fontFeatures: [FontFeature.tabularFigures()],
);

class _TrackPainter extends CustomPainter {
  _TrackPainter({required this.played, required this.buffered, required this.playedColor, this.skips = const []});

  final List<(double, double)> skips;

  final double played;
  final double buffered;
  final Color playedColor;

  @override
  void paint(Canvas canvas, Size size) {
    const h = PlayerSeekBar.trackHeight;
    final top = size.height / 2 - h / 2;
    void bar(double fraction, Color color) {
      if (fraction <= 0) return;
      final rect = Rect.fromLTWH(0, top, size.width * fraction, h);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(2)), Paint()..color = color);
    }

    bar(1, const Color(0x38FFFFFF));
    bar(buffered, const Color(0x66FFFFFF));
    // iOS: each segment a notch 2 points taller than the track, yellow at 55 %, at least 2 points wide.
    for (final (start, end) in skips) {
      final x = size.width * start;
      final w = (size.width * (end - start)).clamp(2.0, double.infinity);
      final rect = Rect.fromLTWH(x, top - 1, w, h + 2);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1)), Paint()..color = const Color(0x8CFFCC00));
    }
    bar(played, playedColor);
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.played != played || old.buffered != buffered || old.playedColor != playedColor || !listEquals(old.skips, skips);
}

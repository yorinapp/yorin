/// After "Summon card": the card back spinning in a pulsing glow, then the reveal: the back glows in the grade's colour,
/// a rank roulette builds up to the server's rank, the card flips, with haptics and confetti from Legendary up (iOS
/// `Cards/CardReveal.swift`, `CardRankProgress.swift` `RankRoulette`, `FriendsComponents.swift` `ConfettiView`).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/haptics.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../core/cards.dart';
import '../state/card_store.dart';
import 'card_back_painter.dart';
import 'card_shine.dart';
import 'cards_ui.dart' show CardFace, cardAspect, gradeColor;

/// The ranks shown by the roulette, one per tick, and how long each stays.
abstract final class RankRoulette {
  /// From E (the first rank), round and round, ending on [grade], at least [minimumTicks] long.
  static List<CardGrade> ticks(CardGrade grade, {int minimumTicks = 22}) {
    const all = CardGrade.values;
    var count = math.max(minimumTicks, 1);
    while ((count - 1) % all.length != grade.tier) {
      count++;
    }
    return [for (var i = 0; i < count; i++) all[i % all.length]];
  }

  /// Quick at first, then easing out, about 7x slower by the end; the ticks before the landing add up to [spin].
  static List<int> delays(int count, {int spin = 2350}) {
    if (count <= 1) return List.filled(math.max(count, 0), spin);
    final weights = [for (var i = 0; i < count; i++) 1 + 6 * math.pow(i / (count - 1), 2.6).toDouble()];
    final scale = spin / weights.take(count - 1).fold<double>(0, (a, b) => a + b);
    return [for (final w in weights) (w * scale).round()];
  }
}

/// Confetti falling for 2.6 s from the top, 90 pieces; [trigger] changes to start it (iOS `ConfettiView`).
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({super.key, required this.trigger});
  final int trigger;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst> with SingleTickerProviderStateMixin {
  static const duration = 2.6;
  static const colors = [
    Color(0xFFFFCC00), Color(0xFFFF9500), Color(0xFFFF2D55), Color(0xFF00C7BE), Color(0xFF007AFF), Color(0xFFAF52DE), Color(0xFFFF3B30), //
  ];
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void didUpdateWidget(ConfettiBurst old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && widget.trigger > 0 && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => CustomPaint(size: Size.infinite, painter: _ConfettiPainter(_controller.value * duration, _controller.isAnimating)),
          ),
        ),
      );
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter(this.elapsed, this.active);
  final double elapsed;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active || elapsed >= _ConfettiBurstState.duration) return;
    for (var index = 0; index < 90; index++) {
      final seed = index.toDouble();
      final x = (math.sin(seed * 12.9898) * 0.5 + 0.5) * size.width;
      final speed = 260 + (math.sin(seed * 78.233) * 0.5 + 0.5) * 320;
      final delay = (math.sin(seed * 3.17) * 0.5 + 0.5) * 0.5;
      final time = math.max(elapsed - delay, 0.0);
      if (time <= 0) continue;
      final y = -20 + speed * time;
      final sway = math.sin(time * 4 + seed) * 24;
      final rotation = time * (3 + seed % 5);
      final fade = math.max(0.0, 1 - math.max(elapsed - _ConfettiBurstState.duration + 0.6, 0) / 0.6);
      canvas.save();
      canvas.translate(x + sway, y);
      canvas.rotate(rotation);
      canvas.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -2.5, 8, 5), const Radius.circular(1.2)),
        Paint()..color = _ConfettiBurstState.colors[index % 7].withValues(alpha: fade),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.elapsed != elapsed || old.active != active;
}

/// The card back spinning slowly in a pulsing glow while the judge looks at the panel.
class CardSummoning extends StatefulWidget {
  const CardSummoning({super.key, required this.uploading});
  final bool uploading;

  @override
  State<CardSummoning> createState() => _CardSummoningState();
}

class _CardSummoningState extends State<CardSummoning> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(days: 1))..forward();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    const white = Color(0xFFFFFFFF);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _clock,
          builder: (context, _) {
            final t = reduce ? 0.0 : _clock.value * 86400;
            final angle = reduce ? 0.0 : math.sin(t * 1.4) * 18 * math.pi / 180;
            final scale = reduce ? 1.0 : 1 + 0.03 * math.sin(t * 2.2);
            final glow = const Color(0xFFAF52DE).withValues(alpha: (0.6 + 0.3 * math.sin(t * 3)).clamp(0, 1).toDouble());
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.001)
                ..rotateY(angle)
                ..scaleByDouble(scale, scale, 1, 1),
              child: Container(
                width: 210,
                decoration: BoxDecoration(boxShadow: [BoxShadow(color: glow, blurRadius: 30)]),
                child: CardBackView(content: const CardBackContent(grade: CardGrade.common), label: l10n.socialCardSummoning),
              ),
            );
          },
        ),
        const SizedBox(height: 28),
        Text(widget.uploading ? l10n.socialCardPreparingPanel : l10n.socialCardSummoning,
            style: IosType.title2.bold.copyWith(color: white, fontFamily: 'serif')),
        const SizedBox(height: 6),
        Text(l10n.socialCardJudgeStudying, style: IosType.subheadline.copyWith(color: const Color(0xB3FFFFFF))),
        const SizedBox(height: 28),
        const CupertinoActivityIndicator(radius: 14, color: white),
      ]),
    );
  }
}

/// The spinning rank letter on the glowing back.
class RankRouletteView extends StatelessWidget {
  const RankRouletteView({super.key, required this.grade, required this.landed, required this.time});
  final CardGrade grade;
  final bool landed;
  final double time;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = gradeColor(grade);
    const white = Color(0xFFFFFFFF);
    final turn = time * (landed ? 0.25 : 1.8);
    return Semantics(
      label: landed ? l10n.socialCardRankLockedSpoken(grade.rank) : l10n.socialCardRankCalculatingSpoken,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: landed ? 1.12 : 1,
        duration: const Duration(milliseconds: 420),
        curve: Curves.elasticOut,
        child: SizedBox(
          width: 150,
          height: 150,
          child: Stack(alignment: Alignment.center, children: [
            CustomPaint(size: const Size(150, 150), painter: _RingPainter(color, turn * math.pi, landed)),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text(grade.rank, style: TextStyle(fontSize: landed ? 58 : 48, fontWeight: FontWeight.w900, color: white, decoration: TextDecoration.none)),
              Opacity(
                opacity: 0.75,
                child: Text(landed ? l10n.socialCardRankLocked : l10n.socialCardRankCalculating,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.4, color: white, decoration: TextDecoration.none)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.color, this.rotation, this.landed);
  final Color color;
  final double rotation;
  final bool landed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(5);
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x24FFFFFF),
    );
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(rotation);
    canvas.translate(-size.width / 2, -size.height / 2);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = landed ? 9 : 6
      ..shader = SweepGradient(colors: [color.withValues(alpha: 0), color, const Color(0xFFFFFFFF), color, color.withValues(alpha: 0)]).createShader(rect);
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = arc.strokeWidth
      ..color = color.withValues(alpha: 0.9)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, landed ? 10 : 5);
    // trim(0.04 .. 0.72) of the circle, starting at the right.
    const start = 0.04 * 2 * math.pi;
    const sweep = 0.68 * 2 * math.pi;
    canvas.drawArc(rect, start, sweep, false, glow);
    canvas.drawArc(rect, start, sweep, false, arc);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.rotation != rotation || old.color != color || old.landed != landed;
}

/// The reveal. The card (and its rank) came back from the server before this starts; the roulette only builds up to it.
class CardRevealView extends ConsumerStatefulWidget {
  const CardRevealView({super.key, required this.card, required this.done});
  final YorinCard card;
  final VoidCallback done;

  @override
  ConsumerState<CardRevealView> createState() => _CardRevealViewState();
}

class _CardRevealViewState extends ConsumerState<CardRevealView> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(days: 1))..forward();
  bool _flipped = false;
  bool _glowing = false;
  CardGrade? _rolling;
  bool _landed = false;
  int _confetti = 0;
  bool _cancelled = false;

  double get _time => _clock.value * 86400;

  @override
  void initState() {
    super.initState();
    unawaited(_play());
  }

  @override
  void dispose() {
    _cancelled = true;
    _clock.dispose();
    super.dispose();
  }

  Future<bool> _wait(int ms) async {
    await Future<void>.delayed(Duration(milliseconds: ms));
    return !_cancelled && mounted;
  }

  Future<void> _play() async {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final grade = widget.card.grade;
    setState(() => _glowing = true);
    Haptics.play(HapticEvent.press);
    if (reduce) {
      setState(() {
        _rolling = grade;
        _landed = true;
      });
      if (!await _wait(700)) return;
    } else {
      final ticks = RankRoulette.ticks(grade);
      final delays = RankRoulette.delays(ticks.length);
      for (final (index, tick) in ticks.indexed) {
        final last = index == ticks.length - 1;
        setState(() {
          _rolling = tick;
          _landed = last;
        });
        Haptics.play(last ? HapticEvent.success : HapticEvent.selection);
        if (!await _wait(last ? 650 : delays[index])) return;
      }
    }
    setState(() {
      _flipped = true;
      if (grade.celebrates) _confetti++;
    });
    Haptics.play(HapticEvent.success);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final card = widget.card;
    final store = ref.read(cardStoreProvider.notifier);
    final pulled = ref.watch(cardStoreProvider).pulledToday[store.me] ?? 0;
    const white = Color(0xFFFFFFFF);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(alignment: Alignment.center, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              transitionBuilder: (child, animation) => ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(animation), child: FadeTransition(opacity: animation, child: child)),
              child: _flipped
                  ? SizedBox(
                      key: const ValueKey('front'),
                      width: 260,
                      height: 260 / cardAspect,
                      child: Stack(fit: StackFit.expand, children: [
                        CardFace(card: card, width: 260),
                        CardShineLayer(grade: card.grade, radiusFraction: 0.05),
                      ]),
                    )
                  : AnimatedBuilder(
                      key: const ValueKey('back'),
                      animation: _clock,
                      builder: (context, _) => AnimatedScale(
                        scale: _glowing ? 1.04 : 0.9,
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeInOut,
                        child: SizedBox(
                          width: 260,
                          child: Stack(alignment: Alignment.center, children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 900),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [BoxShadow(color: _glowing ? gradeColor(card.grade).withValues(alpha: 0.6) : const Color(0x00000000), blurRadius: 36)],
                              ),
                              child: CardBackView(content: CardBackContent(grade: _glowing ? card.grade : CardGrade.common)),
                            ),
                            if (_rolling != null) RankRouletteView(grade: _rolling!, landed: _landed, time: _time),
                          ]),
                        ),
                      ),
                    ),
            ),
          ),
          Positioned.fill(child: ConfettiBurst(trigger: _confetti)),
        ]),
        if (_flipped) ...[
          const SizedBox(height: 18),
          Text(card.grade.label(l10n).toUpperCase(),
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 2, color: gradeColor(card.grade), decoration: TextDecoration.none)),
          Text(card.cardName, style: IosType.title3.bold.copyWith(color: white, fontFamily: 'serif')),
          Text(l10n.socialCardPulledToday(pulled, CardRules.dailyLimit), style: IosType.caption.copyWith(color: const Color(0x99FFFFFF))),
          if (card.frameStatus.isWaiting)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l10n.socialCardForging, style: IosType.footnote.copyWith(color: const Color(0xB3FFFFFF))),
            ),
          const SizedBox(height: 18),
          CupertinoButton.filled(onPressed: widget.done, child: Text(l10n.commonDone)),
        ],
      ]),
    );
  }
}

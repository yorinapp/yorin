import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../l10n/l10n.dart';
import 'reading_activity.dart';

/// The card at the top of Recents (iOS `ReadingStatsCard`): the reading streak, chapters and time read over the last
/// seven days, and a bar per day. Numbers count up, bars spring in one after another, the card grows in from 96% and
/// the flame bounces when it appears, unless Reduce Motion is on. At accessibility text sizes the figures stack.
class ReadingStatsCard extends StatefulWidget {
  const ReadingStatsCard({super.key, required this.activity, this.onOpen, this.onOpenRecaps});

  final ReadingActivity activity;

  /// Opens the statistics.
  final VoidCallback? onOpen;

  /// Opens the reading recaps, from the strip under the figures; no strip without it.
  final VoidCallback? onOpenRecaps;

  @override
  State<ReadingStatsCard> createState() => _ReadingStatsCardState();
}

class _ReadingStatsCardState extends State<ReadingStatsCard> with SingleTickerProviderStateMixin {
  static const _initials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  /// The entrance: `.spring(response: 0.55, dampingFraction: 0.8).delay(0.1)`.
  late final AnimationController _reveal =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final Animation<double> _spring = CurvedAnimation(
    parent: _reveal,
    curve: const Interval(0.11, 1, curve: Curves.easeOutBack),
  );
  bool _started = false;

  ReadingActivity get activity => widget.activity;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  String _accessibilityText(L10n l10n) => l10n.recentsStatsSpoken(
        l10n.recentsStatsStreak(activity.streak),
        l10n.recentsStatsChapters(activity.chapters),
        formatReadDuration(activity.timeRead, l10n: l10n),
      );

  /// iOS `dynamicTypeSize.isAccessibilitySize`: the text scaled past the largest standard size.
  bool _large(BuildContext context) => MediaQuery.textScalerOf(context).scale(17) / 17 > 1.5;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(card);
    final content = DecoratedBox(
      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: context.l10n.recentsStatsLabel,
            value: _accessibilityText(context.l10n),
            hint: context.l10n.recentsStatsHint,
            excludeSemantics: true,
            child: PressableScale(onPressed: widget.onOpen, child: _figures(context, accent)),
          ),
          if (widget.onOpenRecaps != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Container(height: 0.5, color: palette.onSurface.withValues(alpha: 0.08)),
            ),
            Semantics(
              button: true,
              identifier: 'recaps-entry',
              label: context.l10n.recentsRecaps,
              excludeSemantics: true,
              child: PressableScale(
                onPressed: widget.onOpenRecaps,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.sparkles, size: 14, color: accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(context.l10n.recentsRecaps, style: IosType.caption.semibold.copyWith(color: accent)),
                      ),
                      Icon(CupertinoIcons.chevron_right, size: 11, color: palette.secondaryText.withValues(alpha: 0.6)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return AnimatedBuilder(
      animation: _reveal,
      builder: (context, child) {
        final t = _spring.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
        );
      },
      child: content,
    );
  }

  /// A figure that counts up from 0 as the card appears (iOS `.contentTransition(.numericText())`).
  Widget _count(int value, TextStyle style) => AnimatedBuilder(
        animation: _reveal,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_reveal.value.clamp(0.0, 1.0));
          return Text('${(value * t).round()}', style: style);
        },
      );

  Widget _figures(BuildContext context, Color accent) {
    final palette = context.palette;
    final large = _large(context);
    final numbers = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            _count(activity.chapters, IosType.title3.bold.tabular.copyWith(color: palette.onSurface)),
            const SizedBox(width: 4),
            Text(
              context.l10n.recentsStatsChaptersUnit(activity.chapters),
              style: IosType.subheadline.copyWith(color: palette.secondaryText),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.clock, size: 11, color: palette.secondaryText),
            const SizedBox(width: 4),
            AnimatedBuilder(
              animation: _reveal,
              builder: (context, _) => Text(
                _reveal.value > 0.11 ? formatReadDuration(activity.timeRead, l10n: context.l10n) : context.l10n.recentsDurationMinutes(0),
                style: IosType.caption.medium.tabular.copyWith(color: palette.secondaryText),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(context.l10n.recentsStatsLast7Days, style: IosType.caption2.copyWith(color: palette.secondaryText)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 17),
      child: large
          // `AdaptiveStack`: stacked at accessibility text sizes, where the row has no room for the figures.
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _streak(context),
                const SizedBox(height: 14),
                numbers,
                const SizedBox(height: 14),
                _bars(context, accent),
              ],
            )
          : Row(
              children: [
                _streak(context),
                const SizedBox(width: 14),
                Container(width: 0.5, height: 52, color: palette.onSurface.withValues(alpha: 0.08)),
                const SizedBox(width: 14),
                numbers,
                const Spacer(),
                _bars(context, accent),
              ],
            ),
    );
  }

  Widget _streak(BuildContext context) {
    final palette = context.palette;
    final lit = activity.streak > 0;
    final flame = lit && activity.readToday ? CupertinoColors.systemOrange.resolveFrom(context) : palette.secondaryText;
    final icon = Icon(lit ? CupertinoIcons.flame_fill : CupertinoIcons.flame, size: 26, color: const Color(0xFFFFFFFF));
    return SizedBox(
      width: 52,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // `flame.gradient`: the colour lighter at the top; `.symbolEffect(.bounce)` once the card is in.
          AnimatedBuilder(
            animation: _reveal,
            builder: (context, child) {
              final v = _reveal.value;
              final bounce = lit && v > 0.6 ? 1 + 0.18 * (1 - ((v - 0.6) / 0.4 - 0.5).abs() * 2).clamp(0.0, 1.0) : 1.0;
              return Transform.scale(scale: bounce, child: child);
            },
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.lerp(flame, const Color(0xFFFFFFFF), 0.25)!, flame],
              ).createShader(bounds),
              child: icon,
            ),
          ),
          const SizedBox(height: 2),
          _count(activity.streak, IosType.title2.bold.tabular.copyWith(color: palette.onSurface)),
          Text(
            context.l10n.recentsStatsDaysUnit(activity.streak),
            style: IosType.caption2.medium.copyWith(color: palette.secondaryText),
          ),
        ],
      ),
    );
  }

  Widget _bars(BuildContext context, Color accent) {
    final palette = context.palette;
    final maximum = activity.maxPerDay.toDouble();
    // The day letters grow with the text size only up to xLarge.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.18);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (index, day) in activity.days.indexed) ...[
            if (index > 0) const SizedBox(width: 5),
            Builder(builder: (context) {
              final isToday = index == activity.days.length - 1;
              // `.spring(response: 0.5, dampingFraction: 0.7).delay(0.05 * index)`.
              final start = (0.11 + 0.05 * index).clamp(0.0, 0.6);
              final grow = Interval(start, 1, curve: Curves.easeOutBack);
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 44,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: AnimatedBuilder(
                        animation: _reveal,
                        builder: (context, _) => Container(
                          width: 8,
                          height: (44 * (maximum == 0 ? 0 : day.chapters / maximum) * grow.transform(_reveal.value))
                              .clamp(6.0, 44.0),
                          decoration: ShapeDecoration(
                            color: day.chapters > 0
                                ? accent.withValues(alpha: isToday ? 1 : 0.6)
                                : palette.onSurface.withValues(alpha: 0.1),
                            shape: const StadiumBorder(),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _initials[day.date.weekday - 1],
                    style: (isToday ? IosType.caption2.bold : IosType.caption2.medium)
                        .copyWith(color: isToday ? palette.onSurface : palette.secondaryText),
                  ),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// The "Today" card under the view picker (iOS `HabitsHeader` today strip): chapters and time read today, or
/// "Nothing yet".
class TodayCard extends StatelessWidget {
  const TodayCard({super.key, required this.activity, this.onOpen});

  final ReadingActivity activity;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(card);
    final today = activity.days.isEmpty ? 0 : activity.days.last.chapters;
    final text = today == 0 ? context.l10n.recentsTodayNothing : context.l10n.recentsStatsChapters(today);
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: true,
        label: context.l10n.recentsTodaySpoken(text),
        excludeSemantics: true,
        child: PressableScale(
          onPressed: onOpen,
          // iOS `TodayPill`: 8 in, 14 out, 8 above and below, a 16-point card.
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
            decoration: ShapeDecoration(
              color: card,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: accent.withValues(alpha: 0.14), shape: BoxShape.circle),
                  child: Icon(CupertinoIcons.book_fill, size: 16, color: accent),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.l10n.recentsToday, style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
                    const SizedBox(height: 1),
                    Text(text, style: IosType.subheadline.semibold.tabular.copyWith(color: palette.onSurface)),
                  ],
                ),
                const SizedBox(width: 12),
                Icon(CupertinoIcons.chevron_right, size: 12, color: palette.secondaryText.withValues(alpha: 0.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

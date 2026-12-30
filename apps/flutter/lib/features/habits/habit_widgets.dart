/// Shared pieces of the habits screens: the themed card, its header, stat tiles, and the small charts the stats and
/// recap pages draw (iOS uses Swift Charts; these are plain painters in the same look).
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../settings/widgets/settings_icon.dart';
import 'habit_dates.dart';

/// iOS system colours the stats pages use for charts and tiles.
abstract final class HabitColors {
  static const blue = Color(0xFF007AFF);
  static const orange = Color(0xFFFF9500);
  static const green = Color(0xFF34C759);
  static const pink = Color(0xFFFF2D55);
  static const purple = Color(0xFFAF52DE);
  static const teal = Color(0xFF30B0C7);
  static const yellow = Color(0xFFFFCC00);
  static const red = Color(0xFFFF3B30);
  static const indigo = Color(0xFF5856D6);

  static const chart = [blue, orange, green, pink, purple, teal, yellow, red, indigo];
}

/// SwiftUI's `.redacted(reason: .placeholder)` for the habit widgets below it: their text draws as rounded grey
/// blocks of the same size, and is hidden from VoiceOver.
class Redacted extends InheritedWidget {
  const Redacted({super.key, this.active = true, required super.child});

  final bool active;

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Redacted>()?.active ?? false;

  @override
  bool updateShouldNotify(Redacted old) => old.active != active;
}

/// [text] as is, or as a placeholder block of its size inside a [Redacted] scope.
Widget redactable(BuildContext context, Widget text) {
  if (!Redacted.of(context)) return text;
  return ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.palette.onSurface.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Opacity(opacity: 0, child: text),
    ),
  );
}

/// `themedCard`: the page's card colour on a rounded rectangle.
class HabitCard extends StatelessWidget {
  const HabitCard({super.key, required this.child, this.padding = 16, this.radius = 16, this.color});

  final Widget child;
  final double padding;
  final double radius;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: color ?? palette.card(dark: context.isDark),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

/// A section title above a card, in the style of grouped list headers.
class CardHeader extends StatelessWidget {
  const CardHeader(this.title, {super.key, this.icon});

  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = context.palette.secondaryText;
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 6)],
            Flexible(
              child: redactable(
                context,
                Text(
                  title.toUpperCase(),
                  style: IosType.footnote.semibold.copyWith(color: color),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A card with its [CardHeader] above it.
class HabitSection extends StatelessWidget {
  const HabitSection({super.key, required this.title, this.icon, required this.child});

  final String title;
  final IconData? icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [CardHeader(title, icon: icon), const SizedBox(height: 10), child],
      );
}

/// A big number with a label and an icon, for stats and summaries.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.title, required this.value, required this.icon, required this.color, this.detail, this.glyph});

  /// Drawn in the icon square instead of [icon], for SF Symbols CupertinoIcons lacks.
  final Widget? glyph;
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final secondary = context.palette.secondaryText;
    return Semantics(
      container: true,
      child: HabitCard(
        padding: 14,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsIcon(icon: icon, color: color, size: 26, glyph: glyph),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: redactable(
                context,
                Text(value, maxLines: 1, style: IosType.title2.bold.tabular.copyWith(color: context.palette.onSurface)),
              ),
            ),
            const SizedBox(height: 2),
            redactable(
              context,
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: secondary)),
            ),
            // iOS: caption on 16-pt lines (the tile with a detail is 125 pt tall on the simulator).
            if (detail != null)
              redactable(
                context,
                Text(detail!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(height: 16 / 12, color: secondary)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Two tiles per row (one below 320 points).
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth < 320 ? 1 : 2;
      final width = (box.maxWidth - 12 * (columns - 1)) / columns;
      // LazyVGrid centres a shorter tile against the taller one in its row.
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [for (final c in children) SizedBox(width: width, child: c)],
      );
    });
  }
}

/// A plain legend row: dot, title, count.
class LegendRow extends StatelessWidget {
  const LegendRow({super.key, required this.title, required this.count, required this.color});

  final String title;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final onSurface = context.palette.onSurface;
    return Semantics(
      container: true,
      child: Row(
        children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: redactable(context, Text(title, style: IosType.subheadline.copyWith(color: onSurface))),
            ),
          ),
          redactable(context, Text('$count', style: IosType.subheadline.semibold.tabular.copyWith(color: onSurface))),
        ],
      ),
    );
  }
}

/// A tappable card-sized row that dims while pressed (iOS `PressableStyle`).
class PressableCard extends StatefulWidget {
  const PressableCard({super.key, required this.onTap, required this.child, this.semanticLabel});

  final VoidCallback onTap;
  final Widget child;
  final String? semanticLabel;

  @override
  State<PressableCard> createState() => _PressableCardState();
}

class _PressableCardState extends State<PressableCard> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 90),
            opacity: _down ? 0.6 : 1,
            child: widget.child,
          ),
        ),
      );
}

// MARK: Charts

/// Vertical bars from a baseline, one per value; [highlight] bars use the full colour, others [dim].
class BarsChart extends StatelessWidget {
  const BarsChart({
    super.key,
    required this.values,
    required this.color,
    this.highlight,
    this.dim = 0.45,
    this.height = 120,
    this.labels,
    this.labelEvery = 1,
    this.radius = 4,
    this.maxBarWidth,
    this.yLabel,
  });

  final List<double> values;
  final Color color;

  /// The index drawn in the full colour; null draws every bar in it.
  final int? highlight;
  final double dim;
  final double height;

  /// Under each bar, every [labelEvery]th.
  final List<String>? labels;
  final int labelEvery;
  final double radius;
  final double? maxBarWidth;
  final String? yLabel;

  @override
  Widget build(BuildContext context) {
    final secondary = context.palette.secondaryText;
    final most = math.max(values.fold<double>(0, math.max), 1.0);
    return SizedBox(
      height: height + (labels == null ? 0 : 18),
      child: Column(
        children: [
          if (yLabel != null)
            Align(alignment: Alignment.centerLeft, child: Text(yLabel!, style: IosType.caption2.copyWith(color: secondary))),
          Expanded(
            child: CustomPaint(
              size: Size.infinite,
              painter: _BarsPainter(
                values: values,
                most: most,
                color: color,
                highlight: highlight,
                dim: dim,
                radius: radius,
                maxBarWidth: maxBarWidth,
                grid: secondary.withValues(alpha: 0.25),
              ),
            ),
          ),
          if (labels != null)
            SizedBox(
              height: 18,
              child: Row(
                children: [
                  for (var i = 0; i < values.length; i++)
                    Expanded(
                      child: Center(
                        child: i % labelEvery == 0 && i < labels!.length
                            ? FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(labels![i], style: IosType.caption2.copyWith(color: secondary)),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.values,
    required this.most,
    required this.color,
    required this.highlight,
    required this.dim,
    required this.radius,
    required this.maxBarWidth,
    required this.grid,
  });

  final List<double> values;
  final double most;
  final Color color;
  final int? highlight;
  final double dim;
  final double radius;
  final double? maxBarWidth;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), Paint()..color = grid..strokeWidth = 1);
    final slot = size.width / values.length;
    final barWidth = math.min(slot * 0.7, maxBarWidth ?? double.infinity);
    for (var i = 0; i < values.length; i++) {
      final h = values[i] <= 0 ? 0.0 : math.max(2.0, (size.height - 2) * values[i] / most);
      if (h == 0) continue;
      final left = slot * i + (slot - barWidth) / 2;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, size.height - 1 - h, barWidth, h),
        topLeft: Radius.circular(radius),
        topRight: Radius.circular(radius),
      );
      final full = highlight == null || highlight == i;
      canvas.drawRRect(rect, Paint()..color = full ? color : color.withValues(alpha: dim));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.values != values || old.color != color || old.highlight != highlight || old.most != most;
}

/// Horizontal bars with a name on the left and a value label at the end of each (the by-source and genre charts).
class HBarChart extends StatelessWidget {
  const HBarChart({super.key, required this.entries, required this.color, this.rowHeight = 30});

  /// Name, value and its label.
  final List<({String name, double value, String label})> entries;
  final Color color;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final most = math.max(entries.fold<double>(0, (a, e) => math.max(a, e.value)), 1.0);
    return LayoutBuilder(builder: (context, box) {
      final nameWidth = math.min(box.maxWidth * 0.38, 150.0);
      return Column(
        children: [
          for (final e in entries)
            SizedBox(
              height: rowHeight,
              child: Row(
                children: [
                  SizedBox(
                    width: nameWidth,
                    child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.onSurface)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LayoutBuilder(builder: (context, bar) {
                      final labelRoom = 54.0;
                      final width = math.max(4.0, (bar.maxWidth - labelRoom) * e.value / most);
                      return Row(
                        children: [
                          Container(
                            width: width,
                            height: rowHeight * 0.55,
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              e.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.caption2.tabular.copyWith(color: palette.secondaryText),
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                ],
              ),
            ),
        ],
      );
    });
  }
}

/// A line over a soft area, with the points marked (chapters per week).
class AreaLineChart extends StatelessWidget {
  const AreaLineChart({super.key, required this.values, required this.color, this.height = 140, this.labels});

  final List<double> values;
  final Color color;
  final double height;

  /// Under the chart, evenly spaced (every 4th value's label, as iOS strides by 4 weeks).
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final secondary = context.palette.secondaryText;
    return SizedBox(
      height: height + (labels == null ? 0 : 18),
      child: Column(
        children: [
          Expanded(
            child: CustomPaint(
              size: Size.infinite,
              painter: _AreaPainter(values: values, color: color, grid: secondary.withValues(alpha: 0.25)),
            ),
          ),
          if (labels != null)
            SizedBox(
              height: 18,
              child: Row(
                children: [
                  for (var i = 0; i < values.length; i++)
                    Expanded(
                      child: Center(
                        child: i % 4 == 0 && i < labels!.length
                            ? OverflowBox(
                                maxWidth: 60,
                                child: Text(labels![i], maxLines: 1, style: IosType.caption2.copyWith(color: secondary)),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _AreaPainter extends CustomPainter {
  _AreaPainter({required this.values, required this.color, required this.grid});

  final List<double> values;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final most = math.max(values.fold<double>(0, math.max), 1.0);
    final slot = size.width / values.length;
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(slot * i + slot / 2, size.height - 6 - (size.height - 12) * values[i] / most),
    ];
    for (final f in [0.0, 0.5, 1.0]) {
      final y = size.height - 6 - (size.height - 12) * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = grid..strokeWidth = 0.5);
    }
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final mid = (a.dx + b.dx) / 2;
      line.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final area = Path.from(line)
      ..lineTo(points.last.dx, size.height - 6)
      ..lineTo(points.first.dx, size.height - 6)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawPath(line, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2);
    for (final p in points) {
      canvas.drawCircle(p, 2.4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_AreaPainter old) => old.values != values || old.color != color;
}

/// A ring: a faint track and an arc for [fraction], or segments for a donut.
class RingChart extends StatelessWidget {
  const RingChart({super.key, this.fraction, this.segments, this.colors, required this.color, this.stroke = 12, this.size = 96, this.child});

  /// 0 to 1, drawn clockwise from the top.
  final double? fraction;

  /// Segment values (donut), coloured by [colors].
  final List<double>? segments;
  final List<Color>? colors;
  final Color color;
  final double stroke;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(fraction: fraction, segments: segments, colors: colors, color: color, stroke: stroke),
          child: child == null ? null : Center(child: child),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.fraction, required this.segments, required this.colors, required this.color, required this.stroke});

  final double? fraction;
  final List<double>? segments;
  final List<Color>? colors;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final track = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final segs = segments;
    if (segs != null && colors != null) {
      final total = segs.fold<double>(0, (a, b) => a + b);
      if (total <= 0) {
        canvas.drawArc(rect, 0, math.pi * 2, false, track);
        return;
      }
      const gap = 0.03;
      var start = -math.pi / 2;
      for (var i = 0; i < segs.length; i++) {
        final sweep = math.pi * 2 * segs[i] / total;
        final paint = Paint()
          ..color = colors![i % colors!.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke;
        canvas.drawArc(rect, start + gap / 2, math.max(sweep - gap, 0.001), false, paint);
        start += sweep;
      }
      return;
    }
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    final f = (fraction ?? 0).clamp(0.0, 1.0);
    if (f > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * f,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.fraction != fraction || old.segments != segments || old.color != color;
}

/// A small bar per day, empty days as stubs; for tiles, where a chart's axes would crowd.
class DayBars extends StatelessWidget {
  const DayBars({super.key, required this.chapters, required this.tint, this.height = 40});

  final List<int> chapters;
  final Color tint;
  final double height;

  @override
  Widget build(BuildContext context) {
    final most = math.max(chapters.fold<int>(0, math.max), 1);
    final tight = chapters.length > 10;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < chapters.length; i++)
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: tight ? null : 14,
                    height: math.max(4, height * chapters[i] / most),
                    margin: EdgeInsets.symmetric(horizontal: tight ? 0.75 : 2),
                    decoration: BoxDecoration(
                      color: chapters[i] > 0 ? tint : tint.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(tight ? 1.5 : 3),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A horizontal progress bar (iOS `ProgressView(value:)`).
class ProgressBar extends StatelessWidget {
  const ProgressBar({super.key, required this.value, required this.color, this.height = 4});

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: context.palette.onSurface.withValues(alpha: 0.12))),
              FractionallySizedBox(
                widthFactor: value.clamp(0.0, 1.0),
                child: ColoredBox(color: color, child: SizedBox(height: height)),
              ),
            ],
          ),
        ),
      );
}

// MARK: Rows

/// The image headers of a manga's source (Referer, User-Agent), if the source is loaded.
Map<String, String> habitSourceHeaders(WidgetRef ref, int sourceId) =>
    ref.watch(sourceByIdProvider(sourceId))?.headers ?? const {};

/// A series row: cover, title and subtitle (iOS `MangaListRow`).
class SeriesRow extends ConsumerWidget {
  const SeriesRow({super.key, required this.title, required this.sourceId, this.coverUrl, this.subtitle, this.coverWidth = 40});

  final String title;
  final int sourceId;
  final String? coverUrl;
  final String? subtitle;
  final double coverWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return Row(
      children: [
        SizedBox(width: coverWidth, child: CoverImage(url: coverUrl, headers: habitSourceHeaders(ref, sourceId), radius: 4)),
        const SizedBox(width: Spacing.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
              if (subtitle != null)
                Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
            ],
          ),
        ),
      ],
    );
  }
}

/// "▲ 12%", "▼ 8%", or "= 0%" for no change (iOS `RecapFormat.change`).
String changeText(double fraction) {
  final percent = (fraction.abs() * 100).round();
  if (percent <= 0) return '= 0%';
  return fraction > 0 ? '▲ $percent%' : '▼ $percent%';
}

String spokenChange(double fraction, String noun) {
  final percent = (fraction.abs() * 100).round();
  final l10n = currentL10n();
  if (percent <= 0) return l10n.habitsSpokenSameAsLast(noun);
  return fraction > 0 ? l10n.habitsSpokenUpOnLast(noun, percent) : l10n.habitsSpokenDownOnLast(noun, percent);
}

Color changeColor(BuildContext context, double fraction) =>
    fraction > 0.005 ? HabitColors.green : (fraction < -0.005 ? HabitColors.orange : context.palette.secondaryText);

/// A page's centered empty state under a large title (ContentUnavailableView with top padding).
class HabitEmpty extends StatelessWidget {
  const HabitEmpty({super.key, required this.icon, required this.title, required this.message});

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 80, left: Spacing.xxl, right: Spacing.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: palette.secondaryText),
          const SizedBox(height: Spacing.m),
          Text(title, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          const SizedBox(height: Spacing.s),
          Text(message, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// A page body scrolling [children] 22 apart with the screen's side padding (iOS `ScrollView { VStack(spacing: 22) }`).
class HabitScroll extends StatelessWidget {
  const HabitScroll({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        sliver: SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 22), children[i]],
                ],
              ),
            ),
          ),
        ),
      );
}

/// "Nov 3" style label list for a run of days.
List<String> dayNumberLabels(List<DateTime> days) => [for (final d in days) '${d.day}'];

/// Weekday initials ("M", "T"...) for a run of days.
List<String> weekdayInitials(List<DateTime> days) => [for (final d in days) HabitDates.weekdayShort(HabitDates.iosWeekday(d)).substring(0, 1)];

/// SF Symbols' `book.closed.fill`, which CupertinoIcons lacks: a closed cover with the spine on the left and the
/// page edge along the bottom, cut out in [background] (the tile's colour).
class BookClosedIcon extends StatelessWidget {
  const BookClosedIcon({super.key, required this.size, required this.color, required this.background});
  final double size;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size * 0.8, size), painter: _BookClosedPainter(color, CupertinoDynamicColor.resolve(background, context)));
}

class _BookClosedPainter extends CustomPainter {
  _BookClosedPainter(this.color, this.background);
  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRRect(RRect.fromLTRBR(0, 0, w, h, Radius.circular(w * 0.16)), Paint()..color = color);
    final cut = Paint()
      ..color = background
      ..strokeWidth = w * 0.09
      ..strokeCap = StrokeCap.round;
    // The spine, and the pages' edge across the bottom.
    canvas
      ..drawLine(Offset(w * 0.24, h * 0.06), Offset(w * 0.24, h * 0.94), cut)
      ..drawLine(Offset(w * 0.36, h * 0.8), Offset(w * 0.92, h * 0.8), cut);
  }

  @override
  bool shouldRepaint(_BookClosedPainter old) => old.color != color || old.background != background;
}

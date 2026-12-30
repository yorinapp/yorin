/// The profile's chart sections: reading time, hours of the day, XP over time, genres, top series, season history,
/// challenge trophies and records against rivals (iOS `ArenaProfileSections.swift`, `ArenaPlayerProfile.swift`).
/// Charts are drawn with `CustomPainter`s.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../core/arena_rules.dart';
import '../core/arena_snapshot.dart';
import '../core/friends_models.dart';
import '../core/league_math.dart';
import 'arena_widgets.dart';

const _cool = Color(0xFF6AA8FF);
const _warm = Color(0xFF8B5CF6);
const _hot = Color(0xFFFF5A4E);
const _violet = Color(0xFF000000 | ArenaXP.colorHex);

/// A card with an icon title (iOS `LeagueCard`).
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.title, required this.icon, this.trailing, required this.child});
  final String title;
  final IconData icon;
  final String? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ArenaSectionTitle(title, icon: icon, trailing: trailing),
        const SizedBox(height: 10),
        ArenaCard(child: child),
      ]);
}

/// All time, season and week as three big numbers.
class ReadingTimeCard extends StatelessWidget {
  const ReadingTimeCard({super.key, required this.stats});
  final PlayerStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    Widget big(String value, String label) => Expanded(
          child: Column(children: [
            FittedBox(child: Text(value, style: IosType.title3.bold.copyWith(color: palette.onSurface))),
            Text(label, style: IosType.caption2.copyWith(color: palette.secondaryText)),
          ]),
        );
    return ProfileCard(
      title: l10n.socialProfileReadingTime,
      icon: CupertinoIcons.hourglass,
      child: Row(children: [
        big(LeagueFormat.duration(l10n, stats.allSeconds), l10n.socialProfileAllTime),
        big(LeagueFormat.duration(l10n, stats.seasonSeconds), l10n.socialPeriodSeason),
        big(LeagueFormat.duration(l10n, stats.weekSeconds), l10n.socialPeriodWeek),
      ]),
    );
  }
}

Color heat(double fraction) => fraction < 0.5
    ? Color.lerp(_cool, _warm, fraction * 2)!
    : Color.lerp(_warm, _hot, (fraction - 0.5) * 2)!;

/// Chapters per hour of the day as 24 bars coloured cool to hot, with the peak hour.
class HourStrip extends StatelessWidget {
  const HourStrip({super.key, required this.hours});
  final List<int> hours;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final top = math.max(hours.isEmpty ? 0 : hours.reduce(math.max), 1);
    final peak = hours.isNotEmpty && hours.reduce(math.max) > 0 ? hours.indexOf(hours.reduce(math.max)) : null;
    final busiest = [for (final (h, v) in hours.indexed) if (v > 0) (h, v)]..sort((a, b) => b.$2.compareTo(a.$2));
    return Semantics(
      label: busiest.isEmpty
          ? l10n.socialProfileNoReading
          : busiest.take(3).map((e) => '${e.$1.toString().padLeft(2, '0')}:00, ${LeagueFormat.chapters(l10n, e.$2)}').join('; '),
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 52,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var hour = 0; hour < 24; hour++) ...[
              if (hour > 0) const SizedBox(width: 2),
              Expanded(
                child: Builder(builder: (context) {
                  final value = hour < hours.length ? hours[hour] : 0;
                  final fraction = value / top;
                  return Container(
                    height: 8 + 44 * fraction,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: value > 0 ? heat(fraction) : palette.secondaryText.withValues(alpha: 0.12),
                    ),
                  );
                }),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 6),
        Row(children: [
          for (final hour in const [0, 6, 12, 18])
            Expanded(child: Text(hour.toString().padLeft(2, '0'), style: IosType.caption2.tabular.copyWith(color: palette.secondaryText))),
          Text('24', style: IosType.caption2.tabular.copyWith(color: palette.secondaryText)),
        ]),
        const SizedBox(height: 6),
        Text(
          peak == null ? l10n.socialProfileNoReading : l10n.socialProfilePeakAt(peak.toString().padLeft(2, '0')),
          style: IosType.subheadline.bold.copyWith(color: palette.onSurface),
        ),
      ]),
    );
  }
}

/// Lifetime XP day by day, with dashed lines at the level thresholds it crossed.
class XPOverTime extends StatelessWidget {
  const XPOverTime({super.key, required this.points});
  final List<XPPoint> points;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    if (points.length < 2) {
      return Text(l10n.socialProfileXPCurveEmpty, style: IosType.subheadline.copyWith(color: palette.secondaryText));
    }
    final top = points.last.xp;
    final level = ArenaLevel.levelForXP(top);
    final levels = [for (var l = 1; l <= math.max(level + 1, 1); l++) ArenaLevel.threshold(l)];
    final shown = levels.length > 4 ? levels.sublist(levels.length - 4) : levels;
    final labels = [for (final t in shown) l10n.socialProfileLevelShort(ArenaLevel.levelForXP(t))];
    final maxY = math.max(top.toDouble(), (shown.isEmpty ? 100 : shown.last).toDouble()) * 1.08;
    return Semantics(
      label: l10n.socialProfileXPCurveLabel(top),
      excludeSemantics: true,
      child: SizedBox(
        height: 170,
        child: CustomPaint(
          size: Size.infinite,
          painter: XPCurvePainter(points: points, thresholds: shown, labels: labels, maxY: maxY, line: palette.secondaryText, text: palette.secondaryText),
        ),
      ),
    );
  }
}

class XPCurvePainter extends CustomPainter {
  XPCurvePainter({required this.points, required this.thresholds, required this.labels, required this.maxY, required this.line, required this.text});
  final List<XPPoint> points;
  final List<int> thresholds;
  final List<String> labels;
  final double maxY;
  final Color line;
  final Color text;

  @override
  void paint(Canvas canvas, Size size) {
    final first = points.first.day.millisecondsSinceEpoch.toDouble();
    final span = math.max(points.last.day.millisecondsSinceEpoch - first, 1);
    Offset at(XPPoint p) => Offset(
          (p.day.millisecondsSinceEpoch - first) / span * size.width,
          size.height - p.xp / maxY * size.height,
        );
    // Dashed level lines and their labels.
    final dash = Paint()
      ..color = line.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (final (i, t) in thresholds.indexed) {
      final y = size.height - t / maxY * size.height;
      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), dash);
      }
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: text)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height - 1));
    }
    // A smooth curve that never overshoots: control points level with their ends.
    final offsets = [for (final p in points) at(p)];
    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      final a = offsets[i - 1];
      final b = offsets[i];
      final mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final area = Path.from(path)
      ..lineTo(offsets.last.dx, size.height)
      ..lineTo(offsets.first.dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_violet.withValues(alpha: 0.35), _violet.withValues(alpha: 0.02)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = _violet
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(XPCurvePainter old) => old.points != points || old.maxY != maxY || old.line != line;
}

const _genreColors = [
  Color(0xFF8B5CF6),
  Color(0xFFFF6B6B),
  Color(0xFF34D399),
  Color(0xFFF5C542),
  Color(0xFF6AA8FF),
  Color(0xFFFF9F0A),
  Color(0xFF8E8E93),
];

/// Genres as a donut with the top share in the middle, and bars for the top six.
class GenreBreakdown extends StatelessWidget {
  const GenreBreakdown({super.key, required this.genres});
  final List<GenreCount> genres;

  /// The top six, the rest as "Other".
  List<GenreCount> _slices(L10n l10n) {
    final top = genres.take(6).toList();
    final rest = genres.skip(6).fold(0, (s, g) => s + g.chapters);
    if (rest > 0) top.add(GenreCount(l10n.socialProfileOtherGenres, rest));
    return top;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    if (genres.isEmpty) return Text(l10n.socialProfileNoGenres, style: IosType.subheadline.copyWith(color: palette.secondaryText));
    final slices = _slices(l10n);
    final total = math.max(genres.fold(0, (s, g) => s + g.chapters), 1);
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 300;
      final donut = SizedBox(
        width: wide ? 130 : 150,
        height: wide ? 130 : 150,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(size: Size.infinite, painter: DonutPainter(slices.map((g) => g.chapters.toDouble()).toList())),
          SizedBox(
            width: 70,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${slices.first.chapters * 100 ~/ total}%', style: IosType.title3.copyWith(fontWeight: FontWeight.w900, color: palette.onSurface)),
              Text(slices.first.genre, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption2.semibold.copyWith(color: palette.onSurface)),
            ]),
          ),
        ]),
      );
      final bars = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, s) in slices.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
            child: Semantics(
              label: '${s.genre}: ${LeagueFormat.chapters(l10n, s.chapters)}',
              excludeSemantics: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(s.genre, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.semibold.copyWith(color: palette.onSurface))),
                  Text('${s.chapters}', style: IosType.caption.tabular.copyWith(color: palette.secondaryText)),
                ]),
                const SizedBox(height: 2),
                LayoutBuilder(
                  builder: (context, c) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: 5,
                      width: math.max(4, c.maxWidth * s.chapters / total),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: _genreColors[math.min(i, _genreColors.length - 1)]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
      ]);
      return wide
          ? Row(children: [donut, const SizedBox(width: 16), Expanded(child: bars)])
          : Column(children: [donut, const SizedBox(height: 14), bars]);
    });
  }
}

class DonutPainter extends CustomPainter {
  DonutPainter(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold(0.0, (a, b) => a + b);
    if (total <= 0) return;
    final side = math.min(size.width, size.height);
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side);
    // Ratio 0.62 inner radius: a ring of 0.19 of the diameter, stroked at its middle.
    final stroke = side * 0.19;
    final ring = rect.deflate(stroke / 2);
    const gap = 1.5 * math.pi / 180;
    var start = -math.pi / 2;
    for (final (i, v) in values.indexed) {
      final sweep = v / total * 2 * math.pi;
      final drawn = math.max(sweep - gap, 0.001);
      canvas.drawArc(
        ring,
        start + gap / 2,
        drawn,
        false,
        Paint()
          ..color = _genreColors[math.min(i, _genreColors.length - 1)]
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(DonutPainter old) => old.values != values;
}

/// The most read series, as covers.
class TopSeriesCovers extends StatelessWidget {
  const TopSeriesCovers({super.key, required this.series, this.base});
  final List<TopSeries> series;
  final String? base;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, item) in series.indexed)
          Padding(
            padding: EdgeInsets.only(left: i == 0 ? 0 : 10),
            child: Semantics(
              label: '${item.title}, ${LeagueFormat.chapters(context.l10n, item.chapters)}',
              excludeSemantics: true,
              child: SizedBox(
                width: 76,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Stack(children: [
                    ArenaCover(title: item.title, url: item.cover, width: 76, base: base),
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: const Color(0x99000000)),
                        child: Text('${item.chapters}', style: IosType.caption2.bold.tabular.copyWith(color: const Color(0xFFFFFFFF))),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(fontWeight: FontWeight.w500, color: palette.onSurface)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

/// This season's tier so far, then each finished season's final tier and place.
class SeasonHistory extends StatelessWidget {
  const SeasonHistory({super.key, required this.arena, required this.player});
  final ArenaSnapshot arena;
  final ArenaPlayer player;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final past = arena.pastSeasonsOf(player.id);
    Widget season(String name, ArenaTier tier, String detail) => Semantics(
          label: '$name: ${tier.label(l10n)}, $detail',
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 76),
            child: Column(children: [
              TierBadge(tier: tier, size: 44),
              const SizedBox(height: 4),
              Text(name, style: IosType.caption.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface)),
              Text(tier.label(l10n), style: IosType.caption2.bold.copyWith(color: ArenaColors.tier(tier))),
              Text(detail, style: IosType.caption2.tabular.copyWith(color: palette.secondaryText)),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          season(arena.season.shortName(l10n), player.tier, l10n.socialProfileSeasonNow(player.seasonXP)),
          for (final item in past) ...[
            const SizedBox(width: 14),
            season(item.season.shortName(l10n), item.tier, l10n.socialProfileSeasonPlace(item.place, item.xp)),
          ],
        ]),
      ),
      if (past.isEmpty) Text(l10n.socialProfileSeasonsEmpty, style: IosType.caption.copyWith(color: palette.secondaryText)),
    ]);
  }
}

/// Challenge trophies, most recent first.
class TrophyList extends StatelessWidget {
  const TrophyList({super.key, required this.trophies});
  final List<Challenge> trophies;

  static String _date(DateTime d) => '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (trophies.isEmpty) {
      return Text(context.l10n.socialProfileTrophiesEmpty, style: IosType.subheadline.copyWith(color: palette.secondaryText));
    }
    return Column(children: [
      for (final c in trophies)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            const Text('🏆', style: TextStyle(fontSize: 20)),
            const SizedBox(width: 10),
            Text(c.emoji, style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.title, style: IosType.subheadline.bold.copyWith(color: palette.onSurface)),
                Text(_date(c.endsAt.toLocal()), style: IosType.caption.copyWith(color: palette.secondaryText)),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

/// Days won, lost and tied against each other player.
class RivalRecords extends StatelessWidget {
  const RivalRecords({super.key, required this.arena, required this.player});
  final ArenaSnapshot arena;
  final ArenaPlayer player;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final item in arena.records(player.id)) ...[
        Builder(builder: (context) {
          final rival = arena.player(item.rival);
          final record = item.record;
          final played = math.max(record.won + record.lost + record.tied, 1);
          final name = rival?.name ?? '?';
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              label: l10n.socialProfileRecordSpoken(name, record.won, record.lost, record.tied),
              excludeSemantics: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  FriendsAvatar(name: name, url: rival?.avatarUrl, size: 28, color: ArenaColors.player(arena, item.rival, palette)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.rival == arena.me ? l10n.socialProfileVsYou : l10n.socialProfileVsPlayer(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.subheadline.bold.copyWith(color: palette.onSurface),
                    ),
                  ),
                  Text('${record.won}–${record.lost}–${record.tied}',
                      style: IosType.headline.copyWith(fontWeight: FontWeight.w900, color: palette.onSurface).tabular),
                ]),
                const SizedBox(height: 6),
                LayoutBuilder(
                  builder: (context, c) => Row(children: [
                    _bar(c.maxWidth * record.won / played, const Color(0xFF34D399)),
                    const SizedBox(width: 2),
                    _bar(c.maxWidth * record.tied / played, palette.secondaryText.withValues(alpha: 0.4)),
                    const SizedBox(width: 2),
                    _bar(c.maxWidth * record.lost / played, const Color(0xFFFF6B6B)),
                  ]),
                ),
              ]),
            ),
          );
        }),
      ],
      Text(l10n.socialProfileRecordsNote, style: IosType.caption2.copyWith(color: palette.secondaryText)),
    ]);
  }

  Widget _bar(double width, Color color) =>
      Container(height: 6, width: math.max(width - 2, 0), decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: color));
}

/// The Arena's building blocks: player colours, avatars, tier badges, the dark panels, the face-off and the
/// tug of war, the celebration banner (iOS `FriendsComponents.swift`, `ArenaVisuals.swift`, `ArenaFaceOff.swift`,
/// `ArenaLibraryCard.swift`).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../core/arena_memory.dart';
import '../core/arena_rules.dart';
import '../core/arena_snapshot.dart';
import '../core/league_math.dart';
import '../core/profile_data.dart';
import '../state/friends_store.dart';

/// The dark base every Arena panel sits on.
const arenaNight = Color(0xFF14112A);

/// The tab a social page was opened in (`/library` or `/settings`), so its pages stay on that tab's stack.
String socialBase(BuildContext context) {
  try {
    final path = GoRouterState.of(context).uri.path;
    return path.startsWith('/settings') ? '/settings' : '/library';
  } catch (_) {
    return '/library';
  }
}

abstract final class ArenaColors {
  /// The first rival is coral (#FF6B6B) on every app; more players get the next colours.
  static const rivals = [
    Color(0xFFFF6B6B),
    Color(0xFF30B0C7),
    Color(0xFFAF52DE),
    Color(0xFF34C759),
    Color(0xFF5856D6),
    Color(0xFFFF2D55),
    Color(0xFFA2845E),
  ];

  static const orange = Color(0xFFFF9500);
  static const xp = Color(0xFF000000 | ArenaXP.colorHex);
  static const quest = Color(0xFF34D399);
  static const gold = Color(0xFFF5C542);
  static const lead = Color(0xFFFF7A3D);

  static Color of(String id, {required String me, required Iterable<String> members, required Palette palette}) {
    if (id == me) return palette.primary;
    final others = members.where((m) => m != me).toList()..sort();
    final index = others.indexOf(id);
    return rivals[(index < 0 ? others.length : index) % rivals.length];
  }

  /// Readable on the dark panels: the colour, or lightened towards white.
  static Color vivid(Color color) => contrastRatio(color, arenaNight) >= 4 ? color : Color.lerp(color, const Color(0xFFFFFFFF), 0.45)!;

  static Color player(ArenaSnapshot arena, String id, Palette palette) =>
      vivid(of(id, me: arena.me, members: arena.players.keys, palette: palette));

  static Color tier(ArenaTier tier) => Color(0xFF000000 | tier.hex);
}

/// A round picture with the name's initial while it loads (or without one).
class FriendsAvatar extends StatelessWidget {
  const FriendsAvatar({super.key, required this.name, this.url, this.size = 40, required this.color, this.ring});

  final String name;
  final String? url;
  final double size;
  final Color color;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final initial = Text(
      name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase(),
      style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w700, color: const Color(0xFFFFFFFF)),
    );
    final link = url;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.95), color.withValues(alpha: 0.6)],
        ),
        border: ring == null ? null : Border.all(color: ring!, width: math.max(2, size / 18)),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: link == null || link.isEmpty
          ? initial
          : Image.network(link, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => initial),
    );
  }
}

/// A season tier's hexagon badge.
class TierBadge extends StatelessWidget {
  const TierBadge({super.key, required this.tier, this.size = 40});
  final ArenaTier tier;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = ArenaColors.tier(tier);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _HexagonPainter(color),
        child: Center(
          child: Text(
            tier.label(context.l10n).characters.first,
            style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w900, color: const Color(0xFFFFFFFF)),
          ),
        ),
      ),
    );
  }
}

class _HexagonPainter extends CustomPainter {
  _HexagonPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2;
    final c = size.center(Offset.zero);
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 3 * i;
      final p = c + Offset(r * math.cos(a), r * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, const Color(0xFFFFFFFF), 0.35)!, color, Color.lerp(color, const Color(0xFF000000), 0.35)!],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, r / 14)
      ..color = const Color(0x66FFFFFF));
  }

  @override
  bool shouldRepaint(_HexagonPainter old) => old.color != color;
}

/// "#2 TODAY", gold for first.
class PlacePill extends StatelessWidget {
  const PlacePill({super.key, required this.place});
  final int place;

  @override
  Widget build(BuildContext context) {
    final first = place == 1;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: first ? null : const Color(0x26FFFFFF),
        gradient: first ? const LinearGradient(colors: [Color(0xFFFFE08A), ArenaColors.gold, Color(0xFFD99A1E)]) : null,
      ),
      child: Text(
        context.l10n.socialPlaceToday(place),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: first ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}

/// A rounded progress bar.
class XPBar extends StatelessWidget {
  const XPBar({super.key, required this.progress, required this.colors, this.height = 8});
  final double progress;
  final List<Color> colors;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: Stack(children: [
            const Positioned.fill(child: ColoredBox(color: Color(0x26FFFFFF))),
            FractionallySizedBox(
              widthFactor: progress.clamp(0, 1).toDouble(),
              child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: colors))),
            ),
          ]),
        ),
      );
}

/// The dark panel behind the game sections: two players' colours meeting.
class ArenaPanel extends StatelessWidget {
  const ArenaPanel({super.key, required this.child, this.left, this.right, this.radius = 24, this.padding = const EdgeInsets.all(18)});

  final Widget child;
  final Color? left;
  final Color? right;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final base = Color.lerp(arenaNight, context.palette.primary, 0.1)!;
    final l = left ?? base;
    final r = right ?? base;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(l, base, 0.6)!, base, Color.lerp(r, base, 0.6)!],
        ),
        border: Border.all(color: const Color(0x1AFFFFFF)),
      ),
      child: DefaultTextStyle.merge(style: const TextStyle(color: Color(0xFFFFFFFF)), child: child),
    );
  }
}

/// A plain grouped card for the non-game sections.
class ArenaCard extends StatelessWidget {
  const ArenaCard({super.key, required this.child, this.padding = const EdgeInsets.all(Spacing.l)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: context.palette.card(dark: context.isDark),
          borderRadius: BorderRadius.circular(Radii.card),
        ),
        child: child,
      );
}

/// A bold section title for the Arena's game sections.
class ArenaSectionTitle extends StatelessWidget {
  const ArenaSectionTitle(this.title, {super.key, required this.icon, this.trailing});
  final String title;
  final IconData icon;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(children: [
        Icon(icon, size: 15, color: palette.readableAccent(palette.background)),
        const SizedBox(width: 7),
        Expanded(
          child: Text(title.toUpperCase(),
              style: IosType.subheadline.copyWith(fontWeight: FontWeight.w900, letterSpacing: 1, color: palette.onSurface)),
        ),
        if (trailing != null) Text(trailing!, style: IosType.caption.semibold.copyWith(color: palette.secondaryText)),
      ]),
    );
  }
}

/// A countdown that ticks every minute: "2d 4h", "3h 12m".
class CountdownText extends StatefulWidget {
  const CountdownText({super.key, required this.target, this.style});
  final DateTime target;
  final TextStyle? style;

  @override
  State<CountdownText> createState() => _CountdownTextState();
}

class _CountdownTextState extends State<CountdownText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Text(ArenaChallenges.countdown(context.l10n, widget.target.difference(DateTime.now())), style: widget.style);
}

/// You and your rival, avatars facing each other across a "VS".
class ArenaFaceOff extends StatelessWidget {
  const ArenaFaceOff({super.key, required this.arena, this.avatarSize = 58, this.compact = false, this.onPlayer});

  final ArenaSnapshot arena;
  final double avatarSize;
  final bool compact;
  final void Function(String id)? onPlayer;

  @override
  Widget build(BuildContext context) {
    final mine = arena.mine;
    final rival = arena.rival;
    final versus = Text(context.l10n.socialVersus,
        style: TextStyle(fontSize: compact ? 14 : 20, fontWeight: FontWeight.w900, color: ArenaColors.orange, letterSpacing: 1));
    if (compact) {
      return Row(children: [
        if (mine != null) Expanded(child: _row(context, mine, isMe: true)),
        SizedBox(width: avatarSize * 0.8, child: Center(child: versus)),
        Expanded(
          child: rival != null
              ? _row(context, rival, isMe: false)
              : Align(
                  alignment: Alignment.centerRight,
                  child: Text(context.l10n.socialRivalWaiting,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
                ),
        ),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (mine != null) Expanded(child: _tappable(mine.id, _column(context, mine, isMe: true))),
      Padding(padding: EdgeInsets.only(top: avatarSize * 0.32), child: versus),
      Expanded(
        child: rival != null
            ? _tappable(rival.id, _column(context, rival, isMe: false))
            : Column(children: [
                Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x55FFFFFF), width: 2)),
                  child: const Icon(CupertinoIcons.person_add, color: Color(0x99FFFFFF)),
                ),
                const SizedBox(height: 6),
                Text(context.l10n.socialWaitingForRival,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
              ]),
      ),
    ]);
  }

  Widget _tappable(String id, Widget child) =>
      onPlayer == null ? child : GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onPlayer!(id), child: child);

  Widget _avatar(BuildContext context, ArenaPlayer player) {
    final leads = arena.rivalry?.leader == player.id;
    final color = ArenaColors.player(arena, player.id, context.palette);
    return Stack(clipBehavior: Clip.none, children: [
      Container(
        decoration: leads ? BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: color, blurRadius: 14)]) : null,
        child: FriendsAvatar(name: player.name, url: player.avatarUrl, size: avatarSize, color: color, ring: leads ? color : null),
      ),
      if (leads) Positioned(top: -avatarSize * 0.22, left: 0, right: 0, child: Center(child: Text('👑', style: TextStyle(fontSize: avatarSize * 0.3)))),
      Positioned(right: -2, bottom: -2, child: TierBadge(tier: player.tier, size: avatarSize * 0.32)),
    ]);
  }

  Widget _row(BuildContext context, ArenaPlayer player, {required bool isMe}) {
    final text = Column(crossAxisAlignment: isMe ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
      Text(isMe ? context.l10n.socialYou : player.name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.bold.copyWith(color: const Color(0xFFFFFFFF))),
      Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text('${player.today.chapters}',
            style: TextStyle(fontSize: avatarSize * 0.5, fontWeight: FontWeight.w900, color: const Color(0xFFFFFFFF))),
        const SizedBox(width: 3),
        Text(context.l10n.socialTodayUnit, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
      ]),
    ]);
    final avatar = _avatar(context, player);
    return Row(
      mainAxisAlignment: isMe ? MainAxisAlignment.start : MainAxisAlignment.end,
      children: isMe
          ? [avatar, const SizedBox(width: 8), Flexible(child: text)]
          : [Flexible(child: text), const SizedBox(width: 8), avatar],
    );
  }

  Widget _column(BuildContext context, ArenaPlayer player, {required bool isMe}) => Column(children: [
        _avatar(context, player),
        const SizedBox(height: 8),
        Text(isMe ? context.l10n.socialYou : player.name,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: const Color(0xFFFFFFFF))),
        Text(context.l10n.socialLevelShortTier(player.level.level, player.tier.label(context.l10n)),
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xB3FFFFFF))),
        const SizedBox(height: 4),
        Text('${player.today.chapters}',
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Color(0xFFFFFFFF))),
        Text(LeagueFormat.duration(context.l10n, player.today.seconds),
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
      ]);
}

/// Today's split between you and your rival, with the headline under it.
class ArenaTugOfWar extends StatelessWidget {
  const ArenaTugOfWar({super.key, required this.arena, this.height = 16, this.compactHeadline = false});
  final ArenaSnapshot arena;
  final double height;
  final bool compactHeadline;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final left = ArenaColors.player(arena, arena.me, palette);
    final rivalry = arena.rivalry;
    final right = rivalry == null ? ArenaColors.orange : ArenaColors.player(arena, rivalry.rival, palette);
    final share = rivalry?.share ?? 0.5;
    return Column(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: SizedBox(
          height: height,
          child: Row(children: [
            Expanded(flex: math.max(1, (share * 1000).round()), child: ColoredBox(color: left)),
            Container(width: 2, color: const Color(0xFFFFFFFF)),
            Expanded(flex: math.max(1, ((1 - share) * 1000).round()), child: ColoredBox(color: right)),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      Text(arena.tugHeadline(context.l10n),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: compactHeadline ? 12 : 14, fontWeight: FontWeight.w800, color: const Color(0xFFFFFFFF))),
    ]);
  }
}

/// Today's three quests as small pills.
class QuestPillRow extends StatelessWidget {
  const QuestPillRow({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (i, q) in arena.quests.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: q.done ? ArenaColors.quest.withValues(alpha: 0.3) : const Color(0x1AFFFFFF),
                border: Border.all(color: q.done ? ArenaColors.quest : const Color(0x1AFFFFFF)),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(q.done ? '✓' : q.quest.emoji, style: const TextStyle(fontSize: 11, color: Color(0xFFFFFFFF))),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(q.done ? q.quest.shortTitle(context.l10n) : q.label(context.l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFFFFFFF))),
                ),
              ]),
            ),
          ),
        ],
      ]);
}

/// The running challenge in one line: emoji, title, who leads and time left.
class ArenaChallengeChip extends StatelessWidget {
  const ArenaChallengeChip({super.key, required this.arena, required this.standing});
  final ArenaSnapshot arena;
  final ChallengeStanding standing;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x14FFFFFF)),
        child: Row(children: [
          Text(standing.challenge.emoji, style: const TextStyle(fontSize: 14)),
          const SizedBox(width: 6),
          Expanded(
            child: Text('${standing.challenge.title} · ${arena.leaderText(context.l10n, standing)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFFFFFFF))),
          ),
          const Icon(CupertinoIcons.hourglass, size: 11, color: Color(0xB3FFFFFF)),
          const SizedBox(width: 3),
          CountdownText(
              target: standing.challenge.endsAt,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xB3FFFFFF))),
        ]),
      );
}

/// The first waiting celebration as a banner; it leaves after 3.5 s, on a tap or a swipe.
class ArenaCelebrationOverlay extends ConsumerStatefulWidget {
  const ArenaCelebrationOverlay({super.key, this.fullScreen = true});
  final bool fullScreen;

  static const visibleFor = Duration(milliseconds: 3500);

  @override
  ConsumerState<ArenaCelebrationOverlay> createState() => _ArenaCelebrationOverlayState();
}

class _ArenaCelebrationOverlayState extends ConsumerState<ArenaCelebrationOverlay> {
  Timer? _timer;
  int? _shown;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Color _accent(ArenaCelebration c) => switch (c.kind) {
        TierUp(:final tier) => ArenaColors.tier(tier),
        LevelUp() => ArenaColors.xp,
        QuestDone() || PerfectDay() => ArenaColors.quest,
        ChallengeWon() => ArenaColors.gold,
        TookLead() => ArenaColors.lead,
      };

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(friendsStoreProvider.select((s) => s.celebrations.firstOrNull));
    final store = ref.read(friendsStoreProvider.notifier);
    if (current != null && current.id != _shown) {
      _shown = current.id;
      _timer?.cancel();
      _timer = Timer(ArenaCelebrationOverlay.visibleFor, () => store.dismissCelebration(current));
    }
    return IgnorePointer(
      ignoring: current == null,
      child: Align(
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          transitionBuilder: (child, animation) => SlideTransition(
            position: Tween(begin: const Offset(0, -0.6), end: Offset.zero).animate(animation),
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: current == null
              ? const SizedBox.shrink()
              : GestureDetector(
                  key: ValueKey(current.id),
                  onTap: () => store.dismissCelebration(current),
                  onVerticalDragEnd: (_) => store.dismissCelebration(current),
                  child: Padding(
                    padding: EdgeInsets.only(top: widget.fullScreen ? 8 : 10),
                    child: _banner(current),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _banner(ArenaCelebration c) {
    final accent = _accent(c);
    return Semantics(
      liveRegion: true,
      label: '${c.title(context.l10n)} ${c.message(context.l10n)}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          gradient: LinearGradient(colors: [
            Color.lerp(accent, const Color(0xFF000000), 0.15)!,
            Color.lerp(accent, const Color(0xFF000000), 0.55)!,
          ]),
          border: Border.all(color: const Color(0x66FFFFFF)),
          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.7), blurRadius: 14)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(c.emoji, style: const TextStyle(fontSize: 28)),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(c.title(context.l10n), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFFFFFFFF))),
            Text(c.message(context.l10n), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xD9FFFFFF))),
          ]),
        ]),
      ),
    );
  }
}

/// A cover from the shared thumbnails, else the original URL, else initials on a gradient (iOS `ArenaCover`).
class ArenaCover extends StatelessWidget {
  const ArenaCover({super.key, required this.title, this.url, this.width = 40, this.base});
  final String title;
  final String? url;
  final double width;
  final String? base;

  @override
  Widget build(BuildContext context) {
    final candidates = FriendsCoverPath.candidates(coverUrl: url, base: base);
    final hue = FriendsCoverPath.hue(title) * 360;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [HSVColor.fromAHSV(1, hue, 0.55, 0.85).toColor(), HSVColor.fromAHSV(1, (hue + 40) % 360, 0.65, 0.55).toColor()],
        ),
      ),
      child: Center(
        child: Text(FriendsCoverPath.initials(title),
            style: TextStyle(fontSize: width * 0.32, fontWeight: FontWeight.w800, color: const Color(0xFFFFFFFF))),
      ),
    );
    Widget image(int index) => index >= candidates.length
        ? placeholder
        : Image.network(candidates[index], fit: BoxFit.cover, errorBuilder: (_, _, _) => image(index + 1));
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.cover * width / 60),
      child: SizedBox(width: width, height: width * 1.5, child: image(0)),
    );
  }
}

/// A pulsing "LIVE" capsule (iOS `LiveBadge`); still with Reduce Motion.
class LiveBadge extends StatefulWidget {
  const LiveBadge({super.key});

  @override
  State<LiveBadge> createState() => _LiveBadgeState();
}

class _LiveBadgeState extends State<LiveBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.socialLive,
        excludeSemantics: true,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) {
            final on = Curves.easeInOut.transform(_pulse.value);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: const LinearGradient(colors: [Color(0xFFFF3B5C), Color(0xFFFF7A3D)]),
                boxShadow: [BoxShadow(color: const Color(0xFFFF3B5C).withValues(alpha: 0.35 + 0.5 * on), blurRadius: 3 + 4 * on)],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Opacity(
                  opacity: 0.55 + 0.45 * on,
                  child: Container(width: 6 * (0.8 + 0.55 * on), height: 6 * (0.8 + 0.55 * on), decoration: const BoxDecoration(color: Color(0xFFFFFFFF), shape: BoxShape.circle)),
                ),
                const SizedBox(width: 4),
                const Text('LIVE',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.8, color: Color(0xFFFFFFFF), decoration: TextDecoration.none)),
              ]),
            );
          },
        ),
      );
}

/// A number whose digits roll to the new value when it changes (iOS `rollingNumber`); plain with Reduce Motion.
class RollingNumber extends StatelessWidget {
  const RollingNumber({super.key, required this.value, this.style, this.format});
  final double value;
  final TextStyle? style;
  final String Function(int)? format;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    String show(double v) => format?.call(v.round()) ?? v.round().toString();
    final base = (style ?? const TextStyle()).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    if (reduce) return Text(show(value), style: base);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(show(v), style: base),
    );
  }
}

/// A light band sweeping across [child] now and then (iOS `shimmer`); nothing with Reduce Motion or when inactive.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child, this.active = true, this.duration = const Duration(milliseconds: 2400), this.band = const Color(0x8CFFFFFF)});
  final Widget child;
  final bool active;
  final Duration duration;
  final Color band;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(vsync: this, duration: widget.duration);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = widget.active && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (on && !_sweep.isAnimating) {
      _sweep.repeat();
    } else if (!on) {
      _sweep.stop();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) return widget.child;
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _sweep,
            builder: (context, _) => FractionallySizedBox(
              alignment: Alignment(-1.5 + 4 * _sweep.value, 0),
              widthFactor: 0.4,
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(colors: [widget.band.withValues(alpha: 0), widget.band, widget.band.withValues(alpha: 0)])),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

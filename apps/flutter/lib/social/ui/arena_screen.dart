/// The Reading Arena: your season and level, today's duel, challenges, quests, the period boards, head to head,
/// titles, the trophy cabinet, achievements, genres, top series and the activity feed (iOS `ArenaView.swift` and
/// its sections).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/states.dart';
import '../../data/settings/settings_providers.dart';
import '../../features/notifications/notification_providers.dart';
import '../../l10n/l10n.dart';
import '../core/arena_rules.dart';
import '../core/arena_snapshot.dart';
import '../core/friends_models.dart';
import '../core/league_math.dart';
import '../state/card_store.dart';
import '../state/friends_store.dart';
import '../state/social_providers.dart';
import '../state/social_stores.dart';
import 'arena_feed.dart';
import 'arena_widgets.dart';
import 'cards_ui.dart';
import 'player_profile.dart';
import 'recaps_ui.dart';
import 'suggestions_ui.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_alert.dart';

class ArenaScreen extends ConsumerStatefulWidget {
  const ArenaScreen({super.key});

  @override
  ConsumerState<ArenaScreen> createState() => _ArenaScreenState();
}

class _ArenaScreenState extends ConsumerState<ArenaScreen> {
  late final FriendsStore _store;

  @override
  void initState() {
    super.initState();
    final store = _store = ref.read(friendsStoreProvider.notifier)..arenaOnScreen = true;
    Future.microtask(() async {
      // Arena alerts are local notifications: ask once, in context.
      final settings = ref.read(settingsStoreProvider).value;
      final alerts = (settings?.get(SocialKeys.alertsOvertake) ?? true) || (settings?.get(SocialKeys.alertsSocial) ?? true);
      if (alerts) unawaited(ref.read(notificationBackendProvider).requestPermission());
      await store.start();
      if (!ref.read(friendsStoreProvider).isPlaying) return;
      await store.loadArena();
      await ref.read(suggestionsProvider.notifier).load();
      await ref.read(cardStoreProvider.notifier).load();
      await store.syncReads();
    });
  }

  @override
  void dispose() {
    _store.arenaOnScreen = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(friendsStoreProvider);
    final profile = state.profile;
    return InlineTitlePage(
      title: context.l10n.socialArenaTitle,
      trailing: state.phase is FriendsReadyPhase && profile != null
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              const SuggestionsToolbarButton(),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: () => showPlayerProfile(context, profile.id),
                child: Semantics(
                  label: context.l10n.socialProfile,
                  button: true,
                  child: Stack(clipBehavior: Clip.none, children: [
                    FriendsAvatar(name: profile.displayName, url: profile.avatarUrl, size: 30, color: context.palette.primary),
                    if (state.arena?.mine case final ArenaPlayer mine)
                      Positioned(right: -3, bottom: -3, child: TierBadge(tier: mine.tier, size: 14)),
                  ]),
                ),
              ),
            ])
          : null,
      child: Stack(children: [
        Positioned.fill(child: _content(state)),
        const Positioned.fill(child: ArenaCelebrationOverlay()),
      ]),
    );
  }

  Widget _content(FriendsState state) {
    final store = ref.read(friendsStoreProvider.notifier);
    switch (state.phase) {
      case FriendsNotConfiguredPhase():
        return EmptyStateView(
          icon: CupertinoIcons.rosette,
          title: context.l10n.socialNotConfiguredTitle,
          message: '${context.l10n.socialNotConfiguredMessage} ${context.l10n.socialNotConfiguredHint}',
        );
      case FriendsLoadingPhase():
        return const LoadingView();
      case FriendsNeedsRegistration():
        return const LeagueRegisterView();
      case FriendsFailedPhase(:final message):
        return EmptyStateView(
          icon: CupertinoIcons.wifi_exclamationmark,
          title: context.l10n.socialCantReach,
          message: message,
          actions: [BorderedButton(label: context.l10n.socialTryAgain, onPressed: store.retry)],
        );
      case FriendsReadyPhase():
        final arena = state.arena;
        if (arena == null) {
          final error = state.errorMessage;
          return error == null
              ? const LoadingView()
              : ErrorStateView(message: error, onRetry: () => store.loadArena(force: true));
        }
        return _page(arena, state);
    }
  }

  Widget _page(ArenaSnapshot arena, FriendsState state) {
    final snapshot = state.snapshot;
    final store = ref.read(friendsStoreProvider.notifier);
    final accepted = ref.watch(suggestionsProvider.select((s) => s.all));
    final sections = <Widget>[
      ArenaHeroHeader(arena: arena),
      ArenaDuelPanel(arena: arena),
      ArenaTodayCard(arena: arena),
      if (arena.freshRecap case final WeekRecap recap) ArenaRecapCard(arena: arena, recap: recap),
      ArenaChallengesSection(arena: arena),
      if (arena.races.isNotEmpty) ArenaRacesSection(arena: arena),
      ArenaQuestsCard(arena: arena),
      const ArenaCardsSection(),
      _boards(state),
      GenreWarsCard(arena: arena),
      if (snapshot != null) ...[
        HeadToHeadCard(arena: arena, snapshot: snapshot),
        LeagueTitlesCard(arena: arena, snapshot: snapshot),
        ArenaCabinetCard(arena: arena, snapshot: snapshot),
      ],
      ArenaAchievementsCard(
        achievements: arena.achievementsWithTasteMaker(ref.read(suggestionsProvider.notifier).accepted(arena.me)),
        key: ValueKey(accepted.length),
      ),
      if (snapshot != null) ...[
        TopSeriesCard(arena: arena, snapshot: snapshot),
        LeagueFeedCard(arena: arena, snapshot: snapshot),
      ],
      const ArenaSuggestionsCard(),
      Center(
        child: Text(
          '${context.l10n.socialDaysEnd(arena.league.timezone)} ${context.l10n.socialUpdatedAt(_time(arena.now))}',
          style: IosType.caption2.copyWith(color: context.palette.secondaryText),
          textAlign: TextAlign.center,
        ),
      ),
    ];
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: () async {
          await store.refresh();
          await ref.read(cardStoreProvider.notifier).load(force: true);
          await ref.read(suggestionsProvider.notifier).load(force: true);
        }),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.xl),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, s) in sections.indexed) ...[if (i > 0) const SizedBox(height: 20), s],
                ]),
              ),
            ),
          ),
        ),
        const SliverBottomInset(),
      ],
    );
  }

  static String _time(DateTime date) {
    final local = date.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Widget _boards(FriendsState state) {
    final snapshot = state.snapshot;
    final store = ref.read(friendsStoreProvider.notifier);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialLeaderboards, icon: CupertinoIcons.list_number),
      const SizedBox(height: 12),
      CupertinoSlidingSegmentedControl<LeaguePeriod>(
        groupValue: state.period,
        children: {for (final p in LeaguePeriod.values) p: Text(p.title(context.l10n))},
        onValueChanged: (p) {
          if (p != null) store.setPeriod(p);
        },
      ),
      if (snapshot != null) ...[
        const SizedBox(height: 12),
        LeagueBoardList(arena: state.arena!, snapshot: snapshot),
      ],
    ]);
  }
}

extension on ArenaSnapshot {
  /// The achievements with Taste Maker's count from the suggestions (accepted by friends).
  List<AchievementProgress> achievementsWithTasteMaker(int accepted) => [
        for (final a in achievements)
          a.achievement == ArenaAchievement.tasteMaker ? AchievementProgress(a.achievement, accepted) : a,
      ];
}

// MARK: Registration

class LeagueRegisterView extends ConsumerStatefulWidget {
  const LeagueRegisterView({super.key});

  @override
  ConsumerState<LeagueRegisterView> createState() => _LeagueRegisterViewState();
}

class _LeagueRegisterViewState extends ConsumerState<LeagueRegisterView> {
  final _name = TextEditingController();
  bool _working = false;
  Uint8List? _avatar;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_working || FriendsProfile.validName(_name.text) == null) return;
    setState(() => _working = true);
    final ok = await ref.read(friendsStoreProvider.notifier).register(_name.text, avatarJpeg: _avatar);
    if (!mounted) return;
    setState(() => _working = false);
    if (!ok) {
      final message = ref.read(friendsStoreProvider).errorMessage;
      if (message != null) await showArenaAlert(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final valid = FriendsProfile.validName(_name.text) != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24).plusBottomInset(context),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(children: [
            const Text('⚔️', style: TextStyle(fontSize: 64)),
            const SizedBox(height: 8),
            Text(context.l10n.socialArenaTitle, style: IosType.largeTitle.copyWith(fontWeight: FontWeight.w800, color: palette.onSurface)),
            const SizedBox(height: 8),
            Text(
              '${context.l10n.socialRegisterIntro} ${context.l10n.socialRegisterIntroStart}',
              textAlign: TextAlign.center,
              style: IosType.subheadline.copyWith(color: palette.secondaryText),
            ),
            const SizedBox(height: 22),
            AvatarPicker(name: _name.text, onPicked: (bytes) => setState(() => _avatar = bytes), picked: _avatar),
            const SizedBox(height: 22),
            CupertinoTextField(
              controller: _name,
              placeholder: context.l10n.socialRegisterNamePlaceholder,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.words,
              autocorrect: false,
              maxLength: 24,
              textInputAction: TextInputAction.join,
              onSubmitted: (_) => _register(),
              onChanged: (_) => setState(() {}),
              style: IosType.title3.semibold.copyWith(color: palette.onSurface),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: palette.surface, borderRadius: BorderRadius.circular(14)),
            ),
            const SizedBox(height: 6),
            Text('${context.l10n.socialRegisterNameLength} ${context.l10n.socialRegisterNameVisible}',
                style: IosType.caption.copyWith(color: palette.secondaryText)),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: CupertinoButton.filled(
                onPressed: valid && !_working ? _register : null,
                child: _working
                    ? CupertinoActivityIndicator(color: palette.onPrimary)
                    : Text(context.l10n.socialRegisterEnter, style: IosType.headline.copyWith(color: palette.onPrimary)),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              context.l10n.socialRegisterPrivacy,
              textAlign: TextAlign.center,
              style: IosType.caption2.copyWith(color: palette.secondaryText),
            ),
          ]),
        ),
      ),
    );
  }
}

Future<void> showArenaAlert(BuildContext context, String message, {String? title}) => showCupertinoDialog<void>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(title ?? context.l10n.socialArenaShort),
        content: Text(message),
        actions: [
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonOk)),
        ],
      ),
    );

// MARK: Hero

class ArenaHeroHeader extends StatelessWidget {
  const ArenaHeroHeader({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) {
    final mine = arena.mine;
    if (mine == null) return const SizedBox.shrink();
    final tier = mine.tier;
    final tierColor = ArenaColors.tier(tier);
    final next = tier.next;
    const white = Color(0xFFFFFFFF);
    final l10n = context.l10n;
    return ArenaPanel(
      left: tierColor,
      radius: 28,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(arena.season.shortName(l10n).toUpperCase(),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1.4, color: white)),
          const SizedBox(width: 8),
          Text(arena.season.monthName(l10n), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xB3FFFFFF))),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: const Color(0x24FFFFFF)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(CupertinoIcons.hourglass, size: 11, color: white),
              const SizedBox(width: 4),
              CountdownText(
                  target: arena.season.interval.end,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: white)),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: tierColor.withValues(alpha: 0.6), blurRadius: 30)]),
            child: TierBadge(tier: tier, size: 86),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tier.label(l10n).toUpperCase(),
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1,
                      color: Color.lerp(white, tierColor, 0.3),
                      shadows: [Shadow(color: tierColor.withValues(alpha: 0.8), blurRadius: 10)],
                    )),
              ),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text('${mine.seasonXP}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: white)),
                const SizedBox(width: 4),
                Text(l10n.socialSeasonXPUnit, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xBFFFFFFF))),
              ]),
              const SizedBox(height: 6),
              XPBar(
                progress: ArenaTier.progress(mine.seasonXP),
                colors: [tierColor, ArenaColors.tier(next ?? tier)],
              ),
              const SizedBox(height: 6),
              Text(
                next == null ? l10n.socialTopTier : l10n.socialXPToTier(next.threshold - mine.seasonXP, next.label(l10n)),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color.lerp(ArenaColors.tier(next ?? tier), white, 0.35)),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: const Color(0x38000000),
            border: Border.all(color: const Color(0x1AFFFFFF)),
          ),
          child: Row(children: [
            SizedBox(
              width: 50,
              height: 50,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(
                  child: CircularProgressRing(progress: mine.level.progress, color: ArenaColors.xp),
                ),
                Text('${mine.level.level}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: white)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(l10n.socialLevelName(mine.level.level, mine.level.name(l10n)),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: white)),
                  ),
                  Text(l10n.socialXP(mine.level.xp), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xBFFFFFFF))),
                ]),
                const SizedBox(height: 4),
                XPBar(progress: mine.level.progress, colors: [Color.lerp(ArenaColors.xp, white, 0.3)!, ArenaColors.xp], height: 6),
                const SizedBox(height: 4),
                Text(l10n.socialXPToLevel(mine.level.toNext, mine.level.level + 1, ArenaLevel.nameOf(l10n, mine.level.level + 1)),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xB3FFFFFF))),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// A thin ring that fills clockwise.
class CircularProgressRing extends StatelessWidget {
  const CircularProgressRing({super.key, required this.progress, required this.color, this.lineWidth = 4});
  final double progress;
  final Color color;
  final double lineWidth;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _RingPainter(progress.clamp(0, 1).toDouble(), color, lineWidth));
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress, this.color, this.width);
  final double progress;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(width / 2);
    canvas.drawArc(rect, 0, 6.283, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = const Color(0x26FFFFFF));
    canvas.drawArc(rect, -1.5708, 6.283 * progress, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.color != color;
}

// MARK: Duel

class ArenaDuelPanel extends StatelessWidget {
  const ArenaDuelPanel({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final rivalry = arena.rivalry;
    return ArenaPanel(
      left: ArenaColors.player(arena, arena.me, palette),
      right: rivalry == null ? ArenaColors.orange : ArenaColors.player(arena, rivalry.rival, palette),
      radius: 28,
      child: Column(children: [
        Row(children: [
          Text(context.l10n.socialRivalry, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
          const Spacer(),
          if (arena.players.length > 2)
            Text(context.l10n.socialRivalryNextToYou,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
          if (arena.todayPlace case final int place) ...[const SizedBox(width: 6), PlacePill(place: place)],
        ]),
        const SizedBox(height: 16),
        ArenaFaceOff(arena: arena, avatarSize: 76, onPlayer: (id) => showPlayerProfile(context, id)),
        const SizedBox(height: 16),
        ArenaTugOfWar(arena: arena),
        if (rivalry != null) ...[
          const SizedBox(height: 16),
          Row(children: [
            _stat('${rivalry.won}–${rivalry.lost}–${rivalry.tied}', context.l10n.socialRivalryRecord, CupertinoIcons.flag),
            const SizedBox(width: 8),
            _stat('${rivalry.leadChanges}', context.l10n.socialRivalryLeadChanges, CupertinoIcons.arrow_right_arrow_left),
            const SizedBox(width: 8),
            _stat(
              rivalry.streakDays > 0 ? '${rivalry.streakDays}' : '–',
              rivalry.streakDays > 0
                  ? context.l10n.socialRivalryWonInARow(
                      rivalry.streakHolder == arena.me ? context.l10n.socialYou : arena.rival?.name ?? context.l10n.socialRival)
                  : context.l10n.socialRivalryWinStreak,
              CupertinoIcons.flame_fill,
              hot: rivalry.streakHolder == arena.me && rivalry.streakDays > 1,
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _stat(String value, String label, IconData icon, {bool hot = false}) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: const Color(0x14FFFFFF)),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 12, color: hot ? ArenaColors.orange : const Color(0xB3FFFFFF)),
              const SizedBox(width: 4),
              Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xA6FFFFFF))),
            ),
          ]),
        ),
      );
}

// MARK: Today

class ArenaTodayCard extends StatelessWidget {
  const ArenaTodayCard({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ids = arena.players.keys.toList()
      ..sort((a, b) => (arena.todayPlaces[a] ?? 99).compareTo(arena.todayPlaces[b] ?? 99));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialToday, icon: CupertinoIcons.sun_max_fill),
      const SizedBox(height: 12),
      ArenaCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          for (final id in ids)
            if (arena.player(id) case final ArenaPlayer p)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showPlayerProfile(context, id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 7),
                  child: Row(children: [
                    SizedBox(
                      width: 30,
                      child: Text(_medal(arena.todayPlaces[id]) ?? '${arena.todayPlaces[id] ?? '–'}.',
                          style: IosType.headline.copyWith(color: palette.secondaryText)),
                    ),
                    FriendsAvatar(name: p.name, url: p.avatarUrl, size: 32, color: ArenaColors.player(arena, id, palette)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(id == arena.me ? context.l10n.socialYou : p.name,
                            style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                        Text(LeagueFormat.duration(context.l10n, p.today.seconds), style: IosType.caption.copyWith(color: palette.secondaryText)),
                      ]),
                    ),
                    Text(context.l10n.socialChaptersShort(p.today.chapters), style: IosType.headline.tabular.copyWith(color: palette.onSurface)),
                  ]),
                ),
              ),
        ]),
      ),
    ]);
  }

  static String? _medal(int? place) => switch (place) { 1 => '🥇', 2 => '🥈', 3 => '🥉', _ => null };
}

// MARK: Challenges

class ArenaChallengesSection extends ConsumerWidget {
  const ArenaChallengesSection({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trophies = arena.mine?.trophies.length ?? 0;
    final upcoming = arena.upcoming;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialChallenges, icon: CupertinoIcons.flag_fill, trailing: trophies > 0 ? '🏆 $trophies' : null),
      const SizedBox(height: 12),
      if (arena.active.isEmpty && upcoming == null)
        ArenaCard(
          child: Text(context.l10n.socialChallengesNone,
              style: IosType.subheadline.copyWith(color: context.palette.secondaryText)),
        ),
      for (final standing in arena.active) ...[ActiveChallengeCard(arena: arena, standing: standing), const SizedBox(height: 12)],
      if (upcoming != null) ...[UpcomingChallengeCard(challenge: upcoming), const SizedBox(height: 12)],
      if (arena.past.isNotEmpty)
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: arena.past.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final s = arena.past[i];
              return SizedBox(
                width: 180,
                child: ArenaCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s.challenge.emoji} ${s.challenge.title}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: context.palette.onSurface)),
                    const SizedBox(height: 4),
                    Text(arena.leaderText(context.l10n, s, finished: true), style: IosType.footnote.copyWith(color: context.palette.secondaryText)),
                  ]),
                ),
              );
            },
          ),
        ),
    ]);
  }
}

class ActiveChallengeCard extends ConsumerWidget {
  const ActiveChallengeCard({super.key, required this.arena, required this.standing});
  final ArenaSnapshot arena;
  final ChallengeStanding standing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final challenge = standing.challenge;
    final scores = [...standing.scores]..sort((a, b) => b.score.compareTo(a.score));
    final myBet = arena.inputs.bets.where((b) => b.userId == arena.me && b.challengeId == challenge.id).firstOrNull;
    final open = ArenaBets.isOpen(challenge, arena.now);
    return ArenaPanel(
      left: ArenaColors.orange,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(challenge.emoji, style: const TextStyle(fontSize: 26)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(challenge.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              Text(challenge.description, style: const TextStyle(fontSize: 12, color: Color(0xBFFFFFFF))),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(context.l10n.socialEndsIn, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
            CountdownText(target: challenge.endsAt, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          ]),
        ]),
        const SizedBox(height: 12),
        if (scores.isEmpty)
          Text(context.l10n.socialChallengeNoScore, style: const TextStyle(fontSize: 13, color: Color(0xB3FFFFFF)))
        else
          for (final (rank, s) in scores.take(5).indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(
                  width: 24,
                  child: Text(standing.leaders.contains(s.userId) ? '👑' : '${rank + 1}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                ),
                FriendsAvatar(
                  name: arena.player(s.userId)?.name ?? '?',
                  url: arena.player(s.userId)?.avatarUrl,
                  size: 24,
                  color: ArenaColors.player(arena, s.userId, palette),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(s.userId == arena.me ? context.l10n.socialYou : arena.player(s.userId)?.name ?? context.l10n.socialSomeone,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                Text('${ArenaFormat.number(s.score)} ${challenge.metric.symbol}',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              ]),
            ),
        if (myBet != null || open) ...[
          const SizedBox(height: 10),
          if (myBet != null)
            Text(ArenaBets.line(context.l10n, myBet, challenge, arena.me, context.l10n.socialYou),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ArenaColors.gold))
          else
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 30),
              onPressed: () => showBetSheet(context, ref, challenge),
              child: Text(context.l10n.socialBetButton,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: ArenaColors.gold)),
            ),
        ],
      ]),
    );
  }
}

/// Stake XP that you win the week's challenge (iOS `ArenaBetViews`).
Future<void> showBetSheet(BuildContext context, WidgetRef ref, Challenge challenge) async {
  final stake = await showCupertinoModalPopup<int>(
    context: context,
    builder: (context) => CupertinoActionSheet(
      title: Text(context.l10n.socialBetTitle(challenge.title)),
      message: Text('${context.l10n.socialBetRules} '
          '${context.l10n.socialBetCloses(ArenaChallenges.countdown(context.l10n, ArenaBets.closesAt(challenge).difference(DateTime.now())))}'),
      actions: [
        for (final s in ArenaBets.stakes)
          CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(s), child: Text(context.l10n.socialXP(s))),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonCancel)),
    ),
  );
  if (stake == null) return;
  final ok = await ref.read(arenaSocialProvider.notifier).placeBet(challenge, stake);
  if (!ok && context.mounted) {
    final message = ref.read(arenaSocialProvider).errorMessage;
    if (message != null) await showArenaAlert(context, message);
  }
}

class UpcomingChallengeCard extends StatelessWidget {
  const UpcomingChallengeCard({super.key, required this.challenge});
  final Challenge challenge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ArenaCard(
      child: Row(children: [
        Text(challenge.emoji, style: const TextStyle(fontSize: 26)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.l10n.socialNextUp, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: palette.secondaryText)),
            Text(challenge.title, style: IosType.headline.copyWith(color: palette.onSurface)),
            Text(challenge.description, style: IosType.footnote.copyWith(color: palette.secondaryText)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(context.l10n.socialStartsIn, style: IosType.caption2.semibold.copyWith(color: palette.secondaryText)),
          CountdownText(target: challenge.startsAt, style: IosType.subheadline.bold.copyWith(color: palette.onSurface)),
        ]),
      ]),
    );
  }
}

// MARK: Races

class ArenaRacesSection extends StatelessWidget {
  const ArenaRacesSection({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialSeriesRaces, icon: CupertinoIcons.flag_circle),
      const SizedBox(height: 12),
      ArenaCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          for (final race in arena.races)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 7),
              child: Row(children: [
                ArenaCover(title: race.title, url: race.coverUrl, width: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(race.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    Text(race.headline(context.l10n, arena.player(race.rival)?.name ?? context.l10n.socialYourRivalTitle),
                        style: IosType.footnote.copyWith(color: palette.secondaryText)),
                  ]),
                ),
                Text(race.badge(context.l10n, arena.player(race.rival)?.name ?? context.l10n.socialRival), style: IosType.headline.copyWith(color: palette.onSurface)),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

// MARK: Quests

class ArenaQuestsCard extends StatelessWidget {
  const ArenaQuestsCard({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) {
    final mine = arena.mine;
    final perfect = arena.perfectToday;
    final tomorrow = arena.zone.startOf(arena.zone.date(arena.now).addDays(1));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialDailyQuests, icon: CupertinoIcons.scope, trailing: context.l10n.socialXPEach(ArenaXP.perQuest)),
      const SizedBox(height: 12),
      ArenaPanel(
        left: ArenaColors.quest,
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Row(children: [
            Opacity(opacity: perfect ? 1 : 0.5, child: const Text('🌟', style: TextStyle(fontSize: 20))),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  mine == null ? '' : '${context.l10n.socialQuestsDone(mine.questsDone)} · ${context.l10n.socialPerfectDays(mine.perfectDays)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xD9FFFFFF))),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(context.l10n.socialNewQuestsIn, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: Color(0x99FFFFFF))),
              CountdownText(target: tomorrow, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ]),
          ]),
          const SizedBox(height: 10),
          for (final q in arena.quests)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: q.done ? ArenaColors.quest : const Color(0x1AFFFFFF),
                  ),
                  child: q.done
                      ? const Icon(CupertinoIcons.checkmark_alt, size: 18, color: Color(0xFFFFFFFF))
                      : Text(q.quest.emoji, style: const TextStyle(fontSize: 17)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(q.quest.title(context.l10n), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    XPBar(progress: q.fraction, colors: const [Color(0xFF6EE7B7), ArenaColors.quest], height: 5),
                  ]),
                ),
                const SizedBox(width: 10),
                Text(q.done ? context.l10n.socialXPGained(ArenaXP.perQuest) : q.label(context.l10n),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: q.done ? ArenaColors.quest : const Color(0xB3FFFFFF))),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

// MARK: Leaderboards

class LeagueBoardList extends StatelessWidget {
  const LeagueBoardList({super.key, required this.arena, required this.snapshot});
  final ArenaSnapshot arena;
  final LeagueSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final standing = snapshot.standing;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (standing != null) ...[
        Text(standing.headline(context.l10n), style: IosType.headline.copyWith(color: palette.onSurface)),
        const SizedBox(height: 8),
      ],
      ArenaCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: snapshot.board.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(Spacing.l),
                child: Text(context.l10n.socialBoardEmpty(snapshot.period.phrase(context.l10n)), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
              )
            : Column(children: [
                for (final entry in snapshot.board)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showPlayerProfile(context, entry.userId),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 7),
                      child: Row(children: [
                        SizedBox(
                          width: 30,
                          child: Text('${snapshot.places[entry.userId] ?? '–'}', style: IosType.headline.copyWith(color: palette.secondaryText)),
                        ),
                        FriendsAvatar(
                            name: entry.displayName, url: entry.avatarUrl, size: 34, color: ArenaColors.player(arena, entry.userId, palette)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(entry.userId == snapshot.me ? context.l10n.socialYou : entry.displayName,
                                style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                            Text(
                              '${LeagueFormat.duration(context.l10n, entry.seconds)} · ${context.l10n.socialTitleDetailSeries(entry.series)}'
                              '${(snapshot.streaks[entry.userId] ?? 0) > 1 ? ' · 🔥 ${snapshot.streaks[entry.userId]}' : ''}',
                              style: IosType.caption.copyWith(color: palette.secondaryText),
                            ),
                          ]),
                        ),
                        Text(snapshot.scoreText(context.l10n, entry), style: IosType.headline.tabular.copyWith(color: palette.onSurface)),
                      ]),
                    ),
                  ),
              ]),
      ),
    ]);
  }
}

// MARK: Genre wars

class GenreWarsCard extends StatelessWidget {
  const GenreWarsCard({super.key, required this.arena});
  final ArenaSnapshot arena;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final live = {for (final g in arena.activeGenres.keys) g.toLowerCase()};
    final territories = GenreWars.territories(arena.inputs.week, arena.arenaGenres, live: live);
    if (territories.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialGenreWars, icon: CupertinoIcons.map_fill, trailing: context.l10n.socialPeriodPhraseWeek),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final t in territories)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: switch (t.status) {
                Owned(:final owner) => ArenaColors.player(arena, owner, palette).withValues(alpha: 0.22),
                Contested() => ArenaColors.orange.withValues(alpha: 0.18),
                Unclaimed() => palette.surface,
              },
              border: t.live ? Border.all(color: ArenaColors.orange) : null,
            ),
            child: Text(
              '${t.genre} · ${switch (t.status) {
                Owned(:final owner) => owner == arena.me ? context.l10n.socialGenreYours : arena.player(owner)?.name ?? context.l10n.socialGenreTaken,
                Contested() => context.l10n.socialGenreContested,
                Unclaimed() => context.l10n.socialGenreUnclaimed,
              }}',
              style: IosType.footnote.semibold.copyWith(color: palette.onSurface),
            ),
          ),
      ]),
    ]);
  }
}

// MARK: Head to head, titles, cabinet

class HeadToHeadCard extends StatelessWidget {
  const HeadToHeadCard({super.key, required this.arena, required this.snapshot});
  final ArenaSnapshot arena;
  final LeagueSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final mine = snapshot.mine;
    final rivalry = arena.rivalry;
    final theirs = rivalry == null ? null : snapshot.member(rivalry.rival);
    if (mine == null || theirs == null) return const SizedBox.shrink();
    final palette = context.palette;
    Widget row(String label, String a, String b) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(a, style: IosType.headline.tabular.copyWith(color: palette.onSurface))),
            Text(label, style: IosType.footnote.copyWith(color: palette.secondaryText)),
            Expanded(child: Text(b, textAlign: TextAlign.end, style: IosType.headline.tabular.copyWith(color: palette.onSurface))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialHeadToHead, icon: CupertinoIcons.person_2_fill, trailing: snapshot.period.phrase(context.l10n)),
      const SizedBox(height: 12),
      ArenaCard(
        child: Column(children: [
          Row(children: [
            Expanded(child: Text(context.l10n.socialYou)),
            Expanded(child: Text(theirs.displayName, textAlign: TextAlign.end)),
          ]),
          row(context.l10n.socialStatChapters, '${mine.chapters}', '${theirs.chapters}'),
          row(context.l10n.socialStatTime, LeagueFormat.duration(context.l10n, mine.seconds), LeagueFormat.duration(context.l10n, theirs.seconds)),
          row(context.l10n.socialStatSeries, '${mine.series}', '${theirs.series}'),
          row(context.l10n.socialStatStreak, '${snapshot.streaks[mine.userId] ?? 0}', '${snapshot.streaks[theirs.userId] ?? 0}'),
        ]),
      ),
    ]);
  }
}

class LeagueTitlesCard extends StatelessWidget {
  const LeagueTitlesCard({super.key, required this.arena, required this.snapshot});
  final ArenaSnapshot arena;
  final LeagueSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    if (snapshot.titles.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialTitles, icon: CupertinoIcons.rosette, trailing: context.l10n.socialPeriodPhraseMonth),
      const SizedBox(height: 12),
      ArenaCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          for (final title in snapshot.titles)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 7),
              child: Row(children: [
                Text(title.kind.emoji, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title.displayName(context.l10n), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    Text(title.detail(context.l10n) ?? title.kind.rule(context.l10n), style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ]),
                ),
                Text(
                  title.holder == null
                      ? context.l10n.socialTitleOpen
                      : title.holder == arena.me
                          ? context.l10n.socialYou
                          : arena.player(title.holder!)?.name ?? '–',
                  style: IosType.subheadline.bold.copyWith(color: palette.onSurface),
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

class ArenaCabinetCard extends StatelessWidget {
  const ArenaCabinetCard({super.key, required this.arena, required this.snapshot});
  final ArenaSnapshot arena;
  final LeagueSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ids = arena.ranking;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialTrophyCabinet, icon: CupertinoIcons.star_circle_fill),
      const SizedBox(height: 12),
      ArenaCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.l10n.socialTrophyCabinetFooter,
              style: IosType.footnote.copyWith(color: palette.secondaryText)),
          const SizedBox(height: 8),
          for (final id in ids)
            if (arena.player(id) case final ArenaPlayer p)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    FriendsAvatar(name: p.name, url: p.avatarUrl, size: 26, color: ArenaColors.player(arena, id, palette)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(id == arena.me ? context.l10n.socialYou : p.name, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
                    Text(
                      '🥇 ${snapshot.totalMedals(id).gold}  🥈 ${snapshot.totalMedals(id).silver}  🥉 ${snapshot.totalMedals(id).bronze}',
                      style: IosType.footnote.tabular.copyWith(color: palette.onSurface),
                    ),
                  ]),
                  if (p.trophies.isNotEmpty || arena.pastSeasonsOf(id).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 34, top: 4),
                      child: Wrap(spacing: 6, runSpacing: 4, children: [
                        for (final c in p.trophies) _chip(context, '🏆 ${c.emoji} ${c.title}'),
                        for (final past in arena.pastSeasonsOf(id)) _chip(context, context.l10n.socialPastSeasonChip(past.season.number, past.place)),
                      ]),
                    ),
                ]),
              ),
        ]),
      ),
    ]);
  }

  Widget _chip(BuildContext context, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: context.palette.surface),
        child: Text(text, style: IosType.caption.bold.copyWith(color: context.palette.onSurface)),
      );
}

class ArenaAchievementsCard extends StatelessWidget {
  const ArenaAchievementsCard({super.key, required this.achievements});
  final List<AchievementProgress> achievements;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final unlocked = achievements.where((a) => a.unlocked).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialAchievements, icon: CupertinoIcons.checkmark_seal_fill, trailing: '$unlocked/${achievements.length}'),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.9,
        children: [
          for (final p in achievements)
            ArenaCard(
              padding: const EdgeInsets.all(8),
              child: Opacity(
                opacity: p.unlocked ? 1 : 0.55,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.unlocked ? Color(0xFF000000 | p.achievement.hex) : palette.surface,
                    ),
                    child: Icon(CupertinoIcons.star_fill, size: 18, color: p.unlocked ? const Color(0xFFFFFFFF) : palette.secondaryText),
                  ),
                  const SizedBox(height: 6),
                  Text(p.achievement.label(context.l10n),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: IosType.caption.bold.copyWith(color: palette.onSurface)),
                  Text(p.unlocked ? context.l10n.socialAchievementUnlocked : '${p.value.clamp(0, p.achievement.target)}/${p.achievement.target}',
                      style: IosType.caption2.copyWith(color: palette.secondaryText)),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }
}

class TopSeriesCard extends ConsumerWidget {
  const TopSeriesCard({super.key, required this.arena, required this.snapshot});
  final ArenaSnapshot arena;
  final LeagueSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final top = <String, TopSeries>{};
    for (final e in snapshot.board) {
      for (final s in e.topSeries) {
        final known = top[s.key];
        top[s.key] = known == null
            ? s
            : TopSeries(key: s.key, title: s.title, cover: known.cover ?? s.cover, chapters: known.chapters + s.chapters, seconds: known.seconds + s.seconds);
      }
    }
    final list = top.values.toList()..sort((a, b) => b.chapters.compareTo(a.chapters));
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialTopSeries, icon: CupertinoIcons.book_fill, trailing: snapshot.period.phrase(context.l10n)),
      const SizedBox(height: 12),
      SizedBox(
        height: 150,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: list.length.clamp(0, 10),
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) => SizedBox(
            width: 76,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ArenaCover(title: list[i].title, url: list[i].cover, width: 76, base: ref.read(friendsConfigProvider)?.base),
              const SizedBox(height: 4),
              Text(LeagueFormat.chapters(context.l10n, list[i].chapters), style: IosType.caption2.copyWith(color: palette.secondaryText)),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Opens the album in the tab the Arena is on.
void openCards(BuildContext context) => context.push('${socialBase(context)}/cards');

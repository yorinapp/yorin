/// A player's profile sheet (iOS `ArenaPlayerProfile.swift`, `ArenaProfileSections.swift`,
/// `ArenaProfileExtrasViews.swift`) and the edit sheet for your own (iOS `FriendsProfileView.swift`).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../features/notifications/notification_providers.dart';
import '../../features/settings/widgets/settings_group.dart';
import '../../l10n/l10n.dart';
import '../core/arena_snapshot.dart';
import '../core/friends_models.dart';
import '../core/league_math.dart';
import '../core/profile_data.dart';
import '../state/friends_store.dart';
import '../state/social_providers.dart';
import 'arena_widgets.dart';
import 'cards_ui.dart';
import 'profile_sections.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_alert.dart';

/// Opens a player's profile, when the Arena knows them.
Future<void> showPlayerProfile(BuildContext context, String id) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(friendsStoreProvider).arena?.player(id) == null) return;
  await Navigator.of(context, rootNavigator: true).push(pageSheetRoute<void>((context) => ArenaPlayerProfile(playerId: id),
  ));
}

class ArenaPlayerProfile extends ConsumerStatefulWidget {
  const ArenaPlayerProfile({super.key, required this.playerId});
  final String playerId;

  @override
  ConsumerState<ArenaPlayerProfile> createState() => _ArenaPlayerProfileState();
}

class _ArenaPlayerProfileState extends ConsumerState<ArenaPlayerProfile> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final extras = ref.read(profileExtrasProvider.notifier);
      unawaited(extras.loadStats(widget.playerId));
      unawaited(extras.loadFeed(widget.playerId, reset: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(friendsStoreProvider);
    final arena = state.arena;
    final player = arena?.player(widget.playerId);
    final isMe = widget.playerId == arena?.me;
    final extras = ref.watch(profileExtrasProvider);
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background,
        middle: Text(player == null ? '' : isMe ? context.l10n.socialYou : player.name),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonDone),
        ),
        trailing: isMe
            ? CupertinoButton(padding: EdgeInsets.zero, onPressed: () => showProfileEditor(context), child: Text(context.l10n.commonEdit))
            : null,
      ),
      child: arena == null || player == null
          ? const Center(child: CupertinoActivityIndicator())
          : SafeArea(
              child: ListView(padding: const EdgeInsets.all(Spacing.l).plusBottomInset(context), children: [
                _header(context, arena, player),
                const SizedBox(height: 16),
                ReadingTimeCard(stats: arena.stats(player.id)),
                const SizedBox(height: 20),
                _stats(context, arena.stats(player.id)),
                const SizedBox(height: 20),
                if (extras.stats[player.id] case final ProfileStatsRow row) ...[
                  _library(context, row.stats),
                  const SizedBox(height: 20),
                ],
                ProfileCardsSection(playerId: player.id),
                ProfileCard(
                  title: context.l10n.socialProfileXPOverTime,
                  icon: CupertinoIcons.graph_square,
                  child: XPOverTime(points: arena.xpTimeline(player.id)),
                ),
                const SizedBox(height: 20),
                ProfileCard(
                  title: context.l10n.socialProfileHours,
                  icon: CupertinoIcons.clock_fill,
                  child: HourStrip(hours: arena.stats(player.id).hours),
                ),
                const SizedBox(height: 20),
                ProfileCard(
                  title: context.l10n.socialProfileGenres,
                  icon: CupertinoIcons.chart_pie_fill,
                  child: GenreBreakdown(genres: arena.stats(player.id).genres),
                ),
                const SizedBox(height: 20),
                if (arena.stats(player.id).topSeries.isNotEmpty) ...[
                  ProfileCard(
                    title: context.l10n.socialTopSeries,
                    icon: CupertinoIcons.collections_solid,
                    child: TopSeriesCovers(series: arena.stats(player.id).topSeries, base: ref.read(friendsConfigProvider)?.base),
                  ),
                  const SizedBox(height: 20),
                ],
                ProfileCard(
                  title: context.l10n.socialProfileSeasonHistory,
                  icon: CupertinoIcons.shield_lefthalf_fill,
                  child: SeasonHistory(arena: arena, player: player),
                ),
                const SizedBox(height: 20),
                ProfileCard(
                  title: context.l10n.socialProfileTrophies,
                  icon: CupertinoIcons.rosette,
                  trailing: '${player.trophies.length}',
                  child: TrophyList(trophies: player.trophies),
                ),
                const SizedBox(height: 20),
                _titles(context, state.snapshot, player.id, arena),
                if (arena.players.length > 1) ...[
                  const SizedBox(height: 20),
                  ProfileCard(
                    title: context.l10n.socialProfileRecords,
                    icon: CupertinoIcons.flag_fill,
                    child: RivalRecords(arena: arena, player: player),
                  ),
                ],
                const SizedBox(height: 20),
                _activity(context, arena, extras.feeds[player.id] ?? const PlayerFeed()),
              ]),
            ),
    );
  }

  Widget _header(BuildContext context, ArenaSnapshot arena, ArenaPlayer player) {
    final color = ArenaColors.player(arena, player.id, context.palette);
    return ArenaPanel(
      left: color,
      right: ArenaColors.tier(player.tier),
      child: Row(children: [
        Stack(clipBehavior: Clip.none, children: [
          FriendsAvatar(name: player.name, url: player.avatarUrl, size: 72, color: color),
          Positioned(right: -4, bottom: -4, child: TierBadge(tier: player.tier, size: 26)),
        ]),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(player.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            if (player.title case final String title)
              Container(
                margin: const EdgeInsets.only(top: 3),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: const Color(0x26FFFFFF)),
                child: Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 6),
            Text(context.l10n.socialLevelName(player.level.level, player.level.name(context.l10n)),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            XPBar(progress: player.level.progress, colors: [Color.lerp(ArenaColors.xp, const Color(0xFFFFFFFF), 0.3)!, ArenaColors.xp], height: 6),
            const SizedBox(height: 4),
            Text('${context.l10n.socialXP(player.level.xp)} · ${context.l10n.socialToLevel(player.level.toNext, player.level.level + 1)}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xB3FFFFFF))),
            Text('${player.tier.label(context.l10n)} · ${context.l10n.socialSeasonXP(player.seasonXP)}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xB3FFFFFF))),
          ]),
        ),
      ]),
    );
  }

  Widget _stats(BuildContext context, PlayerStats stats) {
    final hour = stats.favouriteHour;
    final perChapter = stats.minutesPerChapter;
    final l10n = context.l10n;
    final tiles = <(String, String)>[
      (l10n.socialStatChapters, '${stats.chapters}'),
      (l10n.socialStatSeries, '${stats.series}'),
      (l10n.socialStatTimeRead, LeagueFormat.duration(l10n, stats.allSeconds)),
      (l10n.socialStatThisSeason, LeagueFormat.duration(l10n, stats.seasonSeconds)),
      (l10n.socialStatStreak, l10n.socialDaysShort(stats.currentStreak)),
      (l10n.socialStatLongestStreak, l10n.socialDaysShort(stats.longestStreak)),
      (l10n.socialStatBestDay, LeagueFormat.chapters(l10n, stats.bestDay)),
      if (hour != null) (l10n.socialStatFavouriteHour, '${hour.toString().padLeft(2, '0')}:00'),
      if (perChapter != null) (l10n.socialStatPerChapter, l10n.socialMinutesDecimal(perChapter.toStringAsFixed(1))),
    ];
    return _tileGrid(context, tiles);
  }

  Widget _tileGrid(BuildContext context, List<(String, String)> tiles) {
    final palette = context.palette;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 1.5,
      children: [
        for (final (label, value) in tiles)
          ArenaCard(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              FittedBox(child: Text(value, style: IosType.headline.bold.copyWith(color: palette.onSurface))),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(color: palette.secondaryText)),
            ]),
          ),
      ],
    );
  }

  Widget _titles(BuildContext context, LeagueSnapshot? snapshot, String id, ArenaSnapshot arena) {
    final palette = context.palette;
    final titles = snapshot?.titlesHeldBy(id) ?? const <LeagueTitle>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialTitles, icon: CupertinoIcons.rosette),
      const SizedBox(height: 10),
      if (titles.isEmpty)
        Text(context.l10n.socialProfileNoTitles, style: IosType.subheadline.copyWith(color: palette.secondaryText))
      else
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in titles)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: palette.surface),
              child: Text('${t.kind.emoji} ${t.displayName(context.l10n)}', style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
            ),
        ]),
    ]);
  }

  static String _appName(L10n l10n, String app) => switch (app) {
        'yorin-flutter' || 'yorin-ios' || 'shiori-ios' => 'Yorin',
        'yorin-android' || 'shiori-android' => l10n.socialAppAndroid,
        _ => app.isEmpty ? 'Yorin' : app,
      };

  Widget _library(BuildContext context, LibraryStatsPayload stats) {
    final palette = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialProfileLibrary, icon: CupertinoIcons.book),
      const SizedBox(height: 10),
      _tileGrid(context, [
        (context.l10n.socialStatInLibrary, '${stats.libraryCount}'),
        (context.l10n.socialStatCompleted, '${stats.completedCount}'),
        (context.l10n.socialStatStarted, '${stats.startedCount}'),
        (context.l10n.socialStatChaptersRead, '${stats.chaptersRead}'),
        (context.l10n.socialStatReadTime, LeagueFormat.duration(context.l10n, stats.readSeconds)),
        (context.l10n.socialStatTracked, '${stats.trackedCount}'),
        if (stats.meanScore case final double score) (context.l10n.socialStatMeanScore, score.toStringAsFixed(1)),
      ]),
      if (stats.topGenres.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(context.l10n.socialProfileTopGenres(stats.topGenres.map((g) => '${g.name} (${g.count})').join(', ')),
            style: IosType.footnote.copyWith(color: palette.secondaryText)),
      ],
      if (stats.topSources.isNotEmpty)
        Text(context.l10n.socialProfileTopSources(stats.topSources.map((g) => '${g.name} (${g.count})').join(', ')),
            style: IosType.footnote.copyWith(color: palette.secondaryText)),
      const SizedBox(height: 4),
      Text(context.l10n.socialProfileFromApp('${_appName(context.l10n, stats.app)}${stats.appVersion.isEmpty ? '' : ' ${stats.appVersion}'}'),
          style: IosType.caption2.copyWith(color: palette.secondaryText)),
    ]);
  }

  Widget _activity(BuildContext context, ArenaSnapshot arena, PlayerFeed feed) {
    final palette = context.palette;
    final days = ActivityDay.group(feed.rows, arena.zone);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(context.l10n.socialActivity, icon: CupertinoIcons.clock_fill),
      const SizedBox(height: 10),
      for (final day in days) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4, left: 4),
          child: Text(day.header(context.l10n, arena.now, arena.zone), style: IosType.footnote.semibold.copyWith(color: palette.secondaryText)),
        ),
        ArenaCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (final row in day.rows)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 5),
                child: Row(children: [
                  ArenaCover(title: row.seriesTitle, url: row.coverUrl, width: 26, base: ref.read(friendsConfigProvider)?.base),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(row.seriesTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.onSurface)),
                      Text(row.chapterText(context.l10n), style: IosType.caption.copyWith(color: palette.secondaryText)),
                    ]),
                  ),
                  Text(_clock(row.readAt), style: IosType.caption.tabular.copyWith(color: palette.secondaryText)),
                ]),
              ),
          ]),
        ),
      ],
      if (feed.loading)
        const Padding(padding: EdgeInsets.all(12), child: CupertinoActivityIndicator())
      else if (!feed.exhausted && feed.rows.isNotEmpty)
        CupertinoButton(
          onPressed: () => ref.read(profileExtrasProvider.notifier).loadFeed(widget.playerId, reset: false),
          child: Text(context.l10n.socialLoadMore),
        ),
    ]);
  }

  static String _clock(DateTime date) {
    final l = date.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

/// A thin horizontal bar.
class LinearProgressBar extends StatelessWidget {
  const LinearProgressBar({super.key, required this.value, required this.color, this.height = 8});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Stack(children: [
          Positioned.fill(child: ColoredBox(color: context.palette.separator)),
          FractionallySizedBox(widthFactor: value.clamp(0, 1).toDouble(), child: ColoredBox(color: color)),
        ]),
      );
}

// MARK: Editing your profile

Future<void> showProfileEditor(BuildContext context) => Navigator.of(context, rootNavigator: true)
    .push(pageSheetRoute<void>((context) => const FriendsProfileEditor()));

class FriendsProfileEditor extends ConsumerStatefulWidget {
  const FriendsProfileEditor({super.key});

  @override
  ConsumerState<FriendsProfileEditor> createState() => _FriendsProfileEditorState();
}

class _FriendsProfileEditorState extends ConsumerState<FriendsProfileEditor> {
  late final TextEditingController _name;
  String? _title;
  Uint8List? _avatar;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(friendsStoreProvider).profile;
    _name = TextEditingController(text: profile?.displayName ?? '');
    _title = profile?.title;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await ref.read(friendsStoreProvider.notifier).updateProfile(_name.text, title: _title, avatarJpeg: _avatar);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop();
  }

  Future<void> _confirmReset() async {
    final reset = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => YorinAlertDialog(
        title: Text(context.l10n.socialResetPlayer),
        content: Text(context.l10n.socialResetPlayerMessage),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(context).pop(false), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(isDestructiveAction: true, onPressed: () => Navigator.of(context).pop(true), child: Text(context.l10n.socialResetPlayer)),
        ],
      ),
    );
    if (reset != true) return;
    await ref.read(friendsStoreProvider.notifier).resetPlayer();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst || route is! CupertinoSheetRoute);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final state = ref.watch(friendsStoreProvider);
    final profile = state.profile;
    final arena = state.arena;
    final titles = profile == null ? const <LeagueTitle>[] : state.snapshot?.titlesHeldBy(profile.id) ?? const <LeagueTitle>[];
    final overtake = ref.watch(boolSettingProvider(SocialKeys.alertsOvertake));
    final social = ref.watch(boolSettingProvider(SocialKeys.alertsSocial));
    Future<void> setAlert(SettingKey<bool> key, bool on) async {
      await ref.read(boolSettingProvider(key).notifier).set(on);
      if (on) unawaited(ref.read(notificationBackendProvider).requestPermission());
    }

    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background,
        middle: Text(context.l10n.socialYourProfile),
        leading: CupertinoButton(padding: EdgeInsets.zero, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonCancel)),
        trailing: _saving
            ? const CupertinoActivityIndicator()
            : CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: FriendsProfile.validName(_name.text) == null ? null : _save,
                child: Text(context.l10n.commonSave, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
      ),
      child: SafeArea(
        child: ListView(children: [
          const SizedBox(height: 16),
          Center(
            child: AvatarPicker(
              name: _name.text,
              currentUrl: profile?.avatarUrl,
              picked: _avatar,
              onPicked: (bytes) => setState(() => _avatar = bytes),
            ),
          ),
          if (arena?.mine case final ArenaPlayer mine)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: Text(context.l10n.socialLevelName(mine.level.level, mine.level.name(context.l10n)),
                    style: IosType.subheadline.semibold.copyWith(color: palette.secondaryText)),
              ),
            ),
          SettingsGroup(
            header: context.l10n.socialProfileName,
            footer: context.l10n.socialRegisterNameLength,
            hasLeading: false,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
                child: CupertinoTextField.borderless(
                  controller: _name,
                  maxLength: 24,
                  onChanged: (_) => setState(() {}),
                  style: IosType.body.copyWith(color: palette.onSurface),
                ),
              ),
            ],
          ),
          SettingsGroup(
            header: context.l10n.socialProfileTitleHeader,
            hasLeading: false,
            children: [
              SettingsRow(
                title: context.l10n.socialProfileTitleNone,
                chevron: false,
                trailing: _title == null ? Icon(CupertinoIcons.checkmark_alt, color: palette.primary) : null,
                onTap: () => setState(() => _title = null),
              ),
              for (final t in titles)
                SettingsRow(
                  title: '${t.kind.emoji} ${t.displayName(context.l10n)}',
                  chevron: false,
                  trailing: _title == t.label ? Icon(CupertinoIcons.checkmark_alt, color: palette.primary) : null,
                  onTap: () => setState(() => _title = t.label),
                ),
            ],
          ),
          SettingsGroup(
            header: context.l10n.socialAlertsHeader,
            footer: '${context.l10n.socialAlertsFooter} ${context.l10n.socialAlertsFooterWhen}',
            hasLeading: false,
            children: [
              SettingsSwitchRow(title: context.l10n.socialAlertsOvertake, value: overtake, onChanged: (on) => setAlert(SocialKeys.alertsOvertake, on)),
              SettingsSwitchRow(title: context.l10n.socialAlertsSocial, value: social, onChanged: (on) => setAlert(SocialKeys.alertsSocial, on)),
            ],
          ),
          SettingsGroup(
            footer: '${context.l10n.socialResetFooter} ${context.l10n.socialResetFooterDetail}',
            hasLeading: false,
            children: [
              CupertinoButton(
                onPressed: _confirmReset,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(context.l10n.socialResetPlayer, style: const TextStyle(color: CupertinoColors.destructiveRed)),
                ),
              ),
            ],
          ),
        ]),
      ),
    );
  }
}

/// A round picture with a camera badge; picks a photo and turns it into a 512 px JPEG.
class AvatarPicker extends ConsumerWidget {
  const AvatarPicker({super.key, required this.name, this.currentUrl, required this.picked, required this.onPicked});
  final String name;
  final String? currentUrl;
  final Uint8List? picked;
  final void Function(Uint8List bytes) onPicked;

  static const size = 96.0;
  static const maxSide = 512;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final picker = ref.watch(socialImagePickerProvider);
    final codec = ref.watch(socialImageCodecProvider);
    final enabled = picker.isAvailable && codec.isAvailable;
    final bytes = picked;
    return Semantics(
      button: true,
      label: context.l10n.socialChooseAvatar,
      child: GestureDetector(
        onTap: !enabled
            ? null
            : () async {
                final image = await picker.pick();
                if (image == null) return;
                final jpeg = await codec.jpeg(image, maxWidth: maxSide, maxHeight: maxSide, quality: 80);
                if (jpeg != null) onPicked(jpeg);
              },
        child: Stack(children: [
          if (bytes != null)
            ClipOval(child: Image.memory(bytes, width: size, height: size, fit: BoxFit.cover))
          else
            FriendsAvatar(name: name.isEmpty ? '?' : name, url: currentUrl, size: size, color: palette.primary),
          if (enabled)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.primary,
                  border: Border.all(color: palette.background, width: 2),
                ),
                child: Icon(CupertinoIcons.camera_fill, size: 13, color: palette.onPrimary),
              ),
            ),
        ]),
      ),
    );
  }
}

/// What the Friends build adds to the Library and Settings: the Arena card, the toolbar trophy, the switches and
/// the settings row (iOS `ArenaLibraryCard.swift`, `FriendsSocialFeatures.swift`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/primary_button.dart';
import '../../features/settings/widgets/settings_group.dart';
import '../../l10n/l10n.dart';
import '../core/arena_snapshot.dart';
import '../state/friends_store.dart';
import '../state/social_providers.dart';
import '../state/social_stores.dart';
import 'arena_widgets.dart';
import 'suggestions_ui.dart';

/// The Arena on the Library's overview: the face-off, the tug of war, the running challenge and today's quests.
class ArenaLibraryCard extends ConsumerStatefulWidget {
  const ArenaLibraryCard({super.key});

  @override
  ConsumerState<ArenaLibraryCard> createState() => _ArenaLibraryCardState();
}

class _ArenaLibraryCardState extends ConsumerState<ArenaLibraryCard> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final store = ref.read(friendsStoreProvider.notifier);
      await store.start();
      await store.loadArena();
      await ref.read(suggestionsProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(friendsStoreProvider);
    ref.watch(suggestionsProvider);
    final arena = state.arena;
    if (!state.isPlaying || arena == null) return const SizedBox.shrink();
    final suggestions = ref.read(suggestionsProvider.notifier).badge;
    final onScreen = ref.read(friendsStoreProvider.notifier).arenaOnScreen;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Semantics(
        button: true,
        hint: context.l10n.socialOpensArena,
        child: PressableScale(
          onPressed: () => context.push('/library/arena'),
          child: Stack(children: [
            LayoutBuilder(builder: (context, box) => _card(context, arena, compact: box.maxWidth < 350, suggestions: suggestions)),
            if (!onScreen) const Positioned.fill(child: ArenaCelebrationOverlay(fullScreen: false)),
            if (suggestions > 0)
              Positioned(left: 0, right: 0, bottom: 12, child: Center(child: SuggestionsChip(count: suggestions))),
          ]),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, ArenaSnapshot arena, {required bool compact, required int suggestions}) {
    final palette = context.palette;
    final rivalry = arena.rivalry;
    final active = arena.active.firstOrNull;
    return ArenaPanel(
      left: ArenaColors.player(arena, arena.me, palette),
      right: rivalry == null ? ArenaColors.orange : ArenaColors.player(arena, rivalry.rival, palette),
      padding: EdgeInsets.all(compact ? 12 : 14),
      child: Column(children: [
        Row(children: [
          const Text('⚔️', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 6),
          Text(context.l10n.socialArenaTitle.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
          const SizedBox(width: 6),
          Text('· ${arena.season.shortName(context.l10n).toUpperCase()}',
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: Color(0x8CFFFFFF))),
          const Spacer(),
          if (arena.todayPlace case final int place) PlacePill(place: place),
          const SizedBox(width: 6),
          const Icon(CupertinoIcons.chevron_right, size: 12, color: Color(0x80FFFFFF)),
        ]),
        const SizedBox(height: 10),
        ArenaFaceOff(arena: arena, avatarSize: compact ? 38 : 44, compact: true),
        const SizedBox(height: 10),
        ArenaTugOfWar(arena: arena, height: 10, compactHeadline: true),
        if (active != null) ...[const SizedBox(height: 10), ArenaChallengeChip(arena: arena, standing: active)],
        if (arena.quests.isNotEmpty) ...[const SizedBox(height: 10), QuestPillRow(arena: arena)],
        if (suggestions > 0) const SizedBox(height: SuggestionsChip.height + 10),
      ]),
    );
  }
}

/// The library toolbar's trophy, with today's place.
class ArenaToolbarButton extends ConsumerWidget {
  const ArenaToolbarButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(friendsStoreProvider);
    final place = state.isPlaying ? state.arena?.todayPlace : null;
    return Semantics(
      label: context.l10n.socialArenaTitle,
      value: place == null ? '' : context.l10n.socialPlaceTodayValue(place),
      button: true,
      child: GestureDetector(
        onTap: () => context.push('/library/arena'),
        child: Stack(clipBehavior: Clip.none, children: [
          Icon(CupertinoIcons.rosette, color: palette.primary),
          if (place != null)
            Positioned(
              right: -10,
              top: -7,
              child: Container(
                constraints: const BoxConstraints(minHeight: 15),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: place == 1 ? ArenaColors.gold : palette.primary, borderRadius: BorderRadius.circular(10)),
                child: Text('#$place',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: place == 1 ? const Color(0xFF000000) : palette.onPrimary)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Settings → Library: what the Library home shows from the Arena and Cards.
class LibraryHomeSettingsSection extends ConsumerWidget {
  const LibraryHomeSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget toggle(String title, SettingKey<bool> key) => SettingsSwitchRow(
          title: title,
          value: ref.watch(boolSettingProvider(key)),
          onChanged: (on) => unawaited(ref.read(boolSettingProvider(key).notifier).set(on)),
        );
    return SettingsGroup(
      header: context.l10n.socialLibrarySettingsHeader,
      footer: '${context.l10n.socialLibrarySettingsDeviceOnly} '
          '${context.l10n.socialLibrarySettingsCardsRow(context.l10n.socialShowCardsOnLibrary)} '
          '${context.l10n.socialLibrarySettingsArenaAccess}',
      hasLeading: false,
      children: [
        toggle(context.l10n.socialShowArenaOnLibrary, SocialKeys.showsArena),
        toggle(context.l10n.socialShowCardsOnLibrary, SocialKeys.showsCardsSection),
        toggle(context.l10n.socialShowCardsButtonOnLibrary, SocialKeys.showsCardsButton),
      ],
    );
  }
}

/// The main settings list's row into the Arena.
class ArenaSettingsRow extends StatelessWidget {
  const ArenaSettingsRow({super.key});

  @override
  Widget build(BuildContext context) => SettingsRow(
        title: context.l10n.socialArenaTitle,
        subtitle: context.l10n.socialSettingsRowSubtitle,
        icon: CupertinoIcons.rosette,
        color: ArenaColors.orange,
        onTap: () => context.push('/settings/arena'),
      );
}

/// The Arena card in the sections editor: two faces across a "VS" over a tug-of-war bar, on the dark panel.
class ArenaSectionIllustration extends StatelessWidget {
  const ArenaSectionIllustration({super.key, required this.large});
  final bool large;

  @override
  Widget build(BuildContext context) {
    final mine = ArenaColors.vivid(context.palette.primary);
    final dot = large ? 12.0 : 7.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 10 : 5, vertical: large ? 4 : 3),
      decoration: BoxDecoration(color: arenaNight, borderRadius: BorderRadius.circular(large ? 8 : 5)),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(children: [
          Container(width: dot, height: dot, decoration: BoxDecoration(shape: BoxShape.circle, color: mine)),
          const Spacer(),
          Text('VS', style: TextStyle(fontSize: large ? 7 : 4, fontWeight: FontWeight.w900, color: ArenaColors.orange)),
          const Spacer(),
          Container(width: dot, height: dot, decoration: const BoxDecoration(shape: BoxShape.circle, color: ArenaColors.orange)),
        ]),
        SizedBox(height: large ? 4 : 2),
        SizedBox(
          height: large ? 3 : 2,
          child: Row(children: [
            Expanded(child: DecoratedBox(decoration: BoxDecoration(color: mine, borderRadius: BorderRadius.circular(3)))),
            SizedBox(
              width: large ? 30 : 12,
              child: DecoratedBox(decoration: BoxDecoration(color: ArenaColors.orange, borderRadius: BorderRadius.circular(3))),
            ),
          ]),
        ),
      ]),
    );
  }
}

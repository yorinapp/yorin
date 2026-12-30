/// The weekly recaps: the recap itself drawn with fixed colours (so a shared image looks the same everywhere), its
/// Share button, the latest week on the Arena, the list of every finished week and one week full size (iOS
/// `ArenaRecapViews.swift`).
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/large_title_page.dart';
import '../../design/widgets/states.dart';
import '../../features/habits/recap_share.dart' show imageSharerProvider, shareFileName;
import '../../l10n/l10n.dart';
import '../core/arena_snapshot.dart';
import '../state/friends_store.dart';
import 'arena_widgets.dart';

const _you = Color(0xFF8B5CF6);
const _rival = Color(0xFFFF6B6B);
const _gold = Color(0xFFF5C542);
const _white = Color(0xFFFFFFFF);

Color _a(double opacity) => _white.withValues(alpha: opacity);

/// The recap itself, drawn with fixed colours.
class WeekRecapContent extends StatelessWidget {
  const WeekRecapContent({super.key, required this.recap});
  final WeekRecap recap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DefaultTextStyle.merge(
      style: const TextStyle(color: _white),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2A1B4D), Color(0xFF14102A)],
          ),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _header(l10n),
          const SizedBox(height: 14),
          Text(
            recap.headline(l10n),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: recap.winner == null ? _white : _gold),
          ),
          const SizedBox(height: 14),
          _totals(l10n),
          const SizedBox(height: 14),
          _challengeResult(l10n),
          const SizedBox(height: 14),
          _highlights(l10n),
        ]),
      ),
    );
  }

  Widget _header(L10n l10n) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(recap.title(l10n).toUpperCase(),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: _a(0.7))),
            const SizedBox(height: 2),
            Text('${recap.challenge.emoji} ${recap.challenge.title}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(recap.dateRange(l10n), style: TextStyle(fontSize: 12, color: _a(0.7))),
          ]),
        ),
        const Text('📊', style: TextStyle(fontSize: 30)),
      ]);

  Color _color(String id) => id == recap.me ? _you : _rival;

  Widget _totals(L10n l10n) => Row(children: [
        for (final (i, player) in recap.players.take(3).indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: _a(0.08), borderRadius: BorderRadius.circular(16)),
              child: Column(children: [
                Stack(clipBehavior: Clip.none, children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: _color(player.id)),
                    child: Text(
                      player.name.isEmpty ? '' : String.fromCharCode(player.name.runes.first).toUpperCase(),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                  ),
                  if (recap.winner == player.id)
                    const Positioned(right: -8, top: -10, child: Text('👑', style: TextStyle(fontSize: 12))),
                ]),
                const SizedBox(height: 6),
                Text(recap.name(l10n, player.id),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                _stat('${player.chapters}', l10n.socialRecapUnitChapters),
                const SizedBox(height: 6),
                _stat('${player.minutes}', l10n.socialRecapUnitMinutes),
                const SizedBox(height: 6),
                _stat('${player.xp}', l10n.socialRecapUnitXp),
              ]),
            ),
          ),
        ],
      ]);

  Widget _stat(String value, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: IosType.subheadline.copyWith(fontWeight: FontWeight.w800).tabular),
        const SizedBox(width: 3),
        Text(label, style: TextStyle(fontSize: 11, color: _a(0.7))),
      ]);

  Widget _challengeResult(L10n l10n) {
    final winners = (recap.challengeWinners.toList()..sort()).map((id) => recap.name(l10n, id)).toList();
    final result = switch (winners.length) {
      0 => l10n.socialRecapNobodyWon,
      1 => l10n.socialRecapOneWon(winners.first),
      _ => l10n.socialRecapSharedIt(winners.join(' & ')),
    };
    final scores = recap.scores.map((s) => '${recap.name(l10n, s.userId)} ${recap.challenge.format(s.score)}');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l10n.socialRecapChallengeLine(result), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      Text(scores.join(' · '), style: TextStyle(fontSize: 12, color: _a(0.75))),
    ]);
  }

  Widget _highlights(L10n l10n) {
    Widget line(String emoji, String text) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(emoji, style: const TextStyle(fontSize: 12)),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(l10n.socialRecapHighlights, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1, color: _a(0.6))),
      for (final player in recap.players.take(3)) ...[
        if (player.bestDay case final best?)
          line('📅', l10n.socialRecapBestDayLine(recap.name(l10n, player.id), WeekRecap.bestDayText(l10n, best))),
        if (player.topSeries case final top?)
          line('📚', l10n.socialRecapTopSeriesLine(recap.name(l10n, player.id), top.title, '${top.chapters}')),
        if (player.bet case final bet?)
          line(
            '🎲',
            bet >= 0
                ? l10n.socialRecapBetWonLine(recap.name(l10n, player.id), '+${bet.abs()} XP')
                : l10n.socialRecapBetLostLine(recap.name(l10n, player.id), '−${bet.abs()} XP'),
          ),
      ],
      for (final change in recap.genreChanges) line('⚔️', recap.text(l10n, change)),
      line('🔄', l10n.socialRecapLeadChangesLine(recap.leadChanges)),
    ]);
  }
}

/// Share button that renders the recap as an image (3x, 380 wide, as iOS's `ImageRenderer`).
class WeekRecapShareButton extends ConsumerWidget {
  const WeekRecapShareButton({super.key, required this.recap});
  final WeekRecap recap;

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final sharer = ref.read(imageSharerProvider);
    final png = await _render(context);
    if (png == null) return;
    await sharer.share(png, name: shareFileName(recap.title(l10n)), text: recap.title(l10n));
  }

  Future<Uint8List?> _render(BuildContext context) async {
    final overlay = Overlay.of(context, rootOverlay: true);
    final key = GlobalKey();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -2000,
        top: 0,
        width: 380,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: RepaintBoundary(key: key, child: WeekRecapContent(recap: recap)),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);
    try {
      await WidgetsBinding.instance.endOfFrame;
      await WidgetsBinding.instance.endOfFrame;
      final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      entry.remove();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        onPressed: () => _share(context, ref),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(CupertinoIcons.share, size: 18),
          const SizedBox(width: 6),
          Text(context.l10n.socialRecapShare, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// The latest week's recap on the Arena, for 7 days after it ended.
class ArenaRecapCard extends StatelessWidget {
  const ArenaRecapCard({super.key, required this.arena, required this.recap});
  final ArenaSnapshot arena;
  final WeekRecap recap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArenaSectionTitle(recap.title(context.l10n), icon: CupertinoIcons.calendar_badge_plus),
      const SizedBox(height: 10),
      WeekRecapContent(recap: recap),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Row(children: [
          DefaultTextStyle.merge(style: TextStyle(color: palette.primary), child: WeekRecapShareButton(recap: recap)),
          const Spacer(),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            onPressed: () => context.push('${socialBase(context)}/arena/recaps'),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(CupertinoIcons.clock, size: 18),
              const SizedBox(width: 6),
              Text(context.l10n.socialRecapAll, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

/// Every finished week, newest first.
class ArenaRecapsScreen extends ConsumerWidget {
  const ArenaRecapsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recaps = ref.watch(friendsStoreProvider.select((s) => s.arena?.recaps)) ?? const <WeekRecap>[];
    final palette = context.palette;
    return InlineTitlePage(
      title: context.l10n.socialRecapsTitle,
      child: recaps.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Text(context.l10n.socialRecapsEmpty, style: IosType.body.copyWith(color: palette.secondaryText)),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: recaps.length,
              separatorBuilder: (_, _) => Container(height: 0.5, margin: const EdgeInsets.only(left: 16), color: palette.separator),
              itemBuilder: (context, i) {
                final recap = recaps[i];
                return CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  onPressed: () => context.push('${socialBase(context)}/arena/recaps/${recap.id}'),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${recap.challenge.emoji} ${recap.title(context.l10n)}',
                            style: IosType.headline.copyWith(color: palette.onSurface)),
                        const SizedBox(height: 3),
                        Text('${recap.challenge.title} · ${recap.dateRange(context.l10n)}',
                            style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                        const SizedBox(height: 3),
                        Text(recap.headline(context.l10n), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      ]),
                    ),
                    Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText),
                  ]),
                );
              },
            ),
    );
  }
}

/// One week's recap, full size, with Share.
class ArenaRecapDetailScreen extends ConsumerWidget {
  const ArenaRecapDetailScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recap = ref.watch(friendsStoreProvider.select((s) => s.arena?.recap(id)));
    if (recap == null) {
      return InlineTitlePage(
        title: '',
        child: EmptyStateView(icon: CupertinoIcons.calendar_badge_minus, title: context.l10n.socialRecapNotFound),
      );
    }
    return InlineTitlePage(
      title: recap.title(context.l10n),
      trailing: WeekRecapShareButton(recap: recap),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: WeekRecapContent(recap: recap))),
      ),
    );
  }
}

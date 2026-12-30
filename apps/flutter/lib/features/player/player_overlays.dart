import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/widgets/yorin_menu.dart';

import '../../design/haptics.dart';
import '../../design/widgets/ios_type.dart';
import '../../domain/media/media.dart';
import '../../player/dead_end_reason.dart';
import '../../player/player_logic.dart';
import '../../player/player_model.dart';
import '../../player/playback_session.dart';
import 'player_episodes.dart';
import 'player_gestures.dart';
import 'player_glass.dart';
import 'player_widgets.dart';
import '../../l10n/l10n.dart';

/// What floats over the video regardless of the controls: the skip and next pills, the up-next card, the resume pill
/// and toasts (iOS `PlayerOverlays`).
class PlayerOverlays extends StatelessWidget {
  const PlayerOverlays({super.key, required this.model, required this.landscape});

  final PlayerModel model;
  final bool landscape;

  /// Above the bottom bar while it shows. In portrait the bar is the time row over the seek bar, so the pill has to
  /// clear all of it or it covers the full screen button.
  double get _bottomInset {
    if (!model.controlsVisible) return landscape ? 28 : 12;
    return landscape ? 120 : 88;
  }

  @override
  Widget build(BuildContext context) {
    final undo = model.skipUndo;
    final toast = model.toast;
    final topPadding = landscape ? 70.0 : 50.0;
    return Stack(fit: StackFit.expand, children: [
      Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.only(top: topPadding),
          child: _fade(
            undo != null
                ? _skipUndoToast(undo)
                : model.failover != null
                    ? _failoverLine(model.failover!)
                    : toast != null
                    ? PlayerToast(key: ValueKey(toast), message: toast)
                    : null,
          ),
        ),
      ),
      Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(landscape ? 28 : 12, 0, landscape ? 28 : 12, _bottomInset),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (model.resumedAtMs case final resumed?) _resumePill(resumed),
            const Spacer(),
            _trailingPill(),
          ]),
        ),
      ),
      if (model.torrentLoadingLine case final line?)
        // Under the spinner while a torrent opens, with the controls shown or not.
        IgnorePointer(
          child: Center(
            child: Transform.translate(
              offset: Offset(0, landscape ? 64 : 72),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  key: const Key('player.torrentLoading'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: ShapeDecoration(color: const Color(0x73000000), shape: const StadiumBorder()),
                  child: Text(
                    line,
                    textAlign: TextAlign.center,
                    style: playerText(IosType.footnote, weight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
        ),
      if (model.cellularPrompt case final prompt?) Center(child: _CellularCard(model: model, prompt: prompt)),
      if (model.upNextCountdown case final seconds?)
        if (model.nextEpisode case final next?) Center(child: _UpNextCard(model: model, next: next, seconds: seconds)),
    ]);
  }

  Widget _fade(Widget? child) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: child ?? const SizedBox.shrink(key: ValueKey('none')),
      );

  /// "A couldn't play E5 · Playing from B instead", with Change (closes the player and opens the sources).
  Widget _failoverLine(SourceFailover failover) => PlayerGlass(
        key: const ValueKey('failover'),
        tint: 0.55,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          Flexible(
            child: Text(
              currentL10n().mediaSourceFailover(failover.from, failover.episode, failover.to),
              style: playerText(IosType.subheadline),
            ),
          ),
          GestureDetector(
            key: const Key('player.failover.change'),
            behavior: HitTestBehavior.opaque,
            onTap: model.changeSource,
            child: Text(
              currentL10n().mediaSourceChange,
              style: const TextStyle(color: Color(0xFFFFD60A), fontSize: 15, fontWeight: FontWeight.w700, decoration: TextDecoration.none),
            ),
          ),
        ]),
      );

  /// "Skipped intro - Undo" after an automatic skip.
  Widget _skipUndoToast(SkipUndo undo) => PlayerGlass(
        key: const ValueKey('undo'),
        tint: 0.55,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            const Icon(CupertinoIcons.forward_fill, size: 14, color: playerWhite),
            Text(undo.message, style: playerText(IosType.subheadline)),
          ]),
          GestureDetector(
            key: const Key('player.skip.undo'),
            behavior: HitTestBehavior.opaque,
            onTap: model.undoSkip,
            child: Text(currentL10n().mediaUndo, style: const TextStyle(color: Color(0xFFFFD60A), fontSize: 15, fontWeight: FontWeight.w700, decoration: TextDecoration.none)),
          ),
        ]),
      );

  Widget _resumePill(int position) => PlayerGlass(
        key: const Key('player.resumed'),
        tint: 0.5,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
          Text(currentL10n().mediaResumedAt(PlayerGestureMath.time(position)), style: playerText(IosType.footnote, opacity: 0.85)),
          GestureDetector(
            onTap: model.startOver,
            child: Text(currentL10n().mediaStartOver, style: playerText(IosType.footnote, weight: FontWeight.w600)),
          ),
        ]),
      );

  Widget _trailingPill() {
    final segment = model.skipPill;
    if (segment != null) {
      return _pill(SkipLogic.label(segment.type), CupertinoIcons.forward_fill, model.skipCurrentSegment, const Key('player.skip'));
    }
    if (model.showNextPill && model.nextEpisode != null) {
      return _pill('Next episode', CupertinoIcons.forward_end_fill, model.playUpNextNow, const Key('player.next'));
    }
    return const SizedBox.shrink();
  }

  Widget _pill(String title, IconData icon, VoidCallback onTap, Key key) => GestureDetector(
        key: key,
        onTap: () {
          Haptics.play(HapticEvent.press);
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: playerWhite,
            borderRadius: BorderRadius.circular(100),
            boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            Icon(icon, size: 14, color: const Color(0xFF000000)),
            Text(title, style: const TextStyle(color: Color(0xFF000000), fontSize: 15, fontWeight: FontWeight.w600, decoration: TextDecoration.none)),
          ]),
        ),
      );
}

/// "Up next in 5" with the next episode's still, Play now and Cancel.
class _UpNextCard extends StatelessWidget {
  const _UpNextCard({required this.model, required this.next, required this.seconds});

  final PlayerModel model;
  final PlayerEpisode next;
  final int seconds;

  @override
  Widget build(BuildContext context) => PlayerCard(
        radius: 20,
        padding: const EdgeInsets.all(14),
        maxWidth: 420,
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 14, children: [
          PlayerEpisodeStill(episode: next, width: 150, artwork: model.session.artworkUrl),
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 6, children: [
              Text(context.l10n.mediaUpNextIn(seconds), style: playerText(IosType.caption, opacity: 0.7, weight: FontWeight.w600, tabular: true)),
              Text(next.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: playerText(IosType.subheadline, weight: FontWeight.w600)),
              Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                KeyedSubtree(key: const Key('player.upnext.play'), child: PlayerFilledButton(title: context.l10n.mediaPlayNow, compact: true, onTap: model.playUpNextNow)),
                KeyedSubtree(key: const Key('player.upnext.cancel'), child: PlayerPlainButton(title: context.l10n.commonCancel, compact: true, onTap: model.cancelUpNext)),
              ]),
            ]),
          ),
        ]),
      );
}

/// "Stream on cellular?" before anything loads, per Settings > Watching.
class _CellularCard extends StatelessWidget {
  const _CellularCard({required this.model, required this.prompt});

  final PlayerModel model;
  final CellularPrompt prompt;

  @override
  Widget build(BuildContext context) => PlayerCard(
        key: const Key('player.cellular'),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
          const Icon(CupertinoIcons.antenna_radiowaves_left_right, size: 28, color: playerWhite),
          Text(context.l10n.mediaOnCellular, style: playerText(IosType.headline)),
          Text(
            context.l10n.mediaCellularUsesData(prompt.episode.shortLabel),
            textAlign: TextAlign.center,
            style: playerText(IosType.footnote, opacity: 0.75),
          ),
          Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
            PlayerFilledButton(title: context.l10n.mediaStream, onTap: () => model.answerCellular(allow: true)),
            PlayerPlainButton(title: context.l10n.mediaNotNow, onTap: () => model.answerCellular(allow: false)),
          ]),
        ]),
      );
}

/// When nothing would play: what happened, and the ways out.
class PlayerDeadEndCard extends StatelessWidget {
  const PlayerDeadEndCard({super.key, required this.model, required this.onClose});

  final PlayerModel model;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final external = model.externalStreams.firstOrNull;
    // Sized to its content: the player centres it on the video and lets it spill over the watch page below a 16:9
    // portrait frame (iOS gives the video row `.zIndex(1)` and doesn't clip it).
    // In a short player (the title page's strip) the card scrolls and drops its icon rather than squeezing the
    // buttons to nothing (Android `DeadEndCard`).
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 300;
        final raw = model.failureRaw;
        final reason = raw == null ? null : DeadEndReason.describe(raw);
        final l10n = context.l10n;
        final sentence = switch (reason) {
          DeadEndReason.notVideo => l10n.mediaErrorNotVideo,
          DeadEndReason.refused => l10n.mediaErrorRefused,
          DeadEndReason.format => l10n.mediaErrorFormat,
          DeadEndReason.network => l10n.mediaErrorNetwork,
          DeadEndReason.decoder => l10n.mediaErrorDecoder,
          null => null,
        };
        final detail = raw ?? model.failureMessage;
        final gap = compact ? 8.0 : 12.0;
        return PlayerCard(
          key: const Key('player.deadend'),
          padding: EdgeInsets.all(compact ? 14 : 22),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.hasBoundedHeight ? constraints.maxHeight : double.infinity),
            child: SingleChildScrollView(
              key: const Key('player.deadend.scroll'),
              child: Column(mainAxisSize: MainAxisSize.min, spacing: gap, children: [
                if (!compact) const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 30, color: Color(0xFFFFD60A)),
                Text(l10n.mediaCantPlayEpisode, textAlign: TextAlign.center, style: playerText(IosType.headline)),
                if (model.failureTried > 0)
                  Text(l10n.mediaDeadEndTried(model.failureTried), textAlign: TextAlign.center, style: playerText(IosType.footnote, opacity: 0.75)),
                if (sentence != null) Text(sentence, textAlign: TextAlign.center, style: playerText(IosType.subheadline)),
                if (detail != null)
                  Text(
                    sentence != null ? detail : l10n.mediaDeadEndLast(detail),
                    key: const Key('player.deadend.detail'),
                    textAlign: TextAlign.center,
                    style: playerText(IosType.caption2, opacity: 0.5),
                  ),
                Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                  PlayerFilledButton(title: l10n.mediaTryAgain, onTap: model.retry),
                  if (model.streams.length > 1)
                    KeyedSubtree(
                      key: const Key('player.deadend.sources'),
                      child: PlayerPlainButton(title: l10n.mediaChooseAnotherSource, onTap: () => model.openSheet(PlayerSheet.sources)),
                    ),
                ]),
                Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [
                  if (external != null) _OpenInButton(model: model, stream: external),
                  PlayerPlainButton(title: l10n.commonClose, onTap: onClose),
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// "Open in VLC / Infuse / Outplayer" for a stream the engine can't play.
class _OpenInButton extends StatelessWidget {
  const _OpenInButton({required this.model, required this.stream});

  final PlayerModel model;
  final MediaStream stream;

  @override
  Widget build(BuildContext context) => PlayerPlainButton(title: context.l10n.mediaOpenInEllipsis, onTap: () => showPlayerExternalMenu(context, model, stream));
}

/// The menu behind "Open in ..." (iOS `PlayerExternalMenu`): "Open in VLC / Infuse / Outplayer", or a line saying
/// why the stream can't be handed over.
void showPlayerExternalMenu(BuildContext context, PlayerModel model, MediaStream stream) {
  final canHandOver = ExternalPlayer.canHandOver(stream);
  showYorinMenu(context, [
    if (canHandOver)
      for (final player in ExternalPlayer.values)
        YorinMenuAction(
          label: context.l10n.mediaOpenInApp(player.title),
          icon: CupertinoIcons.arrow_up_right_square,
          symbol: 'arrow.up.forward.app',
          onTap: () => model.openExternally(stream, player),
        )
    else
      YorinMenuAction(label: context.l10n.mediaNeedsRequestHeaders, disabled: true, onTap: () {}),
  ]);
}

/// While locked: nothing but an unlock button, shown for a moment after a tap.
class PlayerLockOverlay extends StatelessWidget {
  const PlayerLockOverlay({super.key, required this.model, required this.hud});

  final PlayerModel model;
  final PlayerGestureHud hud;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: hud,
        builder: (context, _) => Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: hud.lockHint
                ? GestureDetector(
                    key: const Key('player.unlock'),
                    onTap: () {
                      model.toggleLock();
                      hud.update(() => hud.lockHint = false);
                      Haptics.play(HapticEvent.toggle);
                    },
                    child: PlayerGlass(
                      tint: 0.5,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                      child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                        const Icon(CupertinoIcons.lock_fill, size: 15, color: playerWhite),
                        Text(context.l10n.mediaUnlock, style: playerText(IosType.subheadline, weight: FontWeight.w600)),
                      ]),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      );
}

/// The chips under a media's actions (`MediaTrackingStrip`): one per linked tracker with its status, progress,
/// score and sync state, a "Track" chip when nothing is linked, and the catch-up card when a tracker is further
/// along. Tapping a chip opens the tracking sheet; a failed one asks what to do.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import 'media_track_rules.dart';
import 'media_track_toasts.dart';
import 'media_tracking_manager.dart';
import 'media_tracking_providers.dart';
import 'media_tracking_settings.dart';
import 'media_tracking_sheet.dart';
import 'tracker_logins.dart';
import 'tracker_models.dart';
import 'tracker_scope.dart';
import 'tracker_widgets.dart';
import '../../l10n/l10n.dart';

class MediaTrackingStrip extends ConsumerStatefulWidget {
  const MediaTrackingStrip({super.key, required this.mediaId, required this.title, this.onEpisodesChanged});

  final int mediaId;
  final String title;

  /// Called after "Mark watched" marked episodes, so the episode list reloads.
  final VoidCallback? onEpisodesChanged;

  /// "Watching · 3/12 · ★8", "Completed · S1E5", "Plan to watch".
  static String chipText(MediaTrackRecord track, {MediaKind kind = MediaKind.anime, String? scoreLabel}) {
    final tracker = track.tracker ?? MediaTracker.aniList;
    final parts = <String>[track.animeStatus.title(tracker)];
    switch (kind) {
      case MediaKind.movie:
        break;
      case MediaKind.tv:
        final label = TvEpisodeCode.label(track.progress);
        if (label != null) parts.add(label);
      case MediaKind.anime:
      case MediaKind.other:
        parts.add(track.totalEpisodes > 0 ? '${track.progress}/${track.totalEpisodes}' : '${track.progress}');
    }
    if (scoreLabel != null) parts.add(scoreLabel);
    return parts.join(' · ');
  }

  static String spoken(MediaTrackSyncState state) => switch (state) {
        SyncedState() => currentL10n().mediaSyncStateSynced,
        SyncingState() => currentL10n().mediaSyncStateSyncing,
        QueuedState() => currentL10n().mediaSyncStateWaiting,
        FailedState() => currentL10n().mediaSyncStateFailed,
      };

  @override
  ConsumerState<MediaTrackingStrip> createState() => _MediaTrackingStripState();
}

class _MediaTrackingStripState extends ConsumerState<MediaTrackingStrip> {
  bool _binding = false;
  MediaTrackingManager? _listening;

  @override
  void initState() {
    super.initState();
    Future(() async {
      final manager = await ref.read(mediaTrackingProvider.future);
      if (!mounted) return;
      _listening = manager;
      manager.sheetRequest.addListener(_onSheetRequest);
      _onSheetRequest();
      await manager.pull(widget.mediaId, interactive: true);
    });
  }

  @override
  void dispose() {
    _listening?.sheetRequest.removeListener(_onSheetRequest);
    super.dispose();
  }

  void _onSheetRequest() {
    final manager = ref.read(mediaTrackingManagerProvider);
    if (manager == null || !mounted || manager.sheetRequest.value != widget.mediaId) return;
    manager.sheetRequest.value = null;
    _openSheet();
  }

  Future<void> _openSheet() {
    final manager = ref.read(mediaTrackingManagerProvider);
    return showMediaTrackingSheet(
      context,
      mediaId: widget.mediaId,
      title: widget.title,
      kind: manager?.kind(widget.mediaId) ?? MediaKind.anime,
    );
  }

  Future<void> _addTracking(MediaTrackingManager manager) async {
    final kind = manager.kind(widget.mediaId);
    if (manager.loggedInTrackers(kind).isEmpty) {
      await _openSheet();
      return;
    }
    setState(() => _binding = true);
    final bound = await manager.autoBind(widget.mediaId);
    if (!mounted) return;
    setState(() => _binding = false);
    if (bound.isEmpty) {
      await _openSheet();
    } else {
      manager.toasts.show(context.l10n.mediaTrackingOn(bound.map((t) => t.title).join(' & ')), style: MediaTrackToastStyle.success);
    }
  }

  Future<void> _failedChip(MediaTrackingManager manager, MediaTrackRecord track) async {
    final state = manager.state(widget.mediaId, track.trackerId);
    final needsLogin = state is FailedState && state.needsLogin;
    final choice = await showActionSheet(
      context,
      title: context.l10n.mediaTrackerDidNotUpdate(track.tracker?.title ?? context.l10n.mediaTrackerFallback),
      message: state is FailedState ? state.message : null,
      actions: [
        if (needsLogin) (context.l10n.mediaLogInAgain, false),
        (context.l10n.commonRetry, false),
        (context.l10n.mediaOpenTracking, false),
      ],
    );
    if (choice == null || !mounted) return;
    final labels = [if (needsLogin) 'login', 'retry', 'open'];
    switch (labels[choice]) {
      case 'login':
        openMediaTrackingSettings(context);
      case 'retry':
        await manager.retry(widget.mediaId, track.trackerId);
      default:
        await _openSheet();
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(mediaTrackingManagerProvider);
    ref.watch(mediaTrackingRevisionProvider);
    if (manager == null) return const SizedBox.shrink();
    final tracks = ref.watch(mediaTracksProvider(widget.mediaId));
    final offer = ref.watch(mediaCatchUpOfferProvider(widget.mediaId));
    final kind = manager.kind(widget.mediaId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (offer != null) _CatchUpCard(manager: manager, mediaId: widget.mediaId, offer: offer, onChanged: widget.onEpisodesChanged),
        if (offer != null) const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            children: [
              for (final track in tracks) ...[
                _Chip(
                  track: track,
                  kind: kind,
                  manager: manager,
                  mediaId: widget.mediaId,
                  onTap: (state) => state is FailedState ? _failedChip(manager, track) : _openSheet(),
                ),
                const SizedBox(width: 8),
              ],
              if (tracks.isEmpty) _AddChip(binding: _binding, onTap: () => _addTracking(manager)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Chip extends ConsumerWidget {
  const _Chip({required this.track, required this.kind, required this.manager, required this.mediaId, required this.onTap});

  final MediaTrackRecord track;
  final MediaKind kind;
  final MediaTrackingManager manager;
  final int mediaId;
  final void Function(MediaTrackSyncState state) onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final tracker = track.tracker ?? MediaTracker.aniList;
    final state = ref.watch(mediaTrackSyncStateProvider((mediaId: mediaId, trackerId: track.trackerId)));
    final scoreLabel = MediaTrackRules.scoreLabel(track.score, tracker, ref.watch(trackerLoginsProvider).aniListScoreFormat);
    final text = MediaTrackingStrip.chipText(track, kind: kind, scoreLabel: scoreLabel);
    final plain = MediaTrackingStrip.chipText(track, kind: kind);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '${tracker.title}: $plain, ${MediaTrackingStrip.spoken(state)}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(state),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: ShapeDecoration(
            color: palette.onSurface.withValues(alpha: 0.07),
            shape: StadiumBorder(
              side: state is FailedState
                  ? BorderSide(color: CupertinoColors.systemRed.withValues(alpha: 0.7))
                  : BorderSide.none,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: ShapeDecoration(color: Color(tracker.logoColor), shape: const StadiumBorder()),
                child: Text(
                  tracker.shortName,
                  style: IosType.caption2.copyWith(fontWeight: FontWeight.w800, color: CupertinoColors.white),
                ),
              ),
              const SizedBox(width: 6),
              Text(text, maxLines: 1, style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
              const SizedBox(width: 6),
              _stateIcon(state),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stateIcon(MediaTrackSyncState state) => switch (state) {
        SyncedState() => const Icon(CupertinoIcons.checkmark, size: 11, color: Color(0xFF34C759)),
        SyncingState() => const CupertinoActivityIndicator(radius: 6),
        QueuedState() => const Icon(CupertinoIcons.clock, size: 11, color: Color(0xFFFF9500)),
        FailedState() => const Icon(CupertinoIcons.exclamationmark_circle_fill, size: 12, color: CupertinoColors.systemRed),
      };
}

class _AddChip extends StatelessWidget {
  const _AddChip({required this.binding, required this.onTap});

  final bool binding;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: binding ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.07), shape: const StadiumBorder()),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (binding) const CupertinoActivityIndicator(radius: 6) else Icon(CupertinoIcons.add, size: 13, color: palette.onSurface),
            const SizedBox(width: 4),
            Text(context.l10n.mediaTrack, style: IosType.caption.semibold.copyWith(color: palette.onSurface)),
          ],
        ),
      ),
    );
  }
}

/// "AniList says you're at E7. Mark 1-7 watched?"
class _CatchUpCard extends StatelessWidget {
  const _CatchUpCard({required this.manager, required this.mediaId, required this.offer, this.onChanged});

  final MediaTrackingManager manager;
  final int mediaId;
  final CatchUpOffer offer;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: Row(
          children: [
            TrackerLogo(tracker: offer.tracker, size: 30),
            const SizedBox(width: 12),
            Expanded(child: Text(offer.message, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface))),
            const SizedBox(width: 8),
            CupertinoButton.filled(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 30),
              borderRadius: BorderRadius.circular(15),
              onPressed: () {
                final count = manager.acceptCatchUp(mediaId);
                if (count > 0) onChanged?.call();
              },
              child: Text(context.l10n.mediaMarkWatched, style: IosType.subheadline.semibold.copyWith(color: palette.onPrimary)),
            ),
            Semantics(
              label: context.l10n.mediaNotNow,
              button: true,
              child: GestureDetector(
                onTap: () => manager.dismissCatchUp(mediaId),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Icon(CupertinoIcons.xmark, size: 13, color: palette.secondaryText),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

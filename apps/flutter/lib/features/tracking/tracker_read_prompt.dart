/// The details page's side of two-way tracking, ported from iOS `TrackerReadPrompt`: refreshes the linked entries
/// when the page opens, then, when a tracker is further along than the chapters read here, offers to catch up (Ask)
/// or does it and says so (Always). A small card above the read button, never a modal.
library;

import '../../design/widgets/glass.dart' show FloatingBannerSurface;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/tracking/tracker_models.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'tracking_widgets.dart';

class TrackerReadPrompt extends ConsumerStatefulWidget {
  const TrackerReadPrompt({super.key, required this.mangaId, required this.readCount});

  final int mangaId;

  /// Chapters read here; the offer is worked out again when it changes.
  final int readCount;

  @override
  ConsumerState<TrackerReadPrompt> createState() => _TrackerReadPromptState();
}

class _Offer {
  const _Offer(this.progress, this.count, this.tracker);
  final double progress;
  final int count;
  final String? tracker;
}

class _TrackerReadPromptState extends ConsumerState<TrackerReadPrompt> {
  _Offer? _offer;
  String? _done;
  bool _refreshed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_evaluate());
  }

  @override
  void didUpdateWidget(TrackerReadPrompt old) {
    super.didUpdateWidget(old);
    if (old.readCount != widget.readCount) unawaited(_evaluate());
  }

  TrackingManager get _manager => ref.read(trackingManagerProvider.notifier);

  Future<void> _evaluate() async {
    if (!_refreshed) {
      _refreshed = true;
      await _manager.refresh(widget.mangaId);
      if (!mounted) return;
    }
    final tracks = ref.read(trackRepositoryProvider).tracksOf(widget.mangaId);
    if (tracks.isEmpty) {
      setState(() => _offer = null);
      return;
    }
    switch (_manager.readDecision(widget.mangaId, interactive: true)) {
      case ReadNothing():
        setState(() => _offer = null);
      case ReadMark():
        setState(() => _offer = null);
        final count = _manager.syncReadFromTrackers(widget.mangaId);
        if (count > 0) {
          final leader = TrackerReadDecision.leader(tracks)?.title;
          _show(
            leader == null
                ? context.l10n.trackingMarkedReadFromTrackers(count)
                : context.l10n.trackingMarkedReadFrom(count, leader),
          );
        }
      case ReadAsk(:final progress, :final count):
        setState(() => _offer = _Offer(progress, count, TrackerReadDecision.leader(tracks)?.title));
    }
  }

  void _accept(_Offer offer) {
    setState(() => _offer = null);
    final count = _manager.syncReadFromTrackers(widget.mangaId);
    if (count > 0) {
      // `TrackerReadPrompt.swift:66-74`: the success haptic with the message.
      Haptics.play(HapticEvent.success);
      _show(context.l10n.trackingMarkedUpTo(count, chapterLabel(offer.progress)));
    }
  }

  void _dismiss(_Offer offer) {
    setState(() => _offer = null);
    unawaited(_manager.dismissReadPrompt(widget.mangaId, offer.progress));
  }

  void _show(String message) {
    setState(() => _done = message);
    Timer(const Duration(seconds: 4), () {
      if (mounted && _done == message) setState(() => _done = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    // A refresh or read sync elsewhere may have moved a tracker.
    ref.listen(trackingManagerProvider.select((s) => s.revision), (_, _) => unawaited(_evaluate()));
    final offer = _offer;
    final done = _done;
    if (offer != null) return _card(context, offer);
    if (done != null) return _doneCard(context, done);
    return const SizedBox.shrink();
  }

  Widget _card(BuildContext context, _Offer offer) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4),
      child: FloatingBannerSurface(
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offer.tracker == null
                        ? context.l10n.trackingYourTrackerIsAtChapter(chapterLabel(offer.progress))
                        : context.l10n.trackingTrackerIsAtChapter(offer.tracker!, chapterLabel(offer.progress)),
                    style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.l10n.trackingAheadOfRead(offer.count),
                    style: IosType.caption.copyWith(color: palette.secondaryText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Spacing.s),
            TrackerCapsuleButton(context.l10n.trackingMarkRead, () => _accept(offer)),
            Semantics(
              label: context.l10n.trackingNotNow,
              button: true,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                onPressed: () => _dismiss(offer),
                child: Icon(CupertinoIcons.xmark, size: 14, color: palette.secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _doneCard(BuildContext context, String message) {
    final palette = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: FloatingBannerSurface(
          radius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.checkmark_circle_fill, size: 18, color: CupertinoColors.systemGreen),
              const SizedBox(width: 8),
              Flexible(
                child: Text(message, style: IosType.subheadline.copyWith(color: palette.onSurface)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

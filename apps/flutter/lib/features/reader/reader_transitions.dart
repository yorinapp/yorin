import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import '../../design/haptics.dart';

import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';

const _white = Color(0xFFFFFFFF);
const _gray = Color(0xFF8E8E93);
const _green = Color(0xFF34C759);
const _blue = Color(0xFF0A84FF);
const _orange = Color(0xFFFF9F0A);
const _yellow = Color(0xFFFFD60A);

/// How many chapters lie between two chapters by number (iOS `ReaderModel.missingChapters`), 0 when either number
/// is unknown.
int missingChapters({required SourceChapter from, required SourceChapter to}) {
  if (from.chapterNumber <= 0 || to.chapterNumber <= 0) return 0;
  final gap = to.chapterNumber.floor() - from.chapterNumber.floor() - 1;
  return gap < 0 ? 0 : gap;
}

/// "1 chapter may be missing" (iOS `TransitionView`).
String missingLine(int missing, {L10n? l10n}) => (l10n ?? currentL10n()).readerMissingChapters(missing);

/// What the long strip's transition card says about the next chapter (iOS `ChapterHandoff`).
abstract final class ChapterHandoff {
  /// A chapter's short name: "Ch 41" (or "Ch 41.5") when it has a number, else its name.
  static String shortName(double number, String name, {L10n? l10n}) {
    if (number <= 0) return name;
    final rounded = (number * 100).round() / 100;
    final text = rounded == rounded.roundToDouble() ? '${rounded.toInt()}' : '$rounded';
    return (l10n ?? currentL10n()).readerChapterShort(text);
  }

  /// "Next: Ch 41 · Downloaded · 64 pages · ~6 min", "Next: Ch 41 · On device" (the Local source), "Next: Ch 41 ·
  /// Not downloaded", or "No next chapter".
  static String nextLine({
    String? next,
    required HandoffAvailability availability,
    int? pages,
    String? estimate,
    L10n? l10n,
  }) {
    final s = l10n ?? currentL10n();
    if (next == null) return s.readerHandoffNoNext;
    return [
      s.readerHandoffNext(next),
      switch (availability) {
        HandoffAvailability.downloaded => s.readerHandoffDownloaded,
        HandoffAvailability.onDevice => s.readerHandoffOnDevice,
        HandoffAvailability.online => s.readerHandoffNotDownloaded,
      },
      if (pages != null && pages > 0) s.readerHandoffPages(pages),
      ?estimate,
    ].join(' · ');
  }

  static String finishedLine(String name, {L10n? l10n}) => (l10n ?? currentL10n()).readerHandoffFinished(name);
}

/// Where the next chapter would be read from (iOS `ChapterHandoff.Availability`).
enum HandoffAvailability { downloaded, onDevice, online }

/// What a transition knows about the next chapter.
class TransitionStatus {
  const TransitionStatus({
    this.downloaded = false,
    this.onDevice = false,
    this.loaded = false,
    this.error,
    this.pages,
    this.estimate,
    this.onRetry,
  });

  final bool downloaded;

  /// The series is in the Local source: its chapters are files on the device (iOS `.onDevice`).
  final bool onDevice;

  /// iOS `ReaderModel.handoff`: the Local source first, then downloaded, else online.
  HandoffAvailability get availability => onDevice
      ? HandoffAvailability.onDevice
      : downloaded
          ? HandoffAvailability.downloaded
          : HandoffAvailability.online;

  /// Its pages are in the reader: keep going to start it.
  final bool loaded;

  /// Why its pages could not be fetched.
  final Object? error;
  final int? pages;

  /// "~6 min", from the reading pace.
  final String? estimate;
  final VoidCallback? onRetry;
}

/// J2K's chapter transition page in the paged viewers (iOS `TransitionView`): the chapter just finished with a
/// checkmark that pops, the next one (downloaded or not), a warning when chapters may be missing, and whether the
/// next one is loading, ready ("Keep swiping to start it") or failed (with Retry). At the newest chapter, the queue's
/// next series is offered. There are no buttons to turn the page: swiping on goes into the next chapter.
class ChapterTransitionPage extends StatelessWidget {
  const ChapterTransitionPage({
    super.key,
    required this.finished,
    required this.next,
    required this.status,
    required this.celebrate,
    this.missing = 0,
    this.queueOffer,
  });

  final SourceChapter finished;
  final SourceChapter? next;
  final TransitionStatus status;

  /// True the first time this chapter's end shows (the mark pops with a success haptic).
  final bool Function() celebrate;
  final int missing;

  /// The binge queue's next series, at the newest chapter.
  final Widget? queueOffer;

  @override
  Widget build(BuildContext context) {
    Widget row(String title, String name, Widget icon, {String? note}) => MergeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              ExcludeSemantics(child: SizedBox(width: 26, child: icon)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(title.toUpperCase(), style: IosType.caption.semibold.copyWith(color: _gray)),
                    Text(name, style: IosType.headline.copyWith(color: _white)),
                    if (note != null) Text(note, style: IosType.caption.copyWith(color: _gray)),
                  ],
                ),
              ),
            ],
          ),
        );
    final next = this.next;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 22,
            children: [
              row(context.l10n.readerTransitionFinished, finished.name, FinishedMark(celebrate: celebrate, size: 24)),
              if (next != null) ...[
                row(
                  context.l10n.readerTransitionNext,
                  next.name,
                  Icon(
                    status.downloaded ? CupertinoIcons.arrow_down_circle_fill : CupertinoIcons.arrow_right_circle_fill,
                    color: _blue,
                    size: 24,
                  ),
                  note: status.downloaded ? context.l10n.readerHandoffDownloaded : null,
                ),
                if (missing > 0)
                  Row(spacing: 6, children: [
                    const Icon(CupertinoIcons.exclamationmark_triangle_fill, color: _orange, size: 15),
                    Flexible(child: Text(missingLine(missing, l10n: context.l10n), style: IosType.subheadline.copyWith(color: _orange))),
                  ]),
                _status(compact: false),
              ] else ...[
                row(context.l10n.readerTransitionNext, context.l10n.readerTransitionNoNext, const Icon(CupertinoIcons.flag, color: _gray, size: 24)),
                ?queueOffer,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _status({required bool compact}) => _NextStatus(status: status, compact: compact, swipe: true);
}

/// The long strip's chapter transition (iOS `StripTransitionCard`): a slim card, [height] tall, between the end of
/// one chapter and the start of the next, which follows straight on below it.
class StripTransitionCard extends StatelessWidget {
  const StripTransitionCard({
    super.key,
    required this.finished,
    required this.next,
    required this.status,
    required this.celebrate,
    this.missing = 0,
    this.queueOffer,
  });

  static const height = 176.0;

  final SourceChapter finished;
  final SourceChapter? next;
  final TransitionStatus status;
  final bool Function() celebrate;
  final int missing;
  final Widget? queueOffer;

  @override
  Widget build(BuildContext context) {
    final next = this.next;
    final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scale),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: ShapeDecoration(
                color: _white.withValues(alpha: 0.08),
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: _white.withValues(alpha: 0.1)),
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 484),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                        ExcludeSemantics(child: FinishedMark(celebrate: celebrate, size: 14)),
                        Flexible(
                          child: Text(
                            ChapterHandoff.finishedLine(
                              ChapterHandoff.shortName(finished.chapterNumber, finished.name, l10n: context.l10n),
                              l10n: context.l10n,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption.semibold.copyWith(color: _white.withValues(alpha: 0.6)),
                          ),
                        ),
                      ]),
                      MergeSemantics(
                        child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                          ExcludeSemantics(
                            child: Icon(
                              next == null
                                  ? CupertinoIcons.flag
                                  : status.availability != HandoffAvailability.online
                                      ? CupertinoIcons.arrow_down_circle_fill
                                      : CupertinoIcons.cloud_download,
                              color: next == null ? _gray : _blue,
                              size: 17,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              ChapterHandoff.nextLine(
                                next: next == null ? null : ChapterHandoff.shortName(next.chapterNumber, next.name, l10n: context.l10n),
                                l10n: context.l10n,
                                availability: status.availability,
                                pages: status.pages,
                                estimate: next == null ? null : status.estimate,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.subheadline.semibold.copyWith(color: _white),
                            ),
                          ),
                        ]),
                      ),
                      if (next == null) ?queueOffer,
                      if (next != null && missing > 0)
                        Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
                          const Icon(CupertinoIcons.exclamationmark_triangle_fill, color: _orange, size: 12),
                          Text(missingLine(missing, l10n: context.l10n), style: IosType.caption.copyWith(color: _orange)),
                        ]),
                      if (next != null) _NextStatus(status: status, compact: true, swipe: false),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Loading, ready or failed, for the next chapter.
class _NextStatus extends StatelessWidget {
  const _NextStatus({required this.status, required this.compact, required this.swipe});
  final TransitionStatus status;
  final bool compact;

  /// "Keep swiping to start it" (paged) or "Keep scrolling" (strip).
  final bool swipe;

  @override
  Widget build(BuildContext context) {
    final text = compact ? IosType.caption : IosType.subheadline;
    if (status.error case final error?) {
      final retry = CupertinoButton.filled(
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 5 : 8),
        minimumSize: Size.zero,
        borderRadius: BorderRadius.circular(100),
        onPressed: status.onRetry,
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
          Icon(CupertinoIcons.arrow_clockwise, size: compact ? 12 : 15, color: _white),
          Text(context.l10n.commonRetry, style: (compact ? IosType.caption.semibold : IosType.subheadline.semibold).copyWith(color: _white)),
        ]),
      );
      final message = Text(describeError(error), style: (compact ? IosType.caption : IosType.footnote).copyWith(color: _gray));
      return compact
          ? Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [Flexible(child: message), retry])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [message, retry]);
    }
    if (status.loaded) {
      return Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
        Icon(swipe ? CupertinoIcons.hand_draw : CupertinoIcons.chevron_down, size: compact ? 12 : 15, color: _gray),
        Text(swipe ? context.l10n.readerTransitionKeepSwiping : context.l10n.readerTransitionKeepScrolling, style: text.copyWith(color: _gray)),
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, spacing: compact ? 8 : 10, children: [
      CupertinoActivityIndicator(color: _white, radius: compact ? 7 : 10),
      Text(context.l10n.readerTransitionLoadingPages, style: text.copyWith(color: _gray)),
    ]);
  }
}

/// The transition's checkmark (iOS `FinishedMark`): pops in with a burst of eight dots and a success haptic the
/// first time a chapter is finished; with Reduce Motion it simply shows.
class FinishedMark extends StatefulWidget {
  const FinishedMark({super.key, required this.celebrate, this.size = 22});
  final bool Function() celebrate;
  final double size;

  @override
  State<FinishedMark> createState() => _FinishedMarkState();
}

class _FinishedMarkState extends State<FinishedMark> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
  bool _first = false;

  @override
  void initState() {
    super.initState();
    _first = widget.celebrate();
    if (_first) {
      Haptics.play(HapticEvent.success);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          _controller.value = 1;
        } else {
          _controller.forward();
        }
      });
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final ms = _controller.value * 750;
          // The mark: a bouncy pop after 0.1 s.
          final pop = Curves.elasticOut.transform(((ms - 100) / 600).clamp(0.0, 1.0));
          final scale = 0.4 + 0.6 * pop;
          final opacity = ((ms - 100) / 150).clamp(0.0, 1.0);
          // The dots: out 24 pt from 0.15 s over 0.5 s, fading after a flash.
          final travel = Curves.easeInOutCubic.transform(((ms - 150) / 500).clamp(0.0, 1.0)) * 24 * widget.size / 22;
          final dotOpacity = ms < 150 ? 0.0 : (ms < 200 ? (ms - 150) / 50 : (1 - (ms - 200) / 450).clamp(0.0, 1.0));
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (_first && dotOpacity > 0)
                  for (var i = 0; i < 8; i++)
                    Transform.translate(
                      offset: Offset(math.cos(i / 8 * 2 * math.pi) * travel, math.sin(i / 8 * 2 * math.pi) * travel),
                      child: Opacity(
                        opacity: dotOpacity,
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(color: i.isEven ? _green : _yellow, shape: BoxShape.circle),
                        ),
                      ),
                    ),
                Opacity(
                  opacity: _first ? opacity : 1,
                  child: Transform.scale(
                    scale: _first ? scale : 1,
                    child: Icon(CupertinoIcons.checkmark_circle_fill, color: _green, size: widget.size),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

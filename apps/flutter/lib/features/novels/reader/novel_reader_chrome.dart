/// The native chrome around the web reader (iOS `NovelReaderChrome`): the scrubber, toast, find bar and end-of-book
/// card, painted with the reader's own colours ([NovelReaderPalette]) so they match the page. The glass bars are in
/// `novel_reader_bars.dart`.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/widgets/ios_type.dart';
import '../library/novel_components.dart';
import 'novel_reader_model.dart';
import 'novel_reader_settings.dart';
import '../../../l10n/l10n.dart';

/// A bar's colour: the page's background at 96% with a hairline on the inside edge.
class NovelBarFrame extends StatelessWidget {
  const NovelBarFrame({super.key, required this.background, required this.ink, required this.top, required this.child});
  final Color background;
  final Color ink;
  final bool top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: ink.withValues(alpha: 0.15), width: 0.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background.withValues(alpha: 0.96),
        border: Border(top: top ? BorderSide.none : line, bottom: top ? line : BorderSide.none),
      ),
      child: child,
    );
  }
}

class NovelBarButton extends StatelessWidget {
  const NovelBarButton({super.key, required this.icon, required this.label, required this.onPressed, this.color, this.child});
  final IconData? icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  /// Replaces the icon (the "Aa" text).
  final Widget? child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: onPressed,
          child: child ?? Icon(icon, size: 21, color: onPressed == null ? color?.withValues(alpha: 0.3) : color),
        ),
      );
}

/// The reader's scrubber: a track with a tick between chapters (a whole book) or none (one chapter), a thumb, and a
/// label naming the chapter while it is dragged.
class NovelScrubber extends StatefulWidget {
  const NovelScrubber({
    super.key,
    required this.value,
    this.ticks = const [],
    required this.tint,
    required this.track,
    this.thumb,
    required this.label,
    required this.accessibilityName,
    required this.onCommit,
    required this.onAdjust,
    this.onInteract,
  });

  final double value;
  final List<double> ticks;
  final Color tint;
  final Color track;

  /// The thumb's colour: the novels accent when null.
  final Color? thumb;
  final String Function(double value) label;
  final String accessibilityName;
  final void Function(double value) onCommit;
  final void Function(int direction) onAdjust;
  final VoidCallback? onInteract;

  @override
  State<NovelScrubber> createState() => _NovelScrubberState();
}

class _NovelScrubberState extends State<NovelScrubber> {
  double? _dragging;

  double _at(double dx, double width) => (dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final accent = context.novelsAccent;
    final onAccent = context.novelsOnAccent;
    return Semantics(
      label: widget.accessibilityName,
      value: widget.label(widget.value),
      increasedValue: widget.label(widget.value),
      decreasedValue: widget.label(widget.value),
      onIncrease: () => widget.onAdjust(1),
      onDecrease: () => widget.onAdjust(-1),
      child: SizedBox(
        height: 44,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth < 1 ? 1.0 : box.maxWidth;
            final shown = _dragging ?? widget.value.clamp(0.0, 1.0);
            final thumb = _dragging == null ? 18.0 : 24.0;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanDown: (d) => setState(() => _dragging = _at(d.localPosition.dx, width)),
              onPanUpdate: (d) {
                setState(() => _dragging = _at(d.localPosition.dx, width));
                widget.onInteract?.call();
              },
              onPanEnd: (_) {
                final end = _dragging;
                setState(() => _dragging = null);
                if (end != null) widget.onCommit(end);
              },
              onPanCancel: () => setState(() => _dragging = null),
              onTapUp: (d) {
                final end = _at(d.localPosition.dx, width);
                setState(() => _dragging = null);
                widget.onCommit(end);
              },
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  Container(height: 4, decoration: BoxDecoration(color: widget.track, borderRadius: BorderRadius.circular(2))),
                  Container(width: width * shown, height: 4, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2))),
                  for (final tick in widget.ticks)
                    Positioned(
                      left: width * tick - 0.75,
                      child: Container(
                        width: 1.5,
                        height: 10,
                        color: tick < shown ? onAccent.withValues(alpha: 0.55) : widget.tint.withValues(alpha: 0.4),
                      ),
                    ),
                  Positioned(
                    left: width * shown - thumb / 2,
                    child: Container(
                      width: thumb,
                      height: thumb,
                      decoration: BoxDecoration(
                        color: widget.thumb ?? accent,
                        shape: BoxShape.circle,
                        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
                      ),
                    ),
                  ),
                  if (_dragging != null)
                    Positioned(
                      left: (width * _dragging! - 70).clamp(0.0, (width - 140).clamp(0.0, width)),
                      top: -30,
                      child: IgnorePointer(
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 220),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(100)),
                          child: Text(
                            widget.label(_dragging!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosType.caption.semibold.copyWith(color: onAccent),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A short line over the page: "Bookmark added".
class NovelReaderToast extends StatelessWidget {
  const NovelReaderToast({super.key, required this.text, required this.palette});
  final String text;
  final NovelReaderPalette palette;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: palette.text.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(100)),
          child: Text(text, style: IosType.footnote.semibold.copyWith(color: palette.background)),
        ),
      );
}

/// The bar that stays while a search is on: the match count, previous and next, the result list and close.
class NovelFindBar extends StatelessWidget {
  const NovelFindBar({super.key, required this.model, required this.palette});
  final NovelReaderModel model;
  final NovelReaderPalette palette;

  @override
  Widget build(BuildContext context) {
    final color = palette.text;
    return NovelBarFrame(
      background: palette.background,
      ink: palette.text,
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            NovelBarButton(icon: CupertinoIcons.list_bullet, label: context.l10n.novelsReaderSearchResults, color: color, onPressed: model.openSearch),
            Expanded(
              child: Text(
                model.matchCount > 0 ? context.l10n.novelsReaderMatchOf(model.matchAt + 1, model.matchCount) : context.l10n.novelsReaderNoMatchesHere,
                textAlign: TextAlign.center,
                style: IosType.footnote.semibold.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
            NovelBarButton(icon: CupertinoIcons.chevron_up, label: context.l10n.novelsReaderPreviousMatch, color: color, onPressed: () => model.stepSearch(-1)),
            NovelBarButton(icon: CupertinoIcons.chevron_down, label: context.l10n.novelsReaderNextMatch, color: color, onPressed: () => model.stepSearch(1)),
            NovelBarButton(icon: CupertinoIcons.xmark, label: context.l10n.novelsReaderCloseSearch, color: color, onPressed: model.closeSearch),
          ],
        ),
      ),
    );
  }
}

/// The card at the end of a book: "You finished <title>".
class NovelEndOfBookCard extends StatelessWidget {
  const NovelEndOfBookCard({super.key, required this.model, required this.palette, required this.onRate, required this.onBack});
  final NovelReaderModel model;
  final NovelReaderPalette palette;
  final VoidCallback? onRate;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final color = palette.text;
    Widget action(IconData icon, String label, VoidCallback? onTap, {bool prominent = false}) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(double.infinity, 44),
            color: prominent ? context.novelsAccent : color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            onPressed: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: prominent ? context.novelsOnAccent : color),
                const SizedBox(width: 8),
                Text(label, style: IosType.body.semibold.copyWith(color: prominent ? context.novelsOnAccent : color)),
              ],
            ),
          ),
        );
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: color.withValues(alpha: 0.12)),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.checkmark_seal, size: 34, color: context.novelsAccent),
            const SizedBox(height: 14),
            Semantics(
              header: true,
              child: Text(
                context.l10n.novelsReaderYouFinished(model.novel?.title ?? context.l10n.novelsReaderTheBook),
                textAlign: TextAlign.center,
                style: IosType.title3.semibold.copyWith(color: color, fontFamily: 'serif'),
              ),
            ),
            const SizedBox(height: 6),
            if (onRate != null) action(CupertinoIcons.star, context.l10n.novelsReaderRate, onRate, prominent: true),
            action(CupertinoIcons.checkmark_circle, context.l10n.novelsReaderMarkFinished, model.markBookFinished),
            action(CupertinoIcons.arrow_counterclockwise, context.l10n.novelsReaderReadAgain, model.readAgain),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(double.infinity, 44),
              onPressed: onBack,
              child: Text(context.l10n.novelsReaderBackToBook, style: IosType.subheadline.semibold.copyWith(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

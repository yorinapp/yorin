/// The tablet manga page's right-edge chapter scrubber (the approved redesign): a track with a few chapter numbers
/// and a bubble naming the chapter at the top of the list; dragging it scrolls the list.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/adaptive_layout.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import 'chapter_scrubber_math.dart';

class ChapterScrubber extends StatefulWidget {
  const ChapterScrubber({super.key, required this.controller, required this.math, required this.labels});

  final ScrollController controller;
  final ChapterScrubberMath math;

  /// The chapter numbers by index, as the row shows them ("142").
  final String Function(int index) labels;

  static const width = 88.0;
  static const bubbleHeight = 30.0;

  @override
  State<ChapterScrubber> createState() => _ChapterScrubberState();
}

class _ChapterScrubberState extends State<ChapterScrubber> {
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(ChapterScrubber old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _drag(double dy, double height) {
    final math = widget.math;
    final index = math.indexForFraction(dy / height);
    if (widget.controller.hasClients) widget.controller.positions.last.jumpTo(math.offsetOf(index));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final m = widget.math;
    if (m.count < 2) return const SizedBox.shrink();
    // While the page swaps its scroll view the controller can briefly hold two positions: the newest counts.
    final offset = widget.controller.hasClients ? widget.controller.positions.last.pixels : 0.0;
    final current = m.indexAt(offset);
    return LayoutBuilder(builder: (context, box) {
      final height = box.maxHeight;
      final bubbleTop = (m.fractionOf(current) * (height - ChapterScrubber.bubbleHeight)).clamp(0.0, height - ChapterScrubber.bubbleHeight);
      return SizedBox(
        width: ChapterScrubber.width,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (d) {
            setState(() => _dragging = true);
            _drag(d.localPosition.dy, height);
          },
          onVerticalDragUpdate: (d) => _drag(d.localPosition.dy, height),
          onVerticalDragEnd: (_) => setState(() => _dragging = false),
          child: Stack(children: [
            for (final i in m.labelIndexes(6))
              Positioned(
                right: Spacing.s,
                top: m.fractionOf(i) * (height - ChapterScrubber.bubbleHeight) + (ChapterScrubber.bubbleHeight - 14) / 2,
                child: Text(widget.labels(i), style: IosType.caption2.semibold.copyWith(color: palette.secondaryText)),
              ),
            Positioned(
              right: Spacing.s,
              top: bubbleTop,
              child: Semantics(
                label: context.l10n.detailsScrubberChapter(widget.labels(current)),
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 120),
                  scale: _dragging ? 1.08 : 1,
                  child: Container(
                    height: ChapterScrubber.bubbleHeight,
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.m),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: palette.primary,
                      shape: const StadiumBorder(),
                      shadows: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
                    ),
                    child: Text(context.l10n.detailsScrubberChapter(widget.labels(current)),
                        style: IosType.caption.semibold.copyWith(color: palette.onPrimary)),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
    });
  }
}

/// The scrubber's width plus a gap: what the chapter cards leave free on the right.
const double chapterScrubberGutter = ChapterScrubber.width + AdaptiveLayout.titleMargin / 2;

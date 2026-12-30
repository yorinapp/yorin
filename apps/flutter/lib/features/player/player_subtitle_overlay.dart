import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../player/player_model.dart';
import '../../player/player_settings.dart';
import '../../l10n/l10n.dart';

/// Our subtitle renderer (iOS `SubtitleOverlay`): the active cues from `CueIndex` at the engine's position (with the
/// delay and the two-tap skew), drawn in the chosen style. Downloaded tracks and OpenSubtitles come through here;
/// styled ASS/SSA and embedded tracks are drawn by the engine instead. `<i>` and `<b>` are honoured; top-positioned
/// cues sit at the top.
class SubtitleOverlay extends StatelessWidget {
  const SubtitleOverlay({super.key, required this.model, required this.landscape});

  final PlayerModel model;
  final bool landscape;

  /// Lifted above the bottom bar while it shows.
  double get _bottomInset {
    if (model.controlsVisible) return landscape ? 120 : 48;
    return landscape ? 20 : 8;
  }

  @override
  Widget build(BuildContext context) {
    final cues = model.cues;
    if (cues == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ListenableBuilder(
          listenable: model.clock,
          builder: (context, _) {
            final active = cues.active(model.clock.positionMs, delayMs: model.subtitleDelayMs, skew: model.subtitleSkew);
            return LayoutBuilder(builder: (context, box) {
              return SubtitleCanvas(
                top: [for (final c in active) if (c.top) c.text],
                bottom: [for (final c in active) if (!c.top) c.text],
                style: model.settings.subtitleStyle,
                size: box.biggest,
                minimumBottom: _bottomInset,
                topInset: landscape ? 24 : 8,
              );
            });
          },
        ),
      ),
    );
  }
}

/// Lines laid out like the overlay, for the overlay itself and the style preview.
class SubtitleCanvas extends StatelessWidget {
  const SubtitleCanvas({
    super.key,
    required this.top,
    required this.bottom,
    required this.style,
    required this.size,
    this.minimumBottom = 8,
    this.topInset = 8,
  });

  final List<String> top;
  final List<String> bottom;
  final SubtitleStyle style;
  final Size size;
  final double minimumBottom;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    final scale = (size.width / 800).clamp(0.6, 1.6);
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, topInset, 24, math.max(minimumBottom, size.height * style.verticalOffset)),
        child: Column(children: [
          SubtitleLines(texts: top, style: style, scale: scale),
          const Spacer(),
          SubtitleLines(texts: bottom, style: style, scale: scale),
        ]),
      ),
    );
  }
}

/// Cue texts joined into one centred block in the subtitle style.
class SubtitleLines extends StatelessWidget {
  const SubtitleLines({super.key, required this.texts, required this.style, required this.scale});

  final List<String> texts;
  final SubtitleStyle style;
  final double scale;

  @override
  Widget build(BuildContext context) {
    if (texts.isEmpty) return const SizedBox.shrink();
    final base = TextStyle(
      fontSize: style.size * scale,
      fontWeight: style.weight.font,
      color: style.color.color,
      decoration: TextDecoration.none,
      height: 1.2,
    );
    final spans = <InlineSpan>[];
    for (var i = 0; i < texts.length; i++) {
      if (i > 0) spans.add(const TextSpan(text: '\n'));
      spans.addAll(SubtitleText.spans(texts[i]));
    }
    final text = Text.rich(TextSpan(style: base.copyWith(shadows: _shadows(style.edge)), children: spans), textAlign: TextAlign.center);
    final stroke = style.edge == SubtitleEdge.outline
        ? Text.rich(
            TextSpan(
              style: base.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 3
                  ..strokeJoin = StrokeJoin.round
                  ..color = const Color(0xFF000000),
              ),
              children: spans,
            ),
            textAlign: TextAlign.center,
          )
        : null;
    final lines = stroke == null ? text : Stack(alignment: Alignment.center, children: [stroke, text]);
    if (style.backgroundOpacity <= 0) return lines;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Color.fromRGBO(0, 0, 0, style.backgroundOpacity),
        borderRadius: BorderRadius.circular(6),
      ),
      child: lines,
    );
  }

  static List<Shadow> _shadows(SubtitleEdge edge) => switch (edge) {
        SubtitleEdge.none || SubtitleEdge.outline => const [],
        SubtitleEdge.soft => const [Shadow(color: Color(0xD9000000), blurRadius: 2.5)],
        SubtitleEdge.shadow => const [Shadow(color: Color(0xE6000000), blurRadius: 3, offset: Offset(2, 2))],
      };
}

/// Cue text with `<i>` and `<b>` turned into styles.
abstract final class SubtitleText {
  static List<InlineSpan> spans(String markup) {
    final result = <InlineSpan>[];
    var italic = false;
    var bold = false;
    var rest = markup;
    final buffer = StringBuffer();

    void flush() {
      if (buffer.isEmpty) return;
      result.add(TextSpan(
        text: buffer.toString(),
        style: TextStyle(
          fontStyle: italic ? FontStyle.italic : null,
          fontWeight: bold ? FontWeight.w800 : null,
        ),
      ));
      buffer.clear();
    }

    while (rest.isNotEmpty) {
      final tag = _leadingTag(rest);
      if (tag != null) {
        flush();
        if (tag.name == 'i') italic = !tag.closing;
        if (tag.name == 'b') bold = !tag.closing;
        rest = rest.substring(tag.length);
        continue;
      }
      buffer.write(rest[0]);
      rest = rest.substring(1);
    }
    flush();
    return result;
  }

  static ({String name, bool closing, int length})? _leadingTag(String text) {
    for (final name in const ['i', 'b']) {
      if (text.startsWith('<$name>')) return (name: name, closing: false, length: 3);
      if (text.startsWith('</$name>')) return (name: name, closing: true, length: 4);
    }
    return null;
  }
}

/// A frame of "video" with sample lines in the current style; it updates as the controls move (iOS
/// `SubtitleStylePreview`): a dusk sky, a pale sun and a dark horizon, so contrast against light and dark parts shows.
class SubtitleStylePreview extends StatelessWidget {
  const SubtitleStylePreview({super.key, required this.style});

  final SubtitleStyle style;

  static List<String> get sampleLines => [currentL10n().mediaSubtitleSample1, '<i>${currentL10n().mediaSubtitleSample2}</i>'];

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.mediaSubtitlePreview,
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: LayoutBuilder(builder: (context, box) {
              final size = box.biggest;
              final sun = size.width * 0.18;
              return Stack(children: [
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color.fromRGBO(82, 115, 158, 1), Color.fromRGBO(219, 153, 107, 1)],
                      ),
                    ),
                  ),
                ),
                // Centred, then offset as SwiftUI's `.offset(x: w * 0.22, y: -h * 0.1)`.
                Positioned(
                  left: (size.width - sun) / 2 + size.width * 0.22,
                  top: (size.height - sun) / 2 - size.height * 0.1,
                  width: sun,
                  height: sun,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(shape: BoxShape.circle, color: Color.fromRGBO(255, 224, 158, 1)),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: size.height * 0.38,
                  child: const ColoredBox(color: Color.fromRGBO(41, 56, 51, 1)),
                ),
                SubtitleCanvas(top: const [], bottom: sampleLines, style: style, size: size),
              ]);
            }),
          ),
        ),
      );
}

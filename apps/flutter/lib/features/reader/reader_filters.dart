/// The reader's filters over the pages: grayscale, invert, a colour filter in a blend mode, and the dimming layer
/// of a negative brightness (iOS `ReaderFilterConfig` and `ReaderFilterLayer`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import 'reader_settings.dart';

/// The colour matrix (row-major 4x5) for grayscale (Rec. 709 luma) and for inversion.
abstract final class FilterMatrices {
  static const grayscale = <double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ];

  static const invert = <double>[
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255,
    0, 0, -1, 0, 255,
    0, 0, 0, 1, 0,
  ];
}

BlendMode blendModeOf(ColorFilterMode mode) => switch (mode) {
      ColorFilterMode.normal => BlendMode.srcOver,
      ColorFilterMode.multiply => BlendMode.multiply,
      ColorFilterMode.screen => BlendMode.screen,
      ColorFilterMode.overlay => BlendMode.overlay,
      ColorFilterMode.lighten => BlendMode.lighten,
      ColorFilterMode.darken => BlendMode.darken,
    };

/// A J2K ARGB integer as a colour (it may arrive sign-extended).
Color colorFromArgb(int argb) => Color(argb & 0xFFFFFFFF);
int argbOf(Color color) => color.toARGB32();

/// Carries [config] to the page images under [child] and lays J2K's dimming over it (iOS `ReaderDimOverlay`). The
/// other filters are drawn on each page image ([ReaderPageFilters.apply]), so they zoom with the page and leave the
/// background, gaps, transition pages, spinners and errors alone (iOS `pageFilters`, `PageFilterRenderer`).
class ReaderFilterLayer extends StatelessWidget {
  const ReaderFilterLayer({super.key, required this.config, required this.child});
  final ReaderFilterConfig config;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = ReaderPageFilters(config: config, child: child);
    final dimming = config.dimming;
    if (dimming <= 0) return content;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        content,
        Positioned.fill(
          child: IgnorePointer(child: ColoredBox(color: const Color(0xFF000000).withValues(alpha: dimming))),
        ),
      ],
    );
  }
}

/// The filters the page images under it draw with.
class ReaderPageFilters extends InheritedWidget {
  const ReaderPageFilters({super.key, required this.config, required super.child});
  final ReaderFilterConfig config;

  /// [image] with grayscale, inverted colours and the colour filter, in J2K's order; [image] itself when no
  /// [ReaderPageFilters] is above it or nothing changes the page.
  static Widget apply(BuildContext context, Widget image) {
    final config = context.dependOnInheritedWidgetOfExactType<ReaderPageFilters>()?.config;
    if (config == null) return image;
    var content = image;
    if (config.grayscale) {
      content = ColorFiltered(colorFilter: const ColorFilter.matrix(FilterMatrices.grayscale), child: content);
    }
    if (config.invertedColors) {
      content = ColorFiltered(colorFilter: const ColorFilter.matrix(FilterMatrices.invert), child: content);
    }
    if (config.colorFilter) {
      content = ColorFiltered(
        colorFilter: ColorFilter.mode(colorFromArgb(config.colorFilterValue), blendModeOf(config.colorFilterMode)),
        child: content,
      );
    }
    return content;
  }

  @override
  bool updateShouldNotify(ReaderPageFilters oldWidget) => oldWidget.config != config;
}

import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../theme.dart';
import '../tokens.dart';
import 'source_image.dart';

/// A cover in a 2:3 box (iOS `CoverImage` + `coverFrame`): rounded, a hairline edge and a soft shadow, a book glyph
/// while it loads or when it fails. Decoded at its laid-out width.
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.url,
    this.headers = const {},
    this.radius = Radii.cover,
    this.framed = true,
  });

  final String? url;
  final Map<String, String> headers;
  final double radius;

  /// The hairline edge and the shadow; off for backdrops.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final shape = BorderRadius.circular(radius);
    final image = AspectRatio(
      aspectRatio: coverAspectRatio,
      // iOS clips covers with `RoundedRectangle(style: .continuous)`: a superellipse, not a circular arc.
      child: ClipRSuperellipse(
        borderRadius: shape,
        child: LayoutBuilder(builder: (context, box) {
          final placeholder = CoverPlaceholder(color: palette.onSurface);
          final url = this.url;
          if (url == null || url.isEmpty) return placeholder;
          return Image(
            image: sourceImageProvider(url, headers: headers, cacheWidth: decodeWidth(context, box.maxWidth)),
            fit: BoxFit.cover,
            width: box.maxWidth,
            height: box.maxHeight,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, sync) => frame == null && !sync ? placeholder : child,
            errorBuilder: (context, error, stack) => placeholder,
          );
        }),
      ),
    );
    if (!framed) return image;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: shape,
          side: BorderSide(color: palette.onSurface.withValues(alpha: dark ? 0.12 : 0.08), width: 0.5),
        ),
      ),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(borderRadius: shape),
          shadows: [
            BoxShadow(
              color: const Color(0xFF000000).withValues(alpha: dark ? 0.4 : 0.14),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: image,
      ),
    );
  }
}

/// The empty cover, as iOS `CoverImage` draws it: grey #888888 at 12% with the `photo` symbol in the secondary
/// colour. [color] is the text colour the symbol is dimmed from.
class CoverPlaceholder extends StatelessWidget {
  const CoverPlaceholder({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xFF888888).withValues(alpha: 0.12),
        child: Center(child: Icon(CupertinoIcons.photo, size: 20, color: color.withValues(alpha: 0.6))),
      );
}

/// A colour matrix that scales alpha by [opacity], as an [ImageFilter]: composed after a blur
/// (`ImageFilter.compose(outer: fadeFilter(o), inner: blur)`) it gives the pixels of an `Opacity` around an
/// `ImageFiltered`, without the extra offscreen layer the Opacity costs on every frame.
ImageFilter fadeFilter(double opacity, {List<double>? colorMatrix}) {
  final m = colorMatrix ?? const <double>[1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];
  return ColorFilter.matrix([...m.take(15), for (final v in m.skip(15)) v * opacity]);
}

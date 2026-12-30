/// iOS 26 Liquid Glass, as Flutter can draw it: a blur of what is behind, a light (or dark, neutral grey) wash, a
/// hairline outline with a bright inner rim, and (menus and popovers only) a soft shadow. Used where the iPhone app has system glass that Flutter cannot borrow from UIKit:
/// toolbar capsules and round buttons, the fallback tab bar, the fallback menus. Values are sampled from
/// `design-reference/ios/` (Settings tab bar, Library toolbar, the mode menu) over the default theme.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'palette_extras.dart';

/// Whether glass blurs. On (the default, and always on iOS) every glass surface blurs what is behind it; off (the
/// Android default, Settings > Appearance > Glass effects) every one draws an opaque fill from the page colour under
/// its tint and no [BackdropFilter] is in the tree. `glassEffectsProvider` keeps this in step with the setting.
abstract final class GlassEffects {
  static final GlassEffectsNotifier enabled = GlassEffectsNotifier();

  /// With glass off: draw the tint translucent with no blur (true) instead of an opaque fill (false, the default).
  static final GlassEffectsNotifier transparent = GlassEffectsNotifier(false);

  /// How much of a surface's [GlassBackdrop.solid] page colour stays under its tint in the transparent style: mostly
  /// the theme's colour, with the content behind showing faintly through.
  static const transparentScrim = 0.8;
}

class GlassEffectsNotifier extends ValueNotifier<bool> {
  GlassEffectsNotifier([super.value = true]);

  /// Whether any glass surface is on screen to rebuild.
  bool get isWatched => hasListeners;
}

/// The one place a backdrop blur is made. Off, it is [child] alone, or over a [solid] fill when one is given (surfaces
/// that carry text over a busy page); on, a [BackdropFilter] (grouped when [grouped]) of [filter].
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.filter, this.child, this.grouped = false, this.solid});

  final ImageFilter filter;
  final Widget? child;
  final bool grouped;

  /// The opaque fill drawn under [child] instead of the blur; none when null (a scrim or a tint over an image).
  final Color? solid;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([GlassEffects.enabled, GlassEffects.transparent]),
    child: child,
    builder: (context, child) {
      if (!GlassEffects.enabled.value) {
        if (GlassEffects.transparent.value) {
          return solid == null
              ? (child ?? const SizedBox.shrink())
              : ColoredBox(
                  color: solid!.withValues(alpha: solid!.a * GlassEffects.transparentScrim),
                  child: child,
                );
        }
        return solid == null ? (child ?? const SizedBox.shrink()) : ColoredBox(color: solid!, child: child);
      }
      return grouped
          ? BackdropFilter.grouped(filter: filter, child: child)
          : BackdropFilter(filter: filter, child: child);
    },
  );
}

/// The glass recipes, per appearance.
abstract final class GlassTokens {
  /// Toolbars, the tab bar, round bar buttons.
  /// rgb(247, 247, 247) over the light background, as the iPhone app's toolbar glass. In dark, system glass barely
  /// lifts what is behind it and keeps its hue: on an iPhone (iOS 26, dark) the tab bar reads rgb(66, 64, 70) over
  /// chapter cards of rgb(58, 55, 64), the back button rgb(61, 62, 75) over a header of rgb(57, 58, 73)
  /// (`design-reference/feedback/14-native-title-page.png`). A system grey at 7 % gives that; a quarter of a light
  /// grey read too light.
  static Color fill({required bool dark}) => dark ? const Color(0x128E8E93) : const Color(0x80FFFFFF);

  /// Menus and popovers: thicker, so rows read over anything.
  static Color menuFill({required bool dark}) => dark ? const Color(0xD1383839) : const Color(0xE0FBFAF8);

  /// The bright rim just inside toolbar glass.
  static Color edge({required bool dark}) => dark ? const Color(0x2EFFFFFF) : const Color(0xCCFFFFFF);

  /// The rim's specular light: brightest at the top leading corner and again at the bottom trailing one, faint along
  /// the sides, as light catches system glass.
  static List<Color> specular({required bool dark}) => dark
      ? const [Color(0x59FFFFFF), Color(0x14FFFFFF), Color(0x14FFFFFF), Color(0x47FFFFFF)]
      : const [Color(0xFFFFFFFF), Color(0x99FFFFFF), Color(0x99FFFFFF), Color(0xE6FFFFFF)];

  /// The hairline just inside thick glass (menus and popovers).
  static Color menuEdge({required bool dark}) => dark ? const Color(0x24FFFFFF) : const Color(0x14000000);

  /// The faint outline just outside the glass that sets it off the page.
  static Color outline({required bool dark}) => dark ? const Color(0x66000000) : const Color(0x1F000000);

  static double outlineWidth({required bool dark}) => dark ? 0.5 : 1.0;

  /// The selected tab's pill, and a pressed row.
  /// In dark about rgb(38, 36, 45) on the tab bar's rgb(66, 64, 70), as the iPhone's.
  static Color selection({required bool dark}) => dark ? const Color(0x66050510) : const Color(0x14000000);

  static List<BoxShadow> shadow({required bool dark, double strength = 1}) => [
    BoxShadow(
      color: Color.fromRGBO(0, 0, 0, (dark ? 0.32 : 0.08) * strength),
      blurRadius: 18,
      offset: const Offset(0, 4),
    ),
  ];

  /// The classic bar material behind a collapsed large-title `List` bar (Settings): UIKit's system chrome material,
  /// nearly opaque over a strong blur. Sampled from `design-reference/feedback/15-native-settings-bar.png`: in dark
  /// the band reads rgb(36, 36, 38) over a page of rgb(28, 28, 29), a small white lift of the page colour, with the
  /// rows under it only a faint smudge; in light it is close to white over the grouped grey. Derived from [page] so a
  /// themed background keeps its hue.
  static Color barMaterial(Color page, {required bool dark}) =>
      Color.alphaBlend(dark ? const Color(0x0AFFFFFF) : const Color(0x99FFFFFF), page).withValues(alpha: 0.92);

  /// The bar material's blur: strong enough that text under it is unreadable.
  static const barBlurSigma = 18.0;

  static const blurSigma = 14.0;
  static const menuBlurSigma = 30.0;

  /// The pull-down menu's glass ([MenuGlass]), in the page's colour: UIKit's menu material is a translucent wash over
  /// a strong, saturated blur, so on a themed page (Tokyo night's navy, Midnight dusk's plum) the menu takes the
  /// page's hue instead of standing out as a neutral grey card. A lift of [page] toward white, sampled from
  /// `design-reference/ios/mode-switch-*.png`: in dark rgb(52, 52, 54) over the default page of rgb(28, 28, 29) at
  /// rest, in light near white with the covers under it showing warmly through.
  static Color menuMaterial(Color page, {required bool dark}) => dark
      ? Color.alphaBlend(const Color(0x24FFFFFF), page).withValues(alpha: 0.78)
      : Color.alphaBlend(const Color(0xB8FFFFFF), page).withValues(alpha: 0.80);

  /// What the menu does to the page behind it: a 30-sigma blur, then the colours lifted 1.7x, as UIKit's materials
  /// keep what is behind them vivid instead of greying it out.
  static final ImageFilter menuBackdrop = ImageFilter.compose(
    outer: const ColorFilter.matrix(_saturate17),
    inner: ImageFilter.blur(sigmaX: menuBlurSigma, sigmaY: menuBlurSigma),
  );

  /// A saturation matrix for 1.7 (Rec. 709 luma).
  static const _saturate17 = <double>[
    1.5512, -0.5006, -0.0505, 0, 0, //
    -0.1488, 1.1994, -0.0505, 0, 0, //
    -0.1488, -0.5006, 1.6495, 0, 0, //
    0, 0, 0, 1, 0,
  ];

  /// The menu's lit edge: iOS 26 menus catch the light on the top leading and bottom trailing corners.
  static List<Color> menuSpecular({required bool dark}) => dark
      ? const [Color(0x47FFFFFF), Color(0x14FFFFFF), Color(0x0FFFFFFF), Color(0x33FFFFFF)]
      : const [Color(0xFFFFFFFF), Color(0x80FFFFFF), Color(0x66FFFFFF), Color(0xCCFFFFFF)];

  /// The menu's shadow: wide and soft, so it floats off the page without a dark band under it.
  static List<BoxShadow> menuShadow({required bool dark}) => [
    BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.36 : 0.10), blurRadius: 40, offset: const Offset(0, 12)),
    BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.20 : 0.05), blurRadius: 6, offset: const Offset(0, 1)),
  ];
}

/// The glass of a pull-down or context menu where UIKit's `UIMenu` cannot be used (Android, desktop, tests): the
/// page's own colour as a translucent wash ([GlassTokens.menuMaterial]) over a saturated blur, a specular rim and a
/// soft shadow, in a [radius]-point superellipse.
class MenuGlass extends StatelessWidget {
  const MenuGlass({super.key, required this.child, this.radius = 34});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final radii = BorderRadius.circular(radius);
    final shape = RoundedSuperellipseBorder(borderRadius: radii);
    return DecoratedBox(
      // A rounded-rectangle shadow (the fast path) under the superellipse: the two differ by less than the blur.
      decoration: BoxDecoration(
        borderRadius: radii,
        boxShadow: GlassTokens.menuShadow(dark: dark),
      ),
      child: CustomPaint(
        foregroundPainter: _SpecularRim(
          shape: shape,
          colors: GlassTokens.menuSpecular(dark: dark),
        ),
        child: ClipRSuperellipse(
          borderRadius: radii,
          child: GlassBackdrop(
            solid: context.palette.background,
            filter: GlassTokens.menuBackdrop,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: GlassTokens.menuMaterial(context.palette.background, dark: dark),
                shape: shape,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The button glass a Flutter pull-down menu is open from. iOS 26 morphs the button (or its toolbar group) into the
/// menu, so the button is gone while the menu is up; the Flutter menu ([MenuGlass]) sets [source] to the rectangle it
/// opened from (global coordinates) and the small glass piece under it fades out until the menu closes, instead of
/// its corners showing past the menu's rounder ones.
abstract final class GlassMorph {
  static final source = ValueNotifier<Rect?>(null);

  /// Glass wider or taller than this (a tab bar, a sheet, a card) is never the source.
  static const maxSourceSize = Size(280, 72);
}

class _MenuSource extends StatefulWidget {
  const _MenuSource({required this.child});
  final Widget child;

  @override
  State<_MenuSource> createState() => _MenuSourceState();
}

class _MenuSourceState extends State<_MenuSource> {
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    GlassMorph.source.addListener(_update);
    // Built while a menu is already up (a page rebuilt under it): check once laid out.
    if (GlassMorph.source.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    GlassMorph.source.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final source = GlassMorph.source.value;
    var hidden = false;
    final box = context.findRenderObject();
    if (source != null && box is RenderBox && box.attached && box.hasSize) {
      final size = box.size;
      if (size.width <= GlassMorph.maxSourceSize.width && size.height <= GlassMorph.maxSourceSize.height) {
        hidden = (box.localToGlobal(Offset.zero) & size).contains(source.center);
      }
    }
    if (hidden != _hidden && mounted) setState(() => _hidden = hidden);
  }

  @override
  // An [Opacity] (not an [AnimatedOpacity], whose FadeTransition callers look for around their own content): at 1 it
  // paints the glass as it is, with no layer.
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: _hidden ? 0 : 1),
    duration: Duration(milliseconds: _hidden ? 120 : 200),
    curve: Curves.easeOut,
    builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
    child: widget.child,
  );
}

/// A glass surface in [shape] (a capsule by default) around [child].
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.child,
    this.shape = const StadiumBorder(),
    this.fill,
    this.shadow,
    this.blurSigma = GlassTokens.blurSigma,
    this.edge = true,
    this.grouped = false,
  });

  /// Samples the backdrop shared by the nearest [BackdropGroup], as SwiftUI's `GlassEffectContainer` makes the glass
  /// pieces in it read one backdrop.
  final bool grouped;

  final Widget child;
  final OutlinedBorder shape;

  /// Overrides the wash (a tinted glass).
  final Color? fill;

  /// The drop shadow. By default only thick glass (menus and popovers, [blurSigma] at least
  /// [GlassTokens.menuBlurSigma]) floats on one; toolbar glass on the iPhone has none.
  final bool? shadow;
  final double blurSigma;
  final bool edge;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    // Thick glass (menus, popovers) floats on a shadow with a hairline; toolbar glass has a bright rim and a faint
    // outline instead, as the iPhone app's.
    final thick = blurSigma >= GlassTokens.menuBlurSigma;
    // Toolbar glass draws its rim as a specular gradient over the content ([_SpecularRim]); thick glass keeps a
    // hairline.
    final edgeShape = edge && thick
        ? shape.copyWith(
            side: BorderSide(color: GlassTokens.menuEdge(dark: dark), width: 0.5),
          )
        : shape;
    final outlineShape = edge && !thick
        ? shape.copyWith(
            side: BorderSide(
              color: GlassTokens.outline(dark: dark),
              width: GlassTokens.outlineWidth(dark: dark),
              strokeAlign: BorderSide.strokeAlignOutside,
            ),
          )
        : shape;
    final shadowed = shadow ?? thick;
    final glass = DecoratedBox(
      decoration: ShapeDecoration(
        shape: outlineShape,
        shadows: shadowed ? GlassTokens.shadow(dark: dark) : null,
      ),
      child: _clip(
        shape,
        GlassBackdrop(
          grouped: grouped || GlassGroup.of(context),
          solid: context.palette.background,
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: fill ?? GlassTokens.fill(dark: dark),
              shape: edgeShape,
            ),
            child: child,
          ),
        ),
      ),
    );
    if (!edge || thick) return _MenuSource(child: glass);
    return _MenuSource(
      child: CustomPaint(
        foregroundPainter: _SpecularRim(
          shape: shape,
          colors: GlassTokens.specular(dark: dark),
        ),
        child: glass,
      ),
    );
  }

  /// Clips [child] to [shape] with the cheapest clip that draws it: a capsule or rounded rectangle as a rounded rect
  /// (the GPU's fast path) rather than a general path, which costs a stencil pass per frame under a blur.
  static Widget _clip(OutlinedBorder shape, Widget child) {
    if (shape.side.style == BorderStyle.none || shape.side.width == 0) {
      switch (shape) {
        case StadiumBorder():
          return ClipRRect(clipper: const _CapsuleClipper(), child: child);
        case RoundedRectangleBorder(:final borderRadius):
          return ClipRRect(borderRadius: borderRadius, child: child);
        case RoundedSuperellipseBorder(:final borderRadius):
          return ClipRSuperellipse(borderRadius: borderRadius, child: child);
        case CircleBorder(eccentricity: 0):
          return ClipOval(child: child);
        default:
          break;
      }
    }
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: child,
    );
  }
}

class _CapsuleClipper extends CustomClipper<RRect> {
  const _CapsuleClipper();

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.shortestSide / 2));

  @override
  bool shouldReclip(_CapsuleClipper oldClipper) => false;
}

/// SwiftUI's `GlassEffectContainer` for the glass in a toolbar row: every [LiquidGlass] under it reads one shared
/// copy of the backdrop ([BackdropGroup]) instead of each taking its own, which is what makes a row of glass buttons
/// cheap to draw. Only for glass pieces side by side that do not overlap and with nothing drawn between them that
/// the later ones should see (a toolbar's buttons): each then sees exactly what it would alone.
class GlassGroup extends StatelessWidget {
  const GlassGroup({super.key, required this.child});
  final Widget child;

  /// Whether [context] is inside a [GlassGroup].
  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<_GlassGroupScope>() != null;

  @override
  Widget build(BuildContext context) => BackdropGroup(child: _GlassGroupScope(child: child));
}

class _GlassGroupScope extends InheritedWidget {
  const _GlassGroupScope({required super.child});

  @override
  bool updateShouldNotify(_GlassGroupScope oldWidget) => false;
}

/// Toolbar glass's rim: a 1-point stroke just inside [shape], lit by a diagonal gradient. Painting a stroke costs
/// nothing next to the blur.
class _SpecularRim extends CustomPainter {
  _SpecularRim({required this.shape, required this.colors});
  final OutlinedBorder shape;
  final List<Color> colors;

  static const width = 1.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: const Alignment(-0.6, -1),
        end: const Alignment(0.6, 1),
        colors: colors,
        stops: const [0, 0.35, 0.65, 1],
      ).createShader(rect);
    canvas.drawPath(shape.getOuterPath(rect.deflate(width / 2)), paint);
  }

  @override
  bool shouldRepaint(_SpecularRim old) => old.shape != shape || !_sameColors(old.colors, colors);

  static bool _sameColors(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A banner that floats over a list (the title page's tracker and catch-up prompts, iOS `.glassBackground`): frosted
/// glass, or with glass effects off a fill a step above the cards it sits on, with a hairline and a soft shadow, so it
/// never blends into the rows under it.
class FloatingBannerSurface extends StatelessWidget {
  const FloatingBannerSurface({super.key, required this.child, this.radius = 16, this.padding});

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final palette = context.palette;
    final card = palette.card(dark: dark);
    // Above the cards: lighter in dark, whiter in light.
    final raised = dark ? Color.lerp(card, const Color(0xFFFFFFFF), 0.1)! : const Color(0xFFFFFFFF);
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(color: Color(dark ? 0x66000000 : 0x26000000), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: GlassBackdrop(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          solid: raised,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: GlassTokens.menuFill(dark: dark),
              borderRadius: shape,
              border: Border.all(color: Color(dark ? 0x26FFFFFF : 0x14000000), width: 0.5),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

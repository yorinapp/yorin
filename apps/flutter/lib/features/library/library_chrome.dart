/// The Library's top bar: glass capsules and the mode chip (iOS `MediaModeChip`), and the
/// Manage modes sheet (`ManageModesView`).
library;

import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/detent_sheet.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import 'anchored_menu.dart';
import 'library_modes.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/yorin_nav_bar.dart';

/// A toolbar glass capsule, 44 points tall (iOS 26 toolbar groups; `design-reference/ios/library-manga`).
class GlassCapsule extends StatelessWidget {
  const GlassCapsule({super.key, required this.child, this.padding = const EdgeInsets.symmetric(horizontal: 6)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: NavBarMetrics.button,
        child: LiquidGlass(
          child: Padding(padding: padding, child: Row(mainAxisSize: MainAxisSize.min, children: [child])),
        ),
      );
}

/// A 44-point icon button inside a capsule, in the readable accent. [badge] is the count on the filter button.
class BarIconButton extends StatelessWidget {
  const BarIconButton({super.key, required this.icon, required this.label, required this.onPressed, this.badge = 0, this.size = 26});
  final IconData icon;

  /// The glyph size: 26 draws CupertinoIcons as large as the iOS 26 toolbar's symbols
  /// (`design-reference/ios/library-manga`: the refresh and slider symbols are 23 to 27 points wide).
  final double size;
  final String label;
  final VoidCallback? onPressed;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    return Semantics(
      button: true,
      label: label,
      value: badge > 0 ? context.l10n.libraryFiltersActive(badge) : null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Icon(icon, size: size, color: palette.readableAccent(card)),
              if (badge > 0)
                Positioned(
                  top: 4,
                  right: 0,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(color: palette.primary, shape: const StadiumBorder()),
                    child: Text('$badge', style: IosType.caption2.bold.copyWith(color: palette.onPrimary, height: 1.1)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData modeIcon(LibraryMode mode) => switch (mode) {
      LibraryMode.manga => CupertinoIcons.book_fill,
      LibraryMode.anime => CupertinoIcons.play_rectangle_fill,
      LibraryMode.moviesTV => CupertinoIcons.film_fill,
      LibraryMode.novels => CupertinoIcons.book_solid,
    };

/// The SF Symbol of a mode in the native menu (iOS `MediaMode.systemImage`).
String modeSymbol(LibraryMode mode) => switch (mode) {
      LibraryMode.manga => 'book.fill',
      LibraryMode.anime => 'play.rectangle.fill',
      LibraryMode.moviesTV => 'film.fill',
      LibraryMode.novels => 'book.closed.fill',
    };

/// "12 in library" for the menu, or null before the count is known.
String? modeCountLabel(Map<LibraryMode, int> counts, LibraryMode mode, {L10n? l10n}) {
  final n = counts[mode];
  return n == null ? null : (l10n ?? currentL10n()).libraryModeCount(n);
}

/// The mode counts for the menu: the Manga count from the library, the others from [libraryModeCountsProvider].
final libraryModeMenuCountsProvider = Provider<Map<LibraryMode, int>>((ref) => {
      ...ref.watch(libraryModeCountsProvider),
      LibraryMode.manga: ref.watch(libraryProvider).value?.length ?? 0,
    });

/// Opens the mode menu under [anchor]: the modes that are on (a check on the current one), then "Manage modes...".
void showModeMenu(BuildContext anchor, WidgetRef ref, {bool alignEnd = false}) {
  final state = ref.read(modeProvider);
  final palette = anchor.palette;
  // No counts: the iOS mode menu lists the modes alone (design-reference/ios/mode-switch).
  showAnchoredMenu(
    anchor,
    [
      // iOS `MediaModeChip`: the current mode's icon is a checkmark (`Image(systemName: "checkmark")`), not a
      // checked row, so the titles line up with the others.
      for (final mode in state.visible)
        MenuAction(
          label: mode.label(anchor.l10n),
          icon: mode == state.mode ? CupertinoIcons.checkmark : modeIcon(mode),
          symbol: mode == state.mode ? 'checkmark' : modeSymbol(mode),
          onTap: () => ref.read(modeProvider.notifier).switchTo(mode),
        ),
      const MenuDivider(),
      MenuAction(
        label: anchor.l10n.libraryManageModes,
        icon: CupertinoIcons.slider_horizontal_3,
        iconColor: palette.onSurface,
        onTap: () => showManageModes(anchor),
      ),
    ],
    alignEnd: alignEnd,
    width: 290,
  );
}

/// The glass mode chip (chip style): the current mode's icon and name, a chevron; opens [showModeMenu]. Measured from
/// `design-reference/ios/library-*`: 17 points before the 25-point symbol, 8 to the subheadline-semibold title, 7 to
/// the 12-point bold chevron, 14 after it.
class ModeChip extends ConsumerWidget {
  const ModeChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final mode = ref.watch(modeProvider).mode;
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: context.l10n.libraryModeChipLabel(mode.label(context.l10n)),
        hint: context.l10n.libraryModeChipHint,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            showModeMenu(anchor, ref);
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(17, 10, 14, 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(modeIcon(mode), size: 27, color: mode.tint(palette, dark: context.isDark)),
                const SizedBox(width: 8),
                Text(mode.label(context.l10n), maxLines: 1, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                const SizedBox(width: 7),
                BoldChevron(color: palette.secondaryText, size: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings > Modes as a sheet: one switch per mode. Off hides a mode everywhere; what was added stays. One mode
/// stays on. iOS `MediaModeChip`: `NavigationStack { ManageModesView() }` with
/// `.presentationDetents([.medium, .large]).formSheetSizing()`.
Future<void> showManageModes(BuildContext context) =>
    showDetentSheet<void>(context, builder: (context) => const ManageModesSheet());

class ManageModesSheet extends ConsumerWidget {
  const ManageModesSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final state = ref.watch(modeProvider);
    final counts = ref.watch(libraryModeMenuCountsProvider);
    return CupertinoPageScaffold(
              backgroundColor: palette.background,
              navigationBar: YorinNavigationBar(
                automaticallyImplyLeading: false,
                backgroundColor: palette.background,
                middle: Text(context.l10n.libraryModesTitle),
                trailing: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.l10n.commonDone, style: IosType.body.semibold.copyWith(color: palette.primary)),
                ),
              ),
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.only(top: Spacing.l).plusBottomInset(context),
                  children: [
                    GroupedSection(
                      separatorIndent: 56,
                      children: [
                        for (final mode in LibraryMode.values)
                          Builder(builder: (context) {
                            final on = state.flags.isOn(mode);
                            final canChange = state.flags.canTurnOff(mode);
                            return PressableRow(
                              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
                              minHeight: 56,
                              child: Row(
                                children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(color: mode.tint(palette, dark: context.isDark), borderRadius: BorderRadius.circular(7)),
                                    child: Icon(modeIcon(mode), size: 17, color: const Color(0xFFFFFFFF)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(mode.label(context.l10n), style: IosType.body.copyWith(color: palette.onSurface)),
                                        Text(
                                          on ? (modeCountLabel(counts, mode, l10n: context.l10n) ?? context.l10n.libraryModeOn) : context.l10n.commonOff,
                                          style: IosType.caption.copyWith(color: palette.secondaryText),
                                        ),
                                      ],
                                    ),
                                  ),
                                  CupertinoSwitch(
                                    value: on,
                                    activeTrackColor: palette.primary,
                                    onChanged: canChange
                                        ? (v) {
                                            if (ref.read(modeProvider.notifier).setOn(mode, v)) HapticFeedback.selectionClick();
                                          }
                                        : null,
                                  ),
                                ],
                              ),
                            );
                          }),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
                      child: Text(
                        context.l10n.libraryModesFooter,
                        style: IosType.footnote.copyWith(color: palette.secondaryText),
                      ),
                    ),
                  ],
                ),
              ),
            );
  }
}

/// SF Symbols' `chevron.down` at a bold weight (CupertinoIcons only has the thin one): a stroked V, [size] wide.
class BoldChevron extends StatelessWidget {
  const BoldChevron({super.key, required this.color, this.size = 12, this.strokeWidth = 2.2});
  final Color color;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size * 0.6), painter: _ChevronPainter(color, strokeWidth));
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color, this.strokeWidth);
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth / 2;
    final path = Path()
      ..moveTo(inset, inset)
      ..lineTo(size.width / 2, size.height - inset)
      ..lineTo(size.width - inset, inset);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color || old.strokeWidth != strokeWidth;
}

/// The Library's glass over scrolled content (the scroll-edge effect and the pinned header's slab), as the iPhone
/// draws it: a blur, its colours more saturated, mixed by [wash] with the page colour lifted towards white on a light
/// page (so it brightens) or the page colour itself on a dark one. Measured against
/// `design-reference/ios-sim/lib-scrolled-light`, where the covers show through in light, saturated colours.
ImageFilter libraryGlassFilter(Color page, {required double sigma, required double wash, double saturation = 1.7}) {
  final dark = page.computeLuminance() < 0.2;
  final tint = dark ? page : Color.lerp(page, const Color(0xFFFFFFFF), 0.6)!;
  const luma = [0.2126, 0.7152, 0.0722];
  final k = 1 - wash;
  final target = [tint.r, tint.g, tint.b];
  final matrix = <double>[
    for (var channel = 0; channel < 3; channel++) ...[
      for (var i = 0; i < 3; i++) k * ((1 - saturation) * luma[i] + (i == channel ? saturation : 0)),
      0,
      wash * target[channel] * 255,
    ],
    0, 0, 0, 1, 0,
  ];
  return ImageFilter.compose(
    outer: ColorFilter.matrix(matrix),
    inner: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.mirror),
  );
}

/// The scroll-edge effect behind the Library's toolbar: once the content scrolls under the status bar and the
/// toolbar, it shows through as a strong, brightened, saturated blur ([libraryGlassFilter]), easing out
/// [NavBarMetrics.edgeFade] below the bar. The manga library uses it only with "Scroll away" category headers (iOS
/// `scrollEdgeEffectStyle(.hard)`); with headers that stick, the bar has nothing behind it and a pinned header's
/// slab ([PinnedHeaderDelegate]) rises behind the bar instead, as one piece.
class LibraryScrollEdge extends StatelessWidget {
  const LibraryScrollEdge({super.key, required this.visible, required this.height, required this.color});

  final bool visible;

  /// The status bar and the toolbar row.
  final double height;

  /// The page colour.
  final Color color;

  @override
  Widget build(BuildContext context) {
    const fade = NavBarMetrics.edgeFade;
    Widget band(double top, double bandHeight, double sigma, double wash, double saturation) => Positioned(
          left: 0,
          right: 0,
          top: top,
          height: bandHeight,
          child: ClipRect(
            // One shared backdrop read for the four bands (they do not overlap; see [BackdropGroup]).
            child: GlassBackdrop(grouped: true, 
              filter: libraryGlassFilter(color, sigma: sigma, wash: wash, saturation: saturation),
              child: const SizedBox.expand(),
            ),
          ),
        );
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: SizedBox(
          height: height + fade,
          child: BackdropGroup(
            child: Stack(
              fit: StackFit.expand,
              children: [
                band(0, height, 16, 0.46, 1.8),
                // Under the bar, in three steps, so the edge eases out rather than ending on a line.
                band(height, fade / 3, 10, 0.27, 1.55),
                band(height + fade / 3, fade / 3, 6, 0.14, 1.3),
                band(height + fade * 2 / 3, fade / 3, 3, 0.05, 1.1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

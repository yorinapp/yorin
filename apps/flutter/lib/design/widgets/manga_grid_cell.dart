import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';

import '../theme.dart';
import '../tokens.dart';
import 'cover_image.dart';
import 'ios_type.dart';
import 'primary_button.dart';
import '../../l10n/l10n.dart';

/// A title in a cover grid, J2K's comfortable layout as on iOS (`MangaGridCell`): the cover, then the title in
/// semibold caption on two reserved lines.
class MangaGridCell extends StatelessWidget {
  const MangaGridCell({
    super.key,
    required this.title,
    required this.coverUrl,
    this.headers = const {},
    this.dimmed = false,
    this.inLibrary = false,
    this.onTap,
  });

  /// The "In library" badge on the cover's top leading corner (iOS `CoverBadges(inLibrary:)`).
  final bool inLibrary;

  final String title;
  final String? coverUrl;
  final Map<String, String> headers;

  /// Dims the cover, as for titles already in the library while browsing.
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = IosType.caption.semibold.copyWith(color: context.palette.onSurface, height: 1.2);
    return Semantics(
      button: true,
      label: inLibrary ? context.l10n.coreInLibraryLabel(title) : title,
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                Opacity(opacity: dimmed ? 0.45 : 1, child: CoverImage(url: coverUrl, headers: headers)),
                if (inLibrary) const Positioned(left: 0, top: 0, child: Padding(padding: EdgeInsets.all(5), child: InLibraryBadge())),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: SizedBox(
                // Two lines reserved, so rows line up whatever the title length.
                height: (style.fontSize! * style.height!) * 2 + 1,
                child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: style),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `CoverBadges(inLibrary: true)`: "In library" in caption2 bold on a theme-colour capsule.
class InLibraryBadge extends StatelessWidget {
  const InLibraryBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: palette.primary,
        shape: const StadiumBorder(),
        shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 1.5, offset: Offset(0, 1))],
      ),
      child: Text(context.l10n.coreInLibrary, style: IosType.caption2.bold.copyWith(color: palette.onPrimary)),
    );
  }
}

/// Grid columns as iOS `gridColumns(size:)` (an adaptive `GridItem` with a minimum width): as many columns as fit
/// with covers at least [minCoverWidth] wide, each tall enough for its 2:3 cover and two caption lines.
class CoverGridDelegate extends SliverGridDelegate {
  const CoverGridDelegate({this.minCoverWidth = 110, this.spacing = 10, this.runSpacing = Spacing.m});

  final double minCoverWidth;
  final double spacing;
  final double runSpacing;

  /// The space under the cover: the 6-point gap and two caption lines.
  static const captionHeight = 6 + 12 * 1.2 * 2 + 1;

  int columnsFor(double width) => ((width + spacing) / (minCoverWidth + spacing)).floor().clamp(1, 12);

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final columns = columnsFor(constraints.crossAxisExtent);
    final tileWidth = (constraints.crossAxisExtent - spacing * (columns - 1)) / columns;
    final tileHeight = tileWidth / coverAspectRatio + captionHeight;
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: tileHeight + runSpacing,
      crossAxisStride: tileWidth + spacing,
      childMainAxisExtent: tileHeight,
      childCrossAxisExtent: tileWidth,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(CoverGridDelegate oldDelegate) =>
      oldDelegate.minCoverWidth != minCoverWidth || oldDelegate.spacing != spacing || oldDelegate.runSpacing != runSpacing;
}

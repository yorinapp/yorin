/// The Library's covers and rows: unread and download badges, the grid cell in J2K's three grid layouts, the list
/// row, the Continue reading card and the selection mark (iOS `MangaGridCell`, `LibraryListRow`,
/// `ContinueReadingCard`, `CoverBadges`).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/repositories/manga_repository.dart';
import '../../design/adaptive_layout.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import 'library_logic.dart';
import 'library_settings.dart';

/// What the badges on a cover show.
class CoverBadgeData {
  const CoverBadgeData({
    this.unread = 0,
    this.showUnread = 0,
    this.downloaded = false,
    this.local = false,
    this.status,
    this.stalled = false,
    this.pinned = false,
    this.language,
  });

  final int unread;

  /// 0 hidden, 1 dot, 2 count.
  final int showUnread;
  final bool downloaded;
  final bool local;

  /// The tracker status, on library covers.
  final TrackStatusBadge? status;
  final bool stalled;

  /// Pinned to the top of the library; its badge leads the row.
  final bool pinned;

  /// Android: the source's language code on the cover (not for the local source, which shows its folder).
  final String? language;

  bool get isEmpty =>
      !local && language == null && !downloaded && !stalled && !pinned && status == null && (showUnread == 0 || unread == 0);

  /// What VoiceOver reads for a cover (iOS `CoverBadges.spokenLabel(title:)`): "Berserk, 12 unread, downloaded,
  /// Reading, Stalled".
  String spokenLabel(String title, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    return [
      title,
      if (showUnread != 0 && unread > 0) s.detailsUnreadCount(unread),
      if (downloaded) s.detailsSpokenDownloaded,
      if (local) s.librarySpokenLocal,
      if (language case final code?) code.toUpperCase(),
      if (pinned) s.libraryPinned,
      if (status case final status?) status.label(s),
      if (stalled) s.libraryStalled,
    ].where((part) => part.isNotEmpty).join(', ');
  }
}

/// J2K's cover badges, top leading: stalled, local, downloaded, then the unread count or dot.
class CoverBadges extends StatelessWidget {
  const CoverBadges(this.data, {super.key});
  final CoverBadgeData data;

  static const _neutral = Color(0x9E000000);

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    Widget capsule(Color background, Color foreground, Widget child) => Container(
          constraints: const BoxConstraints(minWidth: 20, minHeight: 18),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: background,
            shape: const StadiumBorder(),
            shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 1.5, offset: Offset(0, 1))],
          ),
          child: DefaultTextStyle.merge(style: IosType.caption2.bold.tabular.copyWith(color: foreground), child: IconTheme(data: IconThemeData(color: foreground, size: 11), child: child)),
        );
    Widget circle(Color background, Widget child) => Container(
          width: 18,
          height: 18,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 1.5, offset: Offset(0, 1))],
          ),
          child: child,
        );
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // iOS: an 18-point circle on the neutral fill with a 9-point bold `pin.fill`, first in the row.
          if (data.pinned) ...[
            Semantics(
              label: context.l10n.libraryPinned,
              child: circle(_neutral, const Icon(CupertinoIcons.pin_fill, size: 10, color: Color(0xF2FFFFFF))),
            ),
            const SizedBox(width: 3),
          ],
          if (data.status case final status?) ...[
            Semantics(
              label: status.title,
              child: circle(_statusColor(status).withValues(alpha: 0.9), Icon(_statusIcon(status), size: 8, color: const Color(0xFFFFFFFF))),
            ),
            const SizedBox(width: 3),
          ],
          // iOS: an 18-point circle on the neutral fill with a 9-point bold `moon.zzz.fill`.
          if (data.stalled) ...[
            Semantics(label: context.l10n.libraryStalled, child: circle(_neutral, const Icon(CupertinoIcons.moon_zzz_fill, size: 10, color: Color(0xF2FFFFFF)))),
            const SizedBox(width: 3),
          ],
          if (data.local) ...[
            Semantics(label: context.l10n.libraryLocal, child: capsule(_neutral, const Color(0xFFFFFFFF), const Icon(CupertinoIcons.folder_fill))),
            const SizedBox(width: 3),
          ],
          if (data.downloaded) ...[
            Semantics(label: context.l10n.readerHandoffDownloaded, child: capsule(_neutral, const Color(0xFFFFFFFF), const Icon(CupertinoIcons.arrow_down))),
            const SizedBox(width: 3),
          ],
          if (data.language case final code?) ...[
            Semantics(label: code.toUpperCase(), child: capsule(_neutral, const Color(0xFFFFFFFF), Text(code.toUpperCase()))),
            const SizedBox(width: 3),
          ],
          if (data.showUnread == 2 && data.unread > 0)
            Semantics(label: context.l10n.detailsUnreadCount(data.unread), child: capsule(palette.primary, palette.onPrimary, Text('${data.unread}')))
          else if (data.showUnread == 1 && data.unread > 0)
            Semantics(
              label: context.l10n.libraryFilterUnread,
              child: Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: palette.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xE6FFFFFF), width: 1.5),
                  boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 1.5, offset: Offset(0, 1))],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// iOS `TrackStatusBadge.systemImage`.
IconData _statusIcon(TrackStatusBadge status) => switch (status) {
      TrackStatusBadge.planToRead => CupertinoIcons.bookmark_fill,
      TrackStatusBadge.reading => CupertinoIcons.book_fill,
      TrackStatusBadge.onHold => CupertinoIcons.pause_fill,
      TrackStatusBadge.dropped => CupertinoIcons.xmark,
      TrackStatusBadge.completed => CupertinoIcons.checkmark_alt,
    };

/// iOS `TrackStatusBadge.color`: the system colours.
Color _statusColor(TrackStatusBadge status) => switch (status) {
      TrackStatusBadge.planToRead => CupertinoColors.systemBlue,
      TrackStatusBadge.reading => CupertinoColors.systemTeal,
      TrackStatusBadge.onHold => CupertinoColors.systemOrange,
      TrackStatusBadge.dropped => CupertinoColors.systemRed,
      TrackStatusBadge.completed => CupertinoColors.systemGreen,
    };

/// The selection mark in a corner, as iOS `selectionMark(_:)`: SF `circle` / `checkmark.circle.fill` at title3
/// semibold (22 points across, a 2-point white ring) over a circle filled 2 points in with black at 25% (the theme
/// colour when selected), with a 2-point shadow 1 point down. SwiftUI's shadow follows the drawn alpha, so the
/// translucent inside only casts a faint one.
class SelectionMark extends StatelessWidget {
  const SelectionMark({super.key, required this.selected});
  final bool selected;

  static const double size = 22;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SelectionMarkPainter(selected ? palette.primary : null),
        child: selected ? Center(child: Icon(CupertinoIcons.checkmark_alt, size: 15, color: palette.onPrimary)) : null,
      ),
    );
  }
}

class _SelectionMarkPainter extends CustomPainter {
  _SelectionMarkPainter(this.fill);

  /// The theme colour when selected, null for the empty ring.
  final Color? fill;

  static const _ring = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final ringRadius = outer - _ring / 2;
    final inner = outer - 2;
    final shadow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
    final shadowCenter = center + const Offset(0, 1);
    if (fill != null) {
      // Opaque: one solid shadow under the whole disc.
      canvas.drawCircle(shadowCenter, outer, shadow..color = const Color(0x4D000000));
      canvas.drawCircle(center, outer, Paint()..color = fill!);
      return;
    }
    // The ring casts the full shadow, the 25% fill a quarter of it.
    canvas.drawCircle(shadowCenter, inner, Paint()..color = const Color(0x13000000)..maskFilter = shadow.maskFilter);
    canvas.drawCircle(
      shadowCenter,
      ringRadius,
      Paint()
        ..color = const Color(0x4D000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = _ring
        ..maskFilter = shadow.maskFilter,
    );
    canvas.drawCircle(center, inner, Paint()..color = const Color(0x40000000));
    canvas.drawCircle(
      center,
      ringRadius,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = _ring,
    );
  }

  @override
  bool shouldRepaint(_SelectionMarkPainter old) => old.fill != fill;
}

/// The image headers of a manga's source (Referer, User-Agent), if the source is loaded.
Map<String, String> sourceHeaders(WidgetRef ref, int sourceId) =>
    ref.watch(sourceByIdProvider(sourceId))?.headers ?? const {};

/// Grid columns as iOS `gridColumns(size:width:spacing:)` for the library: as many as fit with covers at least
/// [minCoverWidth] wide, each tall enough for its 2:3 cover and [captionHeight].
class LibraryGridDelegate extends SliverGridDelegate {
  const LibraryGridDelegate({required this.minCoverWidth, this.spacing = 12, this.runSpacing = 16, this.captionHeight = 0});

  final double minCoverWidth;
  final double spacing;
  final double runSpacing;
  final double captionHeight;

  /// The space under a comfortable cover: the 6-point gap and two caption lines.
  static const comfortableCaption = 6 + 12 * 1.2 * 2 + 1;

  /// [comfortableCaption] at the text size in use, so two larger caption lines still fit.
  static double comfortableCaptionOf(BuildContext context) => 6 + MediaQuery.textScalerOf(context).scale(12) * 1.2 * 2 + 1;

  int columnsFor(double width) => ((width + spacing) / (minCoverWidth + spacing)).floor().clamp(1, 16);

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
  bool shouldRelayout(LibraryGridDelegate old) =>
      old.minCoverWidth != minCoverWidth || old.spacing != spacing || old.runSpacing != runSpacing || old.captionHeight != captionHeight;
}

/// A series in a grid, in one of J2K's layouts: compact puts the title over the cover on a dark gradient,
/// comfortable under it, cover only leaves it out.
class LibraryGridCell extends ConsumerWidget {
  const LibraryGridCell({
    super.key,
    required this.item,
    required this.title,
    required this.layout,
    required this.badges,
    required this.onTap,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
    this.highlighted = false,
    this.onContinue,
  });

  final LibraryManga item;
  final String title;
  final LibraryLayout layout;
  final CoverBadgeData badges;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool selected;
  final bool highlighted;

  /// Android's continue-reading button on the cover; null hides it.
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final style = IosType.caption.semibold.copyWith(color: palette.onSurface, height: 1.2);
    final headers = sourceHeaders(ref, item.manga.source);
    final cover = Stack(
      children: [
        CoverImage(url: item.manga.thumbnailUrl, headers: headers),
        if (layout == LibraryLayout.compactGrid)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(Radii.cover)),
              child: Container(
                padding: const EdgeInsets.fromLTRB(7, 24, 7, 6),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x8C000000), Color(0xCC000000)],
                    stops: [0, 0.5, 1],
                  ),
                ),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption.semibold.copyWith(color: const Color(0xFFFFFFFF), shadows: const [Shadow(color: Color(0x80000000), blurRadius: 2, offset: Offset(0, 1))]),
                ),
              ),
            ),
          ),
        // iOS keeps the badges while selecting; the mark overlays the top trailing corner, 6 points in.
        Positioned(top: 0, left: 0, child: CoverBadges(badges)),
        if (onContinue != null && !selecting) Positioned(right: 6, bottom: 6, child: ContinueReadingButton(onPressed: onContinue!)),
        if (selecting) Positioned(top: 6, right: 6, child: SelectionMark(selected: selected)),
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      label: badges.spokenLabel(title, l10n: context.l10n),
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: PressableScale(
          onPressed: onTap,
          child: AnimatedScale(
            scale: selected ? 0.93 : 1,
            duration: const Duration(milliseconds: 200),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: highlighted
                  ? BoxDecoration(borderRadius: BorderRadius.circular(Radii.chip), border: Border.all(color: palette.primary, width: 2.5))
                  : const BoxDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  cover,
                  if (layout == LibraryLayout.comfortableGrid) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: SizedBox(
                        height: MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height! * 2 + 1,
                        child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: style),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin rounded bar showing a fraction (`ReadingProgressBar`).
class ReadingProgressBar extends StatelessWidget {
  const ReadingProgressBar({super.key, required this.fraction, required this.fill, required this.track});
  final double fraction;
  final Color fill;
  final Color track;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: LayoutBuilder(builder: (context, box) {
          final clamped = fraction.clamp(0.0, 1.0);
          // Nothing read shows an empty track rather than a stub.
          final width = clamped > 0 ? (box.maxWidth * clamped).clamp(4.0, box.maxWidth) : 0.0;
          return Container(
            height: 4,
            width: box.maxWidth,
            decoration: ShapeDecoration(color: track, shape: const StadiumBorder()),
            alignment: Alignment.centerLeft,
            child: Container(width: width, height: 4, decoration: ShapeDecoration(color: fill, shape: const StadiumBorder())),
          );
        }),
      );
}

/// A series in the Continue reading row: the cover with a progress bar along its bottom, the title and how many
/// chapters are left.
class ContinueReadingCard extends ConsumerWidget {
  const ContinueReadingCard({super.key, required this.item, required this.title, required this.onTap, this.subtitle});
  final LibraryManga item;
  final String title;
  final VoidCallback onTap;

  /// Replaces "N chapters left".
  final String? subtitle;

  /// The tablet's wide card (the approved redesign): a 16:9 crop of the cover with the title and what is left over a
  /// fade, the reading progress along the foot and a play button.
  Widget _wide(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    const width = 300.0;
    final line = subtitle ?? LibraryLogic.chaptersLeft(item.unread, l10n: context.l10n);
    return Semantics(
      button: true,
      label: '$title, $line',
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: SizedBox(
          width: width,
          height: width * 9 / 16,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: palette.onSurface.withValues(alpha: 0.1)),
                OverflowBox(
                  maxWidth: width,
                  maxHeight: width / coverAspectRatio,
                  child: CoverImage(url: item.manga.thumbnailUrl, headers: sourceHeaders(ref, item.manga.source), radius: 0, framed: false),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)]),
                  ),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: const Icon(CupertinoIcons.play_fill, color: Color(0xFFFFFFFF), size: 16),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.bold.copyWith(color: const Color(0xFFFFFFFF))),
                      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: const Color(0xCCFFFFFF))),
                    ],
                  ),
                ),
                Positioned(left: 0, right: 0, bottom: 0, child: ReadingProgressBar(fraction: item.readFraction, fill: palette.primary, track: const Color(0x4DFFFFFF))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    if (AdaptiveLayout.isPadRegular(context)) return _wide(context, ref);
    final width = (100 * MediaQuery.textScalerOf(context).scale(1)).clamp(100.0, 180.0);
    final caption = IosType.caption.semibold.copyWith(color: palette.onSurface, height: 1.2);
    return Semantics(
      button: true,
      label: '$title, ${subtitle ?? LibraryLogic.chaptersLeft(item.unread, l10n: context.l10n)}',
      excludeSemantics: true,
      child: PressableScale(
        onPressed: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  CoverImage(url: item.manga.thumbnailUrl, headers: sourceHeaders(ref, item.manga.source)),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(Radii.cover)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x8C000000)]),
                        ),
                        child: ReadingProgressBar(fraction: item.readFraction, fill: const Color(0xFFFFFFFF), track: const Color(0x4DFFFFFF)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: caption.fontSize! * caption.height! * 2, child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: caption)),
                    const SizedBox(height: 1),
                    Text(
                      subtitle ?? LibraryLogic.chaptersLeft(item.unread, l10n: context.l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption2.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A series as a list-layout row: the cover, title, author and source, a reading progress bar with the read count;
/// the badges sit on the trailing side.
class LibraryListRow extends ConsumerWidget {
  const LibraryListRow({
    super.key,
    required this.item,
    required this.title,
    required this.sourceName,
    required this.badges,
    required this.onTap,
    this.onLongPress,
    this.selecting = false,
    this.selected = false,
    this.onContinue,
  });

  final LibraryManga item;
  final String title;
  final String? sourceName;
  final CoverBadgeData badges;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selecting;
  final bool selected;

  /// Android's continue-reading button at the row's end; null hides it.
  final VoidCallback? onContinue;

  String get _subtitle => [
        for (final s in [item.manga.author, sourceName])
          if (s != null && s.isNotEmpty) s,
      ].join(' · ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final card = palette.card(dark: context.isDark);
    final accent = palette.readableAccent(card);
    final subtitle = _subtitle;
    return Semantics(
      button: true,
      selected: selected,
      label: [
        badges.spokenLabel(title, l10n: context.l10n),
        subtitle,
        if (item.totalChapters > 0) context.l10n.libraryChaptersRead(item.read, item.totalChapters),
      ]
          .where((s) => s.isNotEmpty)
          .join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: ColoredBox(
          color: selected ? palette.primary.withValues(alpha: 0.12) : const Color(0x00000000),
          // iOS overlays the selection mark on the trailing edge, 14 points in, over the row (badges included).
          child: Stack(
            alignment: AlignmentDirectional.centerEnd,
            children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                SizedBox(width: 48, child: CoverImage(url: item.manga.thumbnailUrl, headers: sourceHeaders(ref, item.manga.source), radius: 6)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                      ],
                      if (item.totalChapters > 0) ...[
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 90),
                              child: SizedBox(
                                width: 90,
                                child: ReadingProgressBar(fraction: item.readFraction, fill: accent, track: palette.onSurface.withValues(alpha: 0.1)),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('${item.read}/${item.totalChapters}', style: IosType.caption2.medium.tabular.copyWith(color: palette.secondaryText)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                if (!badges.isEmpty) CoverBadges(badges),
                if (onContinue != null && !selecting) ...[
                  const SizedBox(width: 8),
                  ContinueReadingButton(onPressed: onContinue!),
                ],
              ],
            ),
          ),
              if (selecting) Padding(padding: const EdgeInsetsDirectional.only(end: 14), child: SelectionMark(selected: selected)),
            ],
          ),
        ),
      ),
    );
  }
}

/// iOS `TrackStatusBadge.systemImage`, for chips outside the cover badges (the update preview's rows).
IconData trackStatusIcon(TrackStatusBadge status) => _statusIcon(status);

/// iOS `TrackStatusBadge.color`, for chips outside the cover badges.
Color trackStatusColor(TrackStatusBadge status) => _statusColor(status);

/// Android's continue-reading button on a cover (Mihon `ContinueReadingButton`): a small rounded play button in the
/// accent colour that opens the next unread chapter.
class ContinueReadingButton extends StatelessWidget {
  const ContinueReadingButton({super.key, required this.onPressed, this.size = 30});
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: context.l10n.libraryContinueReading,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: palette.primary.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(8)),
          child: Icon(CupertinoIcons.play_fill, size: size * 0.55, color: palette.onPrimary),
        ),
      ),
    );
  }
}

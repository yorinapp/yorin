/// Shared pieces of the media screens: posters, stills, skeletons, headers (ports of `MediaCells.swift`,
/// `DiscoverComponents.swift`).
library;

import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../data/db/repositories/media_repository.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/source_image.dart';
import 'media_target.dart';
import '../../l10n/l10n.dart';

abstract final class DiscoverMetrics {
  static const posterWidth = 118.0;
}

/// A deterministic gradient from a title, the cover while it loads or when there is none (`MediaPlaceholder`).
class MediaPlaceholderBox extends StatelessWidget {
  const MediaPlaceholderBox({super.key, required this.seed, this.icon});
  final String seed;
  final IconData? icon;

  /// iOS's hue for [seed], 0 to 1: a 64-bit FNV-1a-style mix of the Unicode scalars (`&*` wraps at 2^64), mod 10007.
  /// Done on 32-bit halves so it gives the same colour on every platform, the web included.
  static double hueOf(String seed) {
    var hi = 0;
    var lo = 1469598103;
    // 1099511628211 = 0x100_000001B3.
    const pHi = 0x100;
    const pLo = 0x1B3;
    for (final rune in seed.runes) {
      lo ^= rune;
      final low = lo * pLo;
      final carry = low ~/ 0x100000000;
      hi = (hi * pLo + lo * pHi + carry) & 0xFFFFFFFF;
      lo = low & 0xFFFFFFFF;
    }
    // (hi * 2^32 + lo) mod 10007, with 2^32 mod 10007 folded in.
    final mod = ((hi % 10007) * (0x100000000 % 10007) + lo) % 10007;
    return mod / 10007;
  }

  @override
  Widget build(BuildContext context) {
    final hue = hueOf(seed) * 360;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HSVColor.fromAHSV(1, hue, 0.55, 0.55).toColor(),
            HSVColor.fromAHSV(1, (hue + 29) % 360, 0.7, 0.3).toColor(),
          ],
        ),
      ),
      child: icon == null ? null : Center(child: Icon(icon, size: 24, color: const Color(0x59FFFFFF))),
    );
  }
}

/// An image that fills its box over a placeholder.
class MediaImage extends StatelessWidget {
  const MediaImage({super.key, required this.url, required this.seed, this.headers = const {}});
  final String? url;
  final String seed;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final placeholder = MediaPlaceholderBox(seed: seed);
    final url = this.url;
    if (url == null || url.isEmpty) return placeholder;
    return LayoutBuilder(
      builder: (context, box) => Image(
        image: sourceImageProvider(url, headers: headers, cacheWidth: decodeWidth(context, box.maxWidth)),
        fit: BoxFit.cover,
        width: box.maxWidth,
        height: box.maxHeight,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, sync) => frame == null && !sync ? placeholder : child,
        errorBuilder: (context, error, stack) => placeholder,
      ),
    );
  }
}

/// A 2:3 poster (`MediaPoster`).
class MediaPoster extends StatelessWidget {
  const MediaPoster({super.key, required this.title, required this.coverUrl, this.radius = Radii.cover});
  final String title;
  final String? coverUrl;
  final double radius;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: coverAspectRatio,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: context.palette.onSurface.withValues(alpha: 0.08), width: 0.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: MediaImage(url: coverUrl, seed: title),
          ),
        ),
      );
}

/// A 16:9 still (`MediaStill`).
class MediaStill extends StatelessWidget {
  const MediaStill({super.key, required this.url, this.seed = '', this.radius = 10});
  final String? url;
  final String seed;
  final double radius;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: MediaImage(url: url, seed: seed)),
      );
}

/// A poster with its title and a caption underneath (`MediaPosterCell`).
class MediaPosterCell extends StatelessWidget {
  const MediaPosterCell({
    super.key,
    required this.title,
    required this.coverUrl,
    this.subtitle,
    this.inLibrary = false,
    this.onTap,
    this.onLongPress,
  });

  final String title;
  final String? coverUrl;
  final String? subtitle;
  final bool inLibrary;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final titleStyle = IosType.caption.semibold.copyWith(color: palette.onSurface, height: 1.2);
    final subStyle = IosType.caption2.copyWith(color: palette.secondaryText, height: 1.2);
    return Semantics(
      button: true,
      label: [title, ?subtitle].join(', '),
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: PressableScale(
          onPressed: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  MediaPoster(title: title, coverUrl: coverUrl),
                  if (inLibrary)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(6)),
                        child: Text(context.l10n.mediaInLibrary, style: IosType.caption2.semibold.copyWith(color: palette.onPrimary)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: titleStyle),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 2, 2, 0),
                  child: Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: subStyle),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class MediaProgressBar extends StatelessWidget {
  const MediaProgressBar({super.key, required this.value, required this.tint, this.height = 4});
  final double value;
  final Color tint;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.mediaPercentWatched((value * 100).round()),
        child: SizedBox(
          height: height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(height),
            child: Stack(children: [
              const Positioned.fill(child: ColoredBox(color: Color(0x40FFFFFF))),
              FractionallySizedBox(widthFactor: value.clamp(0, 1), heightFactor: 1, child: ColoredBox(color: tint)),
            ]),
          ),
        ),
      );
}

/// A Continue watching card: the episode's still, its progress, the title and "S1·E5 · 12m left".
class ContinueWatchingCard extends StatelessWidget {
  const ContinueWatchingCard({super.key, required this.item, this.width = 260});
  final MediaHistoryItem item;
  final double? width;

  String _caption(L10n l10n) {
    final e = item.episode;
    final label = MediaTimeText.episodeLabel(number: e.episodeNumber, season: e.seasonNumber);
    final left = item.remainingMs;
    return left > 0 ? '$label · ${l10n.mediaTimeLeft(MediaCountdown.leftText(left, l10n))}' : label;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final e = item.episode;
    final progress = e.durationMs > 0 ? e.positionMs / e.durationMs : 0.0;
    final still = e.previewUrl ?? item.media.backgroundUrl ?? item.media.thumbnailUrl;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              MediaStill(url: still, seed: item.media.title),
              Container(
                width: 44,
                height: 44,
                // iOS: `.ultraThinMaterial` glass, a light grey over the still.
                decoration: const BoxDecoration(color: Color(0x59FFFFFF), shape: BoxShape.circle),
                child: const Icon(CupertinoIcons.play_fill, color: Color(0xFFFFFFFF), size: 20),
              ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: MediaProgressBar(value: progress, tint: palette.primary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(item.media.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
          // iOS: the card's VStack(spacing: 6) also sits between the title and the caption.
          const SizedBox(height: 6),
          Text(_caption(context.l10n),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
        ],
      ),
    );
  }
}

/// The tablet's Continue watching card (the approved redesign): a wide 16:9 still with the play button, and the
/// title and "E5 · 11 min left" over a fade at its foot, the progress along its bottom edge.
class TabletContinueCard extends StatelessWidget {
  const TabletContinueCard({super.key, required this.item, this.width = 300});
  final MediaHistoryItem item;
  final double width;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final e = item.episode;
    final label = MediaTimeText.episodeLabel(number: e.episodeNumber, season: e.seasonNumber);
    final left = item.remainingMs;
    final caption = left > 0 ? '$label · ${context.l10n.mediaTimeLeft(MediaCountdown.leftText(left, context.l10n))}' : label;
    final progress = e.durationMs > 0 ? e.positionMs / e.durationMs : 0.0;
    final still = e.previewUrl ?? item.media.backgroundUrl ?? item.media.thumbnailUrl;
    return SizedBox(
      width: width,
      height: width * 9 / 16,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MediaStill(url: still, seed: item.media.title),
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
                  Text(item.media.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.bold.copyWith(color: const Color(0xFFFFFFFF))),
                  Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: const Color(0xCCFFFFFF))),
                ],
              ),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: MediaProgressBar(value: progress, tint: palette.primary, height: 3)),
          ],
        ),
      ),
    );
  }
}

/// A pulsing grey block (`SkeletonShape`).
class SkeletonShape extends StatefulWidget {
  const SkeletonShape({super.key, this.radius = 8, this.width, this.height});
  final double radius;
  final double? width;
  final double? height;

  @override
  State<SkeletonShape> createState() => _SkeletonShapeState();
}

class _SkeletonShapeState extends State<SkeletonShape> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.palette.onSurface.withValues(alpha: 0.1);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Opacity(
        opacity: ui.lerpDouble(1, 0.5, _controller.value)!,
        child: Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(widget.radius)),
        ),
      ),
    );
  }
}

class PosterRowSkeleton extends StatelessWidget {
  const PosterRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.mediaLoading,
        child: SizedBox(
          height: DiscoverMetrics.posterWidth / coverAspectRatio + 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 4,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, _) => SizedBox(
              width: DiscoverMetrics.posterWidth,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(aspectRatio: coverAspectRatio, child: SkeletonShape()),
                  SizedBox(height: 6),
                  SkeletonShape(radius: 4, width: 90, height: 10),
                  SizedBox(height: 6),
                  SkeletonShape(radius: 4, width: 60, height: 8),
                ],
              ),
            ),
          ),
        ),
      );
}

/// A row's title with an optional caption and "See all" (`DiscoverHeader`).
class DiscoverHeader extends StatelessWidget {
  const DiscoverHeader({super.key, required this.title, this.caption, this.onSeeAll});
  final String title;
  final String? caption;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      header: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSeeAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosType.title2.copyWith(fontWeight: FontWeight.w600, color: palette.onSurface)),
                    if (caption != null)
                      Text(caption!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              if (onSeeAll != null) ...[
                const SizedBox(width: 8),
                Text(context.l10n.mediaSeeAll, style: IosType.body.copyWith(color: palette.primary)),
                const SizedBox(width: 3),
                Icon(CupertinoIcons.chevron_right, size: 13, color: palette.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "Couldn't load X" with Retry (`RowFailedLine`).
class RowFailedLine extends StatelessWidget {
  const RowFailedLine({super.key, required this.title, required this.onRetry});
  final String title;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(context.l10n.mediaCouldNotLoadRow(title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          ),
          GestureDetector(
            onTap: onRetry,
            behavior: HitTestBehavior.opaque,
            child: Text(context.l10n.commonRetry, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
          ),
        ],
      ),
    );
  }
}

/// A small capsule label (`TagCapsule`).
class TagCapsule extends StatelessWidget {
  const TagCapsule({super.key, required this.text, this.tint, this.filled = false});
  final String text;
  final Color? tint;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final color = tint ?? context.palette.secondaryText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: filled ? color : color.withValues(alpha: 0.14),
      ),
      child: Text(text,
          maxLines: 1, style: IosType.caption2.semibold.copyWith(color: filled ? const Color(0xFFFFFFFF) : color)),
    );
  }
}

/// The genre chips of Discover (`GenreChips`).
class GenreChips extends StatelessWidget {
  const GenreChips({super.key, required this.genres, required this.onPick});
  final List<String> genres;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: genres.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => onPick(genres[i]),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.onSurface.withValues(alpha: 0.07)),
            child: Text(genres[i], style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
          ),
        ),
      ),
    );
  }
}

/// A rounded-grey capsule action (`Show all 25`, chips).
class SoftCapsule extends StatelessWidget {
  const SoftCapsule({super.key, required this.label, this.onTap, this.trailing, this.selected = false});
  final String label;
  final VoidCallback? onTap;
  final IconData? trailing;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: selected ? palette.primary : palette.onSurface.withValues(alpha: 0.07),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              style: IosType.footnote.copyWith(
                  fontWeight: FontWeight.w500, color: selected ? palette.onPrimary : palette.onSurface)),
          if (trailing != null) ...[
            const SizedBox(width: 4),
            Icon(trailing, size: 11, color: palette.onSurface),
          ],
        ]),
      ),
    );
  }
}

/// The parts of Modern Browse (iOS `ModernComponents.swift`, `ModernHero.swift`, `MangaShelfStore`): a source's shelf
/// loaded through its listing (three at a time, kept 20 minutes), shelf cards in the three card styles and three cover
/// sizes, the featured carousel, and the source tiles of the pinned strip and the all-sources grid.
library;

import 'package:yorin/design/widgets/glass.dart' show GlassBackdrop;
import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/primary_button.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../design/widgets/states.dart' show describeError;
import '../../design/widgets/source_image.dart';
import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import '../media_show/media_widgets.dart' show SkeletonShape;
import '../settings/browse_layout.dart';
import '../sources/source_health.dart';
import '../sources/source_widgets.dart';
import 'source_sections.dart' show languageName, sortedLanguages;
import '../../l10n/l10n.dart';

// MARK: Shelf store

/// A shelf: a source's first page of Popular or Latest.
typedef ShelfKey = ({int source, bool latest});

/// Lets at most [limit] shelves load at once, so opening Browse doesn't fire every source together.
class ShelfLoadLimiter {
  ShelfLoadLimiter(this.limit);
  final int limit;
  int _running = 0;
  final _waiting = <Completer<void>>[];

  Future<T> run<T>(Future<T> Function() work) async {
    if (_running >= limit) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await work();
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }
}

final _limiter = ShelfLoadLimiter(3);

/// How long a loaded shelf is kept across mode switches and tab changes.
const shelfFreshFor = Duration(minutes: 20);

/// The first page of a source's Popular or Latest, up to 20 titles. Kept for [shelfFreshFor] after the last listener
/// left; `ref.invalidate` reloads it.
final mangaShelfProvider = FutureProvider.family<List<SourceManga>, ShelfKey>((ref, key) async {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() => timer = Timer(shelfFreshFor, link.close));
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
  final source = ref.read(sourceByIdProvider(key.source));
  if (source == null) throw StateError('This source is not installed.');
  final health = ref.read(sourceHealthProvider.notifier);
  try {
    final page = await _limiter.run(() => key.latest ? source.latest(1) : source.popular(1));
    health.record(source.id, SourceOperation.browse);
    return page.mangas.take(20).toList();
  } catch (error) {
    health.record(source.id, SourceOperation.browse, error: error);
    rethrow;
  }
});

/// A title on a shelf with what its card needs besides the source's data.
class ShelfItem {
  const ShelfItem({
    required this.sourceId,
    required this.manga,
    this.subtitle,
    this.progress,
    this.headers = const {},
    this.art,
    this.inLibrary = false,
    this.badge,
    this.badgeIsLive = false,
  });
  final int sourceId;
  final SourceManga manga;
  final String? subtitle;

  /// Wide art (a banner or backdrop) for the hero; the cover when null.
  final String? art;
  final bool inLibrary;

  /// 0..1 progress in the last chapter, for Continue reading.
  final double? progress;
  final Map<String, String> headers;

  /// A time badge on the cover (iOS `ShelfItem.badge`: "LIVE", "in 2h 14m", "Tomorrow 6:30 PM"); red while live.
  final String? badge;
  final bool badgeIsLive;

  String get key => '$sourceId:${manga.url}';
}

// MARK: Headers and shelves

/// A section's title row (iOS `ModernSectionHeader`): an optional icon 10 pt before the title (title3 bold) and its
/// caption (subheadline, secondary), then the menu (a plain `ellipsis`, labelled "`<title>` options") and See all with
/// its chevron in the accent.
class ModernSectionHeader extends StatelessWidget {
  const ModernSectionHeader({super.key, required this.title, this.caption, this.icon, this.onSeeAll, this.onMenu, this.trailing});
  final Widget? trailing;
  final String title;
  final String? caption;
  final Widget? icon;
  final VoidCallback? onSeeAll;

  /// Gets the header's anchor so the menu opens beside it.
  final void Function(BuildContext anchor)? onMenu;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, Spacing.s),
      child: Row(
        children: [
          if (icon != null) ...[icon!, const SizedBox(width: 10)],
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                header: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                    if (caption != null) ...[
                      const SizedBox(height: 1),
                      Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (trailing != null) ...[trailing!, const SizedBox(width: 8)],
          if (onMenu != null)
            Builder(
              builder: (anchor) => Semantics(
                button: true,
                label: context.l10n.browseShelfOptions(title),
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onMenu!(anchor),
                  child: SizedBox.square(
                    dimension: 32,
                    child: Center(
                      child: SfSymbol(
                        'ellipsis',
                        size: 17,
                        weight: FontWeight.w600,
                        color: palette.secondaryText,
                        fallback: CupertinoIcons.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (onSeeAll != null)
            Semantics(
              button: true,
              label: context.l10n.browseSeeAllNamed(title),
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onSeeAll,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 32),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.l10n.browseSeeAll, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                      const SizedBox(width: 2),
                      SfSymbol(
                        'chevron.right',
                        size: 13,
                        weight: FontWeight.w700,
                        color: palette.primary,
                        fallback: CupertinoIcons.chevron_right,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A horizontal row of titles in the layout's card style and cover size (iOS `ModernShelf`): placeholders shaped
/// like the cards while it loads, a [ShelfFailedCard] when it fails, and nothing at all when it is empty (unless
/// [emptyText]).
class ModernShelf extends StatelessWidget {
  const ModernShelf({
    super.key,
    required this.header,
    required this.items,
    required this.style,
    required this.size,
    required this.onOpen,
    this.title = '',
    this.emptyText,
    this.loading = false,
    this.error,
    this.onRetry,
    this.onLongPress,
  });

  final Widget header;

  /// What failed, for "Couldn't load `<title>`".
  final String title;

  /// Shown under the header when the shelf is empty; null leaves an empty shelf out.
  final String? emptyText;
  final List<ShelfItem> items;
  final BrowseCardStyle style;
  final BrowseCoverSize size;
  final void Function(ShelfItem item) onOpen;
  final bool loading;
  final Object? error;
  final VoidCallback? onRetry;
  final void Function(BuildContext anchor, ShelfItem item)? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final wide = style == BrowseCardStyle.wide;
    final width = wide ? size.wideWidth : size.posterWidth;
    final coverHeight = wide ? width / 1.6 : width * 1.5;
    final captionHeight = style == BrowseCardStyle.coverTitle ? 48.0 : 0.0;
    final height = coverHeight + captionHeight;
    final Widget body;
    if (items.isEmpty && loading) {
      body = ShelfSkeleton(style: style, size: size);
    } else if (items.isEmpty && error != null) {
      body = ShelfFailedCard(title: title, message: describeError(error!), onRetry: onRetry ?? () {});
    } else if (items.isEmpty) {
      final text = emptyText;
      if (text == null) return const SizedBox.shrink();
      body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Text(text, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
      );
    } else {
      body = SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          itemCount: items.length,
          // iOS `LazyHStack(spacing: style == .wide ? 12 : 14)`.
          separatorBuilder: (_, _) => SizedBox(width: wide ? 12 : 14),
          itemBuilder: (context, i) => _ShelfCard(
            item: items[i],
            style: style,
            width: width,
            coverHeight: coverHeight,
            onTap: () => onOpen(items[i]),
            onLongPress: onLongPress == null ? null : (anchor) => onLongPress!(anchor, items[i]),
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [header, body]);
  }
}

/// Placeholders shaped like the shelf's cards while it loads (iOS `ShelfSkeleton`): five, 14 apart, with two title
/// lines under each cover in the cover-and-title style.
class ShelfSkeleton extends StatelessWidget {
  const ShelfSkeleton({super.key, required this.style, required this.size});
  final BrowseCardStyle style;
  final BrowseCoverSize size;

  @override
  Widget build(BuildContext context) {
    final width = size.posterWidth;
    return Semantics(
      label: context.l10n.browseLoading,
      excludeSemantics: true,
      child: ClipRect(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 5; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                if (style == BrowseCardStyle.wide)
                  SkeletonShape(radius: 16, width: size.wideWidth, height: size.wideWidth / 1.6)
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonShape(radius: 10, width: width, height: width * 1.5),
                      if (style == BrowseCardStyle.coverTitle) ...[
                        const SizedBox(height: 7),
                        SkeletonShape(radius: 4, width: width * 0.8, height: 10),
                        const SizedBox(height: 7),
                        SkeletonShape(radius: 4, width: width * 0.5, height: 8),
                      ],
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A shelf that couldn't load (iOS `ShelfFailedCard`): an orange warning, "Couldn't load `<title>`", why, and a
/// bordered Retry capsule, in a 16 pt card that keeps the rest of the page.
class ShelfFailedCard extends StatelessWidget {
  const ShelfFailedCard({super.key, required this.title, required this.message, required this.onRetry});
  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: ShapeDecoration(
          color: palette.card(dark: context.isDark),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: SfSymbol(
                'exclamationmark.triangle.fill',
                size: 17,
                color: CupertinoColors.systemOrange.resolveFrom(context),
                fallback: CupertinoIcons.exclamationmark_triangle_fill,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.browseCouldNotLoad(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IosType.caption.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            // `.buttonStyle(.bordered).buttonBorderShape(.capsule)`.
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              minimumSize: Size.zero,
              color: palette.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(100),
              onPressed: onRetry,
              child: Text(context.l10n.commonRetry, style: IosType.subheadline.semibold.copyWith(color: palette.readableAccent(palette.background))),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShelfCard extends StatelessWidget {
  const _ShelfCard({required this.item, required this.style, required this.width, required this.coverHeight, required this.onTap, this.onLongPress});
  final ShelfItem item;
  final BrowseCardStyle style;
  final double width;
  final double coverHeight;
  final VoidCallback onTap;
  final void Function(BuildContext anchor)? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final wide = style == BrowseCardStyle.wide;
    final cover = wide ? _wideCover(context) : CoverImage(url: item.manga.thumbnailUrl, headers: item.headers);
    final progress = item.progress;
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: item.manga.title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: onLongPress == null ? null : () => onLongPress!(anchor),
          child: PressableScale(
            onPressed: onTap,
            child: SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: width,
                    height: coverHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        cover,
                        // iOS: bottom leading on a poster, top trailing on a wide card.
                        if (item.badge case final badge?)
                          Align(
                            alignment: wide ? Alignment.topRight : Alignment.bottomLeft,
                            child: ShelfTimeBadge(text: badge, live: item.badgeIsLive),
                          ),
                        if (progress != null && progress > 0)
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 8,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: SizedBox(
                                height: 3,
                                child: Stack(children: [
                                  ColoredBox(color: const Color(0x66000000), child: SizedBox.expand()),
                                  FractionallySizedBox(widthFactor: progress.clamp(0, 1), child: ColoredBox(color: palette.primary)),
                                ]),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (style == BrowseCardStyle.coverTitle) ...[
                    const SizedBox(height: 6),
                    Text(item.manga.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.caption.semibold.copyWith(color: palette.onSurface, height: 1.2)),
                    if (item.subtitle != null)
                      Text(item.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption2.copyWith(color: palette.secondaryText)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The wide card: the cover cropped to 16:10 with the title over a fade.
  Widget _wideCover(BuildContext context) {
    final url = item.manga.thumbnailUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.card),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: context.palette.onSurface.withValues(alpha: 0.1)),
          if (url != null && url.isNotEmpty)
            Image(
              image: sourceImageProvider(url, headers: item.headers, cacheWidth: decodeWidth(context, width)),
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0.45, 1], colors: [Color(0x00000000), Color(0xCC000000)]),
            ),
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: Text(
              item.manga.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: IosType.subheadline.semibold.copyWith(color: const Color(0xFFFFFFFF)),
            ),
          ),
        ],
      ),
    );
  }
}

/// A time badge on a cover (iOS `ShelfTimeBadge`): caption2 bold white on a dark capsule, red while live, 6 in.
class ShelfTimeBadge extends StatelessWidget {
  const ShelfTimeBadge({super.key, required this.text, this.live = false});
  final String text;
  final bool live;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(6),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: live ? CupertinoColors.systemRed.resolveFrom(context) : const Color(0x9E000000),
            shape: const StadiumBorder(),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            child: Text(text, maxLines: 1, style: IosType.caption2.bold.copyWith(color: const Color(0xFFFFFFFF))),
          ),
        ),
      );
}

// MARK: Hero

/// One page of the featured carousel.
class HeroEntry {
  const HeroEntry({
    required this.item,
    this.eyebrow,
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    this.secondaryLabel,
    this.secondaryIcon,
    this.onSecondary,
  });
  final ShelfItem item;
  final String? eyebrow;
  final String primaryLabel;
  final IconData primaryIcon;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final IconData? secondaryIcon;
  final VoidCallback? onSecondary;

  String get id => item.key;
}

/// The hero's titles (iOS `HeroState`): loading (the skeleton), ready, or none (failed, or none with art).
sealed class ModernHeroFeed {
  const ModernHeroFeed();
}

class ModernHeroLoading extends ModernHeroFeed {
  const ModernHeroLoading();
}

class ModernHeroReady extends ModernHeroFeed {
  const ModernHeroReady(this.entries);
  final List<HeroEntry> entries;
}

class ModernHeroNone extends ModernHeroFeed {
  const ModernHeroNone();
}

/// The featured carousel (iOS `ModernHero`): 16:11 cards one screen wide less the gutters, 12 apart with the
/// neighbours peeking, page dots, and an advance every 7 s while the user isn't touching it (never with Reduce
/// Motion). [onCurrent] follows the visible card, for the backdrop.
class ModernHero extends StatefulWidget {
  const ModernHero({super.key, required this.entries, this.onCurrent});
  final List<HeroEntry> entries;
  final ValueChanged<HeroEntry>? onCurrent;

  static const advanceEvery = Duration(seconds: 7);

  @override
  State<ModernHero> createState() => _ModernHeroState();
}

class _ModernHeroState extends State<ModernHero> {
  PageController? _controller;
  double? _width;
  int _page = 0;
  bool _dragging = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(ModernHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page >= widget.entries.length) _page = 0;
    if (oldWidget.entries.map((e) => e.id).join('|') != widget.entries.map((e) => e.id).join('|')) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.entries.length < 2 || reduceMotion) return;
    _timer = Timer.periodic(ModernHero.advanceEvery, (_) {
      final controller = _controller;
      if (_dragging || controller == null || !controller.hasClients) return;
      final next = (_page + 1) % widget.entries.length;
      controller.animateToPage(next, duration: const Duration(milliseconds: 600), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  PageController _controllerFor(double width) {
    if (_controller == null || _width != width) {
      _controller?.dispose();
      _width = width;
      // A page is a card plus the 12-point gap, so the card stays one screen wide less the 16-point gutters.
      final fraction = ((width - 2 * ModernMetrics.gutter + 12) / width).clamp(0.1, 1.0);
      _controller = PageController(viewportFraction: fraction, initialPage: _page);
    }
    return _controller!;
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final index = _page.clamp(0, entries.length - 1);
    return Semantics(
      identifier: 'browse.modern.hero',
      container: true,
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final cardWidth = width - 2 * ModernMetrics.gutter;
              return SizedBox(
                height: cardWidth / ModernHeroCard.aspect,
                child: Listener(
                  onPointerDown: (_) => _dragging = true,
                  onPointerUp: (_) => _dragging = false,
                  onPointerCancel: (_) => _dragging = false,
                  child: PageView.builder(
                    controller: _controllerFor(width),
                    clipBehavior: Clip.none,
                    itemCount: entries.length,
                    onPageChanged: (i) {
                      setState(() => _page = i);
                      widget.onCurrent?.call(entries[i]);
                    },
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ModernHeroCard(entry: entries[i]),
                    ),
                  ),
                ),
              );
            },
          ),
          if (entries.length > 1) ...[
            const SizedBox(height: 12),
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  for (var i = 0; i < entries.length; i++)
                    AnimatedContainer(
                      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                      width: i == index ? 18 : 6,
                      height: 6,
                      decoration: ShapeDecoration(
                        color: palette.onSurface.withValues(alpha: i == index ? 0.7 : 0.18),
                        shape: const StadiumBorder(),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// iOS `ModernMetrics`.
abstract final class ModernMetrics {
  static const gutter = 16.0;
  static const sectionSpacing = 30.0;
  static const coverRadius = 10.0;
  static const cardRadius = 16.0;
  static const heroRadius = 22.0;
}

/// One hero card, 16:11 (iOS `ModernHeroCard`). With wide art the art fills it and the title sits at the bottom;
/// with only a cover, the cover blurred fills it, the cover itself leans at the right and the title and buttons sit
/// beside it.
class ModernHeroCard extends StatelessWidget {
  const ModernHeroCard({super.key, required this.entry});
  final HeroEntry entry;

  static const aspect = 16 / 11;

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    final item = entry.item;
    final art = item.art;
    final hasArt = art != null && art.isNotEmpty;
    final cover = item.manga.thumbnailUrl;
    Widget image(String? url, {int width = 600}) => url == null || url.isEmpty
        ? ColoredBox(color: context.palette.onSurface.withValues(alpha: 0.12))
        : Image(
            image: sourceImageProvider(url, headers: item.headers, cacheWidth: decodeWidth(context, width.toDouble())),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => ColoredBox(color: context.palette.onSurface.withValues(alpha: 0.12)),
          );
    final details = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (entry.eyebrow case final eyebrow? when eyebrow.isNotEmpty) ...[
            Text(
              eyebrow.toUpperCase(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: IosType.caption2.bold.copyWith(color: white.withValues(alpha: 0.75), letterSpacing: 0.8),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            item.manga.title,
            maxLines: hasArt ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            style: (hasArt ? IosType.title2 : IosType.title3).bold.copyWith(color: white),
          ),
          if (!hasArt && item.subtitle != null) ...[
            const SizedBox(height: 6),
            Text(item.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.copyWith(color: white.withValues(alpha: 0.75))),
          ],
          if ((item.progress ?? 0) > 0) ...[
            const SizedBox(height: 8),
            Semantics(
              label: context.l10n.browsePercentRead(((item.progress ?? 0) * 100).round()),
              excludeSemantics: true,
              child: Row(
                children: [
                  SizedBox(
                    width: 120,
                    height: 4,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: Stack(
                        children: [
                          Container(color: white.withValues(alpha: 0.25)),
                          FractionallySizedBox(widthFactor: item.progress!.clamp(0, 1), child: Container(color: white)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${((item.progress ?? 0) * 100).round()}%',
                    style: IosType.caption.semibold.copyWith(color: white.withValues(alpha: 0.8), fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: true,
                identifier: 'browse.modern.hero.primary',
                child: GestureDetector(
                  onTap: entry.onPrimary,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: const ShapeDecoration(color: white, shape: StadiumBorder()),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(entry.primaryIcon, size: 14, color: const Color(0xFF000000)),
                        const SizedBox(width: 6),
                        Text(entry.primaryLabel, maxLines: 1, style: IosType.subheadline.semibold.copyWith(color: const Color(0xFF000000))),
                      ],
                    ),
                  ),
                ),
              ),
              if (entry.onSecondary != null && entry.secondaryIcon != null) ...[
                const SizedBox(width: 10),
                Semantics(
                  button: true,
                  label: entry.secondaryLabel,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: entry.onSecondary,
                    child: ClipOval(
                      child: GlassBackdrop(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0x80000000),
                            shape: BoxShape.circle,
                            border: Border.all(color: white.withValues(alpha: 0.35)),
                          ),
                          child: Icon(entry.secondaryIcon, size: 17, color: white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      label: [item.manga.title, ?entry.eyebrow].join(', '),
      child: GestureDetector(
        onTap: entry.onPrimary,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ModernMetrics.heroRadius),
            boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 36, offset: Offset(0, 10))],
          ),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(ModernMetrics.heroRadius),
            child: LayoutBuilder(
              builder: (context, box) {
                final posterHeight = box.maxHeight * 0.8;
                final posterWidth = posterHeight / 1.5;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasArt)
                      image(art, width: 900)
                    else ...[
                      ClipRect(
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.clamp),
                          child: Transform.scale(scale: 1.3, child: image(cover, width: 200)),
                        ),
                      ),
                      const ColoredBox(color: Color(0x2E000000)),
                    ],
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: hasArt
                            ? const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.3, 0.62, 1],
                                colors: [Color(0x00000000), Color(0x80000000), Color(0xE0000000)],
                              )
                            : const LinearGradient(
                                begin: Alignment.centerRight,
                                end: Alignment.centerLeft,
                                colors: [Color(0x0D000000), Color(0x8C000000)],
                              ),
                      ),
                    ),
                    if (!hasArt)
                      Positioned(
                        right: 20,
                        top: (box.maxHeight - posterHeight) / 2,
                        width: posterWidth,
                        height: posterHeight,
                        child: Transform.rotate(
                          angle: 2.5 * 3.141592653589793 / 180,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: const [BoxShadow(color: Color(0x73000000), blurRadius: 28, offset: Offset(0, 8))],
                            ),
                            child: ClipRSuperellipse(
                              borderRadius: BorderRadius.circular(12),
                              child: DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: white.withValues(alpha: 0.3), width: 0.5),
                                ),
                                child: image(cover, width: 300),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      width: hasArt ? box.maxWidth : box.maxWidth - posterWidth - 30,
                      child: details,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The hero's shape while its titles load (iOS `ModernHeroSkeleton`).
class ModernHeroSkeleton extends StatelessWidget {
  const ModernHeroSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: context.l10n.browseLoading,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: ModernMetrics.gutter),
              child: AspectRatio(aspectRatio: ModernHeroCard.aspect, child: SkeletonShape(radius: ModernMetrics.heroRadius)),
            ),
            const SizedBox(height: 18),
          ],
        ),
      );
}

/// The blurred art behind the top of Modern Browse (iOS `ModernBackdrop`): the current hero's art or cover, blurred,
/// more saturated, faded out toward the bottom; it cross-fades when the hero turns.
class ModernBackdrop extends StatelessWidget {
  const ModernBackdrop({super.key, required this.url, this.headers = const {}});
  final String? url;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedSwitcher(
          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 600),
          child: url == null || url.isEmpty
              ? const SizedBox.expand()
              : SizedBox.expand(
                  key: ValueKey(url),
                  // The fade and the saturation are folded into the blur's filter (colour matrices before and after
                  // it) rather than an Opacity and a ColorFiltered around it: the same pixels, two offscreen layers
                  // fewer on every frame.
                  child: ShaderMask(
                      shaderCallback: (rect) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, 0.35, 1],
                        colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
                      ).createShader(rect),
                      blendMode: BlendMode.dstIn,
                      child: ClipRect(
                        child: ImageFiltered(
                          imageFilter: ImageFilter.compose(
                            outer: ImageFilter.compose(
                              outer: fadeFilter(context.isDark ? 0.55 : 0.45),
                              inner: ImageFilter.blur(sigmaX: 60, sigmaY: 60, tileMode: TileMode.clamp),
                            ),
                            inner: const ColorFilter.matrix(_saturation130),
                          ),
                          child: Image(
                            image: sourceImageProvider(url, headers: headers, cacheWidth: 200),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                ),
        ),
      ),
    );
  }

  /// `.saturation(1.3)`.
  static const _saturation130 = <double>[
    1.2363, -0.2145, -0.0218, 0, 0, //
    -0.0637, 1.0855, -0.0218, 0, 0,
    -0.0637, -0.2145, 1.2782, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

// MARK: Source tiles

/// A source in the pinned strip or the all-sources grid (iOS `SourceTileItem`).
class SourceTileItem {
  const SourceTileItem({
    required this.id,
    required this.name,
    this.iconUrl,
    this.iconData,
    this.subtitle,
    this.lang,
    this.pinned = false,
    this.badge,
    this.nsfw = false,
    this.byLanguage = const {},
    this.languageMenu,
  });
  final String id;
  final String name;

  /// A source in several languages: language code to the id that opens it.
  final Map<String, String> byLanguage;

  /// The "EN ▾" button while [id] is the selected source.
  final Widget? Function(String id)? languageMenu;
  final String? iconUrl;
  final SourceIconData? iconData;

  /// "English", "Movies · Shows"…
  final String? subtitle;

  /// The language code, for the grid's chips and the strip's language badge; null for add-ons.
  final String? lang;
  final bool pinned;
  final String? badge;
  final bool nsfw;

  SourceTileItem copyWith({String? id, String? lang, bool? pinned, String? badge}) => SourceTileItem(
        id: id ?? this.id,
        name: name,
        iconUrl: iconUrl,
        iconData: iconData,
        subtitle: subtitle,
        lang: lang ?? this.lang,
        pinned: pinned ?? this.pinned,
        badge: badge ?? this.badge,
        nsfw: nsfw,
        byLanguage: byLanguage,
        languageMenu: languageMenu,
      );

  SourceTileItem withBadge(String? badge) => copyWith(badge: badge);

  Iterable<String> get languages => byLanguage.isEmpty ? [?lang] : byLanguage.keys;

  /// This tile as the source of [code], or null when it has none.
  SourceTileItem? inLanguage(String code) {
    if (byLanguage[code] case final member?) return copyWith(id: member, lang: code);
    return byLanguage.isEmpty && lang == code ? this : null;
  }
}

/// iOS `BrowseLayoutLogic.languageBadges`: sources that share a name (one per language) get their language code on
/// the icon ("MULTI" for all), keyed by tile id.
Map<String, String> sourceLanguageBadges(List<SourceTileItem> sources) {
  final counts = <String, int>{};
  for (final s in sources) {
    counts.update(s.name.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
  }
  return {
    for (final s in sources)
      if ((counts[s.name.toLowerCase()] ?? 0) > 1 && (s.lang ?? '').isNotEmpty)
        s.id: s.lang == 'all' ? 'MULTI' : s.lang!.toUpperCase(),
  };
}

/// "Your sources" (iOS `SourceQuickStrip`): 60 pt icons on a card with a shadow, the pin badge and a language
/// capsule over them, the name and an optional badge ("Last used") under them, 74 wide and 14 apart, then More (a
/// dashed plus, "Add sources") that opens the extensions.
class SourceQuickStrip extends StatelessWidget {
  const SourceQuickStrip({
    super.key,
    required this.title,
    required this.sources,
    required this.onOpen,
    this.onManage,
    this.onMenu,
  });
  final String title;
  final List<SourceTileItem> sources;
  final void Function(SourceTileItem tile) onOpen;

  /// More: opens the extensions.
  final VoidCallback? onManage;
  final void Function(BuildContext anchor, SourceTileItem tile)? onMenu;

  static const _icon = 60.0;
  static const _width = 74.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final languages = sourceLanguageBadges(sources);
    final iconShape = RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(_icon * 0.22));

    Widget tile({required String name, String? badge, required Widget icon, Widget? menu}) => SizedBox(
      width: _width,
      child: Column(
        children: [
          icon,
          const SizedBox(height: 6),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.medium.copyWith(color: palette.onSurface)),
          if (badge != null) ...[
            const SizedBox(height: 6),
            Text(
              badge,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosType.caption2.semibold.copyWith(color: palette.readableAccent(palette.background)),
            ),
          ],
        ],
      ),
    );

    final children = <Widget>[
      for (final source in sources)
        Column(
          children: [
            Builder(
          builder: (anchor) => Semantics(
            button: true,
            label: [
              source.name,
              if (languages[source.id] != null) languageName(source.lang ?? ''),
              if (source.pinned) context.l10n.browsePinned,
              ?source.badge,
            ].join(', '),
            excludeSemantics: true,
            onTap: () => onOpen(source),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onOpen(source),
              onLongPress: onMenu == null ? null : () => onMenu!(anchor, source),
              child: tile(
                name: source.name,
                badge: source.badge,
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: palette.card(dark: dark),
                        shape: iconShape,
                        shadows: [BoxShadow(color: Color.fromRGBO(0, 0, 0, dark ? 0.4 : 0.12), blurRadius: 12, offset: const Offset(0, 3))],
                      ),
                      child: SourceIconView(name: source.name, lang: source.lang, size: _icon, data: source.iconData, url: source.iconUrl),
                    ),
                    if (source.pinned)
                      Positioned(
                        top: -5,
                        right: -5,
                        child: Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: palette.primary,
                            shape: CircleBorder(side: BorderSide(color: palette.background, width: 2, strokeAlign: BorderSide.strokeAlignInside)),
                          ),
                          child: SfSymbol('pin.fill', size: 10, weight: FontWeight.w700, color: palette.onPrimary, fallback: CupertinoIcons.pin_fill),
                        ),
                      ),
                    if (languages[source.id] case final language?)
                      Positioned(
                        bottom: -4,
                        right: -6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: ShapeDecoration(
                            color: const Color(0xB3000000),
                            shape: StadiumBorder(side: BorderSide(color: palette.background, width: 1.5)),
                          ),
                          child: Text(language, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFFFFFFF))),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
            ?source.languageMenu?.call(source.id),
          ],
        ),
      if (onManage != null)
        Semantics(
          button: true,
          label: context.l10n.browseAddSources,
          excludeSemantics: true,
          onTap: onManage,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onManage,
            child: tile(
              name: context.l10n.browseMoreTile,
              icon: CustomPaint(
                foregroundPainter: _DashedOutline(color: palette.primary.withValues(alpha: 0.25), radius: _icon * 0.22),
                child: Container(
                  width: _icon,
                  height: _icon,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(color: palette.card(dark: dark), shape: iconShape),
                  child: SfSymbol('plus', size: 22, weight: FontWeight.w600, color: palette.primary, fallback: CupertinoIcons.add),
                ),
              ),
            ),
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ModernSectionHeader(title: title),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.fromLTRB(Spacing.l, 6, Spacing.l, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 14), children[i]],
            ],
          ),
        ),
      ],
    );
  }
}

/// The More tile's outline: a 1 pt dashed rounded rectangle (dash 4, gap 3), inside the tile's edge.
class _DashedOutline extends CustomPainter {
  const _DashedOutline({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(metric.extractPath(d, (d + 4).clamp(0, metric.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedOutline old) => old.color != color || old.radius != radius;
}

/// "All sources" (iOS `SourcesGridSection`): "`<n>` installed" under the title, language chips (All and each
/// language) when there is more than one, then every source as a compact tile in two columns 10 apart (one at the
/// accessibility text sizes).
class SourcesGridSection extends StatefulWidget {
  const SourcesGridSection({super.key, required this.title, required this.sources, required this.onOpen, this.onMenu});
  final String title;
  final List<SourceTileItem> sources;
  final void Function(SourceTileItem tile) onOpen;
  final void Function(BuildContext anchor, SourceTileItem tile)? onMenu;

  @override
  State<SourcesGridSection> createState() => _SourcesGridSectionState();
}

class _SourcesGridSectionState extends State<SourcesGridSection> {
  String? _language;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final sources = widget.sources;
    if (sources.isEmpty) return const SizedBox.shrink();
    final languages = sortedLanguages({for (final s in sources) ...s.languages});
    final shown = _language == null ? sources : [for (final s in sources) ?s.inLanguage(_language!)];
    final accessibilitySize = MediaQuery.textScalerOf(context).scale(17) / 17 > 1.5;
    Widget chip(String title, bool selected, VoidCallback onTap) => Semantics(
      button: true,
      selected: selected,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: ShapeDecoration(
            color: selected ? palette.primary : palette.onSurface.withValues(alpha: 0.06),
            shape: const StadiumBorder(),
          ),
          child: Text(title, style: IosType.footnote.semibold.copyWith(color: selected ? palette.onPrimary : palette.onSurface)),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ModernSectionHeader(title: widget.title, caption: context.l10n.browseInstalledCount(sources.length)),
        if (languages.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
              child: Row(
                children: [
                  chip(context.l10n.browseLanguageAll, _language == null, () => setState(() => _language = null)),
                  for (final code in languages) ...[
                    const SizedBox(width: 8),
                    chip(languageName(code), _language == code, () => setState(() => _language = _language == code ? null : code)),
                  ],
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = accessibilitySize ? 1 : 2;
              final cell = (box.maxWidth - (columns - 1) * 10) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final tile in shown)
                    SizedBox(
                      width: cell,
                      child: _SourceGridTile(tile: tile, onOpen: widget.onOpen, onMenu: widget.onMenu),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One tile of [SourcesGridSection]: the icon with its health dot, the name (subheadline semibold, a red 18+) over
/// the subtitle (caption), a pin; 12/10 padding on a 14 pt card.
class _SourceGridTile extends ConsumerWidget {
  const _SourceGridTile({required this.tile, required this.onOpen, this.onMenu});
  final SourceTileItem tile;
  final void Function(SourceTileItem tile) onOpen;
  final void Function(BuildContext anchor, SourceTileItem tile)? onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final numeric = int.tryParse(tile.id);
    final dot = numeric == null ? null : ref.watch(sourceHealthStatusProvider(numeric)).dot;
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: [tile.name, ?tile.subtitle, if (tile.pinned) context.l10n.browsePinned, if (tile.nsfw) context.l10n.browseAdultContent].join(', '),
        excludeSemantics: tile.languageMenu == null,
        onTap: () => onOpen(tile),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onOpen(tile),
          onLongPress: onMenu == null ? null : () => onMenu!(anchor, tile),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: ShapeDecoration(
              color: palette.card(dark: context.isDark),
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Row(
              children: [
                SourceIconView(name: tile.name, lang: tile.lang, size: 36, data: tile.iconData, url: tile.iconUrl, dot: dot),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(tile.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                          ),
                          if (tile.nsfw) ...[
                            const SizedBox(width: 4),
                            Text('18+', style: IosType.caption2.bold.copyWith(color: CupertinoColors.systemRed.resolveFrom(context))),
                          ],
                        ],
                      ),
                      if (tile.subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(tile.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                      ],
                    ],
                  ),
                ),
                if (tile.languageMenu?.call(tile.id) case final menu?) ...[const SizedBox(width: 6), menu],
                if (tile.pinned)
                  SfSymbol('pin.fill', size: 11, color: palette.primary, fallback: CupertinoIcons.pin_fill),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// MARK: Search

/// The big search field at the top of Modern Browse, with recent searches as capsules under it (iOS
/// `ModernSearchField`): a card, 16-point corners, 50 high, a hairline that turns accent while focused, a light
/// shadow, and up to 8 recent searches.
class ModernSearchField extends StatefulWidget {
  const ModernSearchField({super.key, required this.prompt, required this.history, required this.onSubmit});
  final String prompt;
  final List<String> history;
  final ValueChanged<String> onSubmit;

  @override
  State<ModernSearchField> createState() => _ModernSearchFieldState();
}

class _ModernSearchFieldState extends State<ModernSearchField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final query = _text.text.trim();
    if (query.isEmpty) return;
    widget.onSubmit(query);
    _text.clear();
    _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final focused = _focus.hasFocus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ModernMetrics.gutter),
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: ShapeDecoration(
              color: palette.card(dark: dark),
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: focused ? palette.primary.withValues(alpha: 0.6) : palette.onSurface.withValues(alpha: 0.06)),
              ),
              shadows: [if (!dark) const BoxShadow(color: Color(0x0D000000), blurRadius: 16, offset: Offset(0, 2))],
            ),
            child: Row(
              children: [
                Icon(CupertinoIcons.search, size: 19, weight: 600, color: focused ? palette.primary : palette.secondaryText),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    identifier: 'browse.modern.search',
                    child: CupertinoTextField.borderless(
                      controller: _text,
                      focusNode: _focus,
                      placeholder: widget.prompt,
                      placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                      style: IosType.body.copyWith(color: palette.onSurface),
                      padding: EdgeInsets.zero,
                      autocorrect: false,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                ),
                if (_text.text.isNotEmpty)
                  Semantics(
                    button: true,
                    label: context.l10n.browseClear,
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: _text.clear,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Icon(CupertinoIcons.xmark_circle_fill, size: 18, color: palette.secondaryText),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (widget.history.isNotEmpty) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: ModernMetrics.gutter),
            child: Row(
              spacing: 8,
              children: [
                for (final query in widget.history.take(8))
                  Semantics(
                    button: true,
                    label: context.l10n.browseSearchAgainFor(query),
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: () => widget.onSubmit(query),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: 0.06), shape: const StadiumBorder()),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // iOS `Label(query, systemImage: "clock.arrow.circlepath")` at footnote medium.
                            SfSymbol(
                              'clock.arrow.circlepath',
                              size: 13,
                              weight: FontWeight.w500,
                              color: palette.onSurface,
                              fallback: CupertinoIcons.arrow_counterclockwise,
                            ),
                            const SizedBox(width: 5),
                            Text(query, maxLines: 1, style: IosType.footnote.copyWith(fontWeight: FontWeight.w500, color: palette.onSurface)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The Customize Browse button at the bottom of the page (iOS `CustomizeBrowseFooter`): subheadline semibold in the
/// readable accent on a 12% accent capsule.
class CustomizeBrowseFooter extends StatelessWidget {
  const CustomizeBrowseFooter({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = palette.readableAccent(palette.background);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: Semantics(
          button: true,
          identifier: 'browse.modern.customize',
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.12), shape: const StadiumBorder()),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.slider_horizontal_3, size: 15, color: accent),
                  const SizedBox(width: 6),
                  Text(context.l10n.browseCustomizeBrowse, style: IosType.subheadline.semibold.copyWith(color: accent)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pieces every Novels page shares (iOS `NovelComponents`): the book cover with its generated fallback, the
/// progress bar, chips, the error view, the skeleton grid and the colours of the Novels accent.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/source_image.dart';
import '../../../domain/novels/novel_cover_style.dart';
import '../../../domain/novels/novel_details.dart';
import '../browse/novel_hub.dart';
import '../details/novel_catalog_service.dart';
import '../novel_hooks.dart';
import '../../../l10n/l10n.dart';

/// The Novels colours: buttons, toggles, progress, the current chapter and highlights take the theme accent, as
/// Manga's do (iOS `palette.primary`); the gold ([YorinColors.novelsAccent]) stays only as the mode's identity
/// colour (the mode switcher, onboarding, What's new, cover placeholders). Also the muted text and the error red.
extension NovelColors on BuildContext {
  Color get novelsAccent => palette.primary;
  Color get novelsOnAccent => palette.onPrimary;
  Color get novelsAccentText => palette.readableAccent(palette.background);
  Color get novelsMuted => isDark ? YorinColors.novelsMutedDark : YorinColors.novelsMutedLight;
  Color get novelsError => isDark ? YorinColors.novelsErrorDark : YorinColors.novelsErrorLight;
}

extension NovelKindLabel on NovelKind {
  String label(L10n l10n) => switch (this) {
        NovelKind.web => l10n.novelsKindWebNovel,
        NovelKind.light => l10n.novelsKindLightNovel,
        NovelKind.book => l10n.novelsKindBook,
      };
}

/// Status codes as manga's (`SManga`).
String? novelStatusText(int status, L10n l10n) => switch (status) {
      1 => l10n.novelsStatusOngoing,
      2 => l10n.novelsStatusCompleted,
      3 => l10n.novelsStatusLicensed,
      4 => l10n.novelsStatusPublishingFinished,
      5 => l10n.novelsStatusCancelled,
      6 => l10n.novelsStatusOnHiatus,
      _ => null,
    };

/// A plugin's status words (`Ongoing`, `Completed`, `On Hiatus`, ...).
int? novelStatusCode(String? text) => switch (text?.toLowerCase()) {
      'ongoing' => 1,
      'completed' => 2,
      'licensed' => 3,
      'cancelled' || 'canceled' => 5,
      'on hiatus' || 'hiatus' => 6,
      'unknown' => 0,
      _ => null,
    };

/// The Newsreader serif of the generated covers (bundle `fonts/Newsreader.ttf`, see the wiring notes); a system
/// serif until it is bundled.
TextStyle novelSerif(double size) => TextStyle(
      fontFamily: 'Newsreader',
      fontFamilyFallback: const ['Georgia', 'Times New Roman', 'serif'],
      fontSize: size,
      fontWeight: FontWeight.w500,
      height: 1.2,
    );

/// A book cover (2:3). Web novels load [coverUrl]; imported books show the cover saved at import. With no cover the
/// title is set in the book serif on a tinted tile. A card of a source set to "Catalog first" asks for its catalog
/// cover; [fallbackUrl] is the title page's catalog cover, used when the plugin's is missing or fails to load.
class NovelCover extends ConsumerStatefulWidget {
  const NovelCover({
    super.key,
    required this.title,
    this.coverUrl,
    this.fileHash,
    this.headers = const {},
    this.radius = 8,
    this.lookup,
    this.fallbackUrl,
  });

  NovelCover.novel(NovelRecord novel, {Key? key, double radius = 8, String? fallbackUrl, Map<String, String> headers = const {}})
      : this(
          key: key,
          title: novel.title,
          coverUrl: novel.coverUrl,
          fileHash: novel.fileSha256 ?? _hashInUrl(novel.url),
          headers: headers,
          radius: radius,
          fallbackUrl: fallbackUrl,
          lookup: NovelCoverLookup(
            sourceId: novel.sourceId,
            url: novel.url,
            title: novel.title,
            author: novel.author,
            kind: novel.kind,
          ),
        );

  static String? _hashInUrl(String url) => url.startsWith('sha256:') ? url.substring(7) : null;

  final String title;
  final String? coverUrl;
  final String? fileHash;
  final Map<String, String> headers;
  final double radius;
  final NovelCoverLookup? lookup;
  final String? fallbackUrl;

  @override
  ConsumerState<NovelCover> createState() => _NovelCoverState();
}

class _NovelCoverState extends ConsumerState<NovelCover> {
  ImageProvider? _local;
  bool _ownFailed = false;
  bool _ownLoaded = false;

  /// The plugin's cover had not loaded after 3 s and a catalog cover exists: the catalog's stays.
  bool _slow = false;
  final _catalogFailed = <String>{};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadLocal();
    _startTimer();
    _ask();
  }

  @override
  void didUpdateWidget(NovelCover old) {
    super.didUpdateWidget(old);
    if (old.fileHash != widget.fileHash) _loadLocal();
    if (old.coverUrl != widget.coverUrl) {
      _ownFailed = false;
      _ownLoaded = false;
      _slow = false;
      _startTimer();
    }
    if (old.lookup != widget.lookup) _ask();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _ask() {
    final lookup = widget.lookup;
    if (lookup == null) return;
    Future.microtask(() {
      if (mounted) ref.read(novelCatalogCoversProvider.notifier).visible(lookup);
    });
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.coverUrl == null || (widget.fallbackUrl == null && widget.lookup == null)) return;
    _timer = Timer(const Duration(seconds: 3), () {
      if (mounted && !_ownLoaded) setState(() => _slow = true);
    });
  }

  Future<void> _loadLocal() async {
    final hash = widget.fileHash;
    if (hash == null) {
      if (_local != null) setState(() => _local = null);
      return;
    }
    final image = await ref.read(novelPlatformProvider).localCover(hash);
    if (mounted && widget.fileHash == hash) setState(() => _local = image);
  }

  @override
  Widget build(BuildContext context) {
    final lookup = widget.lookup;
    final first = lookup != null && ref.watch(novelCatalogFirstProvider).contains(lookup.sourceId);
    ref.watch(novelCatalogCoversProvider);
    var own = widget.coverUrl == null ? CoverEntryState.missing : (_ownFailed ? CoverEntryState.failed : CoverEntryState.ok);
    var catalog = (catalog: CoverCatalogState.none, cover: null as String?);
    if (first) {
      catalog = ref.read(novelCatalogCoversProvider.notifier).stateOf(lookup);
    } else if (widget.fallbackUrl != null) {
      catalog = (catalog: CoverCatalogState.match, cover: widget.fallbackUrl);
    }
    if (catalog.cover != null && _catalogFailed.contains(catalog.cover)) {
      catalog = (catalog: CoverCatalogState.matchFailed, cover: null);
    }
    if (_slow && own == CoverEntryState.ok && catalog.catalog == CoverCatalogState.match) own = CoverEntryState.failed;
    final pick = NovelCoverPick.pick(first ? CoverMode.catalog : CoverMode.source, entry: own, catalog: catalog.catalog);
    final shape = BorderRadius.circular(widget.radius);
    final palette = context.palette;

    Widget remote(String url, {required Map<String, String> headers, required VoidCallback onFailure, VoidCallback? onSuccess}) =>
        LayoutBuilder(builder: (context, box) {
          return Image(
            image: sourceImageProvider(url, headers: headers, cacheWidth: decodeWidth(context, box.maxWidth)),
            fit: BoxFit.cover,
            width: box.maxWidth,
            height: box.maxHeight,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, sync) {
              if (frame != null || sync) {
                if (onSuccess != null) WidgetsBinding.instance.addPostFrameCallback((_) => onSuccess());
              }
              return child;
            },
            errorBuilder: (context, error, stack) {
              WidgetsBinding.instance.addPostFrameCallback((_) => onFailure());
              return _Fallback(title: widget.title);
            },
          );
        });

    final Widget content;
    if (_local != null) {
      content = Image(image: _local!, fit: BoxFit.cover);
    } else if (pick == CoverShown.catalog && catalog.cover != null) {
      final cover = catalog.cover!;
      content = remote(cover, headers: const {}, onFailure: () {
        if (mounted && _catalogFailed.add(cover)) setState(() {});
      });
    } else if (pick == CoverShown.entry && widget.coverUrl != null) {
      content = remote(
        widget.coverUrl!,
        headers: widget.headers,
        onFailure: () {
          if (mounted && !_ownFailed) setState(() => _ownFailed = true);
        },
        onSuccess: () {
          if (!_ownLoaded) _ownLoaded = true;
        },
      );
    } else {
      content = _Fallback(title: widget.title);
    }
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: coverAspectRatio,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: palette.onSurface.withValues(alpha: 0.08), width: 0.5),
          ),
          child: ClipRRect(
            borderRadius: shape,
            child: ColoredBox(color: YorinColors.novelsAccent.withValues(alpha: 0.16), child: SizedBox.expand(child: content)),
          ),
        ),
      ),
    );
  }
}

/// The title in the book serif on a gradient from the title's hash (as the desktop's generated covers).
class _Fallback extends StatelessWidget {
  const _Fallback({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final hue = NovelCoverStyle.hue(title).toDouble();
    final top = HSVColor.fromAHSV(1, hue, 0.36, 0.42).toColor();
    final bottom = HSVColor.fromAHSV(1, (hue + 35) % 360, 0.42, 0.2).toColor();
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom])),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                NovelCoverStyle.title(title),
                textAlign: TextAlign.center,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: novelSerif(15).copyWith(color: const Color(0xEBFFFFFF)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin reading-progress bar.
class NovelProgressBar extends StatelessWidget {
  const NovelProgressBar({super.key, required this.value, this.height = 4, this.track});
  final double value;
  final double height;

  /// The track's colour; the reader passes its theme's text colour, so the line shows on Night and Sepia too.
  final Color? track;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: track ?? context.palette.onSurface.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(height),
                    ),
                  ),
                ),
                Container(
                  width: value.clamp(0.0, 1.0) * box.maxWidth,
                  decoration: BoxDecoration(color: context.novelsAccent, borderRadius: BorderRadius.circular(height)),
                ),
              ],
            ),
          ),
        ),
      );
}

/// A chip that filters a list.
class NovelChip extends StatelessWidget {
  const NovelChip({super.key, required this.title, required this.isOn, required this.onTap});
  final String title;
  final bool isOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      selected: isOn,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: isOn ? context.novelsAccent : palette.onSurface.withValues(alpha: 0.08),
            shape: const StadiumBorder(),
          ),
          child: Text(title, style: IosType.subheadline.medium.copyWith(color: isOn ? context.novelsOnAccent : palette.onSurface)),
        ),
      ),
    );
  }
}

/// The Get / Update / Reinstall capsule, with a spinner while it works.
class NovelCapsuleButton extends StatelessWidget {
  const NovelCapsuleButton({super.key, required this.title, required this.onPressed, this.busy = false, this.filled = true});
  final String title;
  final VoidCallback? onPressed;
  final bool busy;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    if (busy) return const SizedBox(width: 44, height: 44, child: Center(child: CupertinoActivityIndicator(radius: 9)));
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: filled ? context.novelsAccent : context.palette.onSurface.withValues(alpha: 0.1),
                shape: const StadiumBorder(),
              ),
              child: Text(title, style: IosType.footnote.bold.copyWith(color: filled ? context.novelsOnAccent : context.novelsAccentText)),
            ),
          ),
        ),
      ),
    );
  }
}

/// A filled accent button (the empty states' main action).
class NovelAccentButton extends StatelessWidget {
  const NovelAccentButton({super.key, required this.label, required this.onPressed, this.height = 44});
  final String label;
  final VoidCallback onPressed;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            alignment: Alignment.center,
            decoration: ShapeDecoration(color: context.novelsAccent, shape: const StadiumBorder()),
            child: Text(label, style: IosType.headline.bold.copyWith(color: context.novelsOnAccent)),
          ),
        ),
      );
}

/// A failure with Retry, and "Open in web view" when a browser check is the cause.
class NovelErrorView extends StatelessWidget {
  const NovelErrorView({super.key, required this.failure, required this.retry, this.openWebView, this.title});
  final NovelLoadFailure failure;

  /// "Couldn't load" when null.
  final String? title;
  final VoidCallback retry;
  final void Function(Uri url)? openWebView;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.xxl, vertical: Spacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(CupertinoIcons.exclamationmark_triangle, size: 44, color: palette.secondaryText),
          const SizedBox(height: Spacing.m),
          Text(title ?? context.l10n.novelsErrorCouldntLoad, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
          const SizedBox(height: Spacing.s),
          Text(failure.message, textAlign: TextAlign.center, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
          const SizedBox(height: Spacing.l),
          Wrap(
            spacing: Spacing.s,
            runSpacing: Spacing.s,
            alignment: WrapAlignment.center,
            children: [
              _FilledButton(label: context.l10n.commonRetry, onPressed: retry),
              if (failure.challenge != null && openWebView != null)
                _BorderedButton(label: context.l10n.novelsErrorOpenInWebView, onPressed: () => openWebView!(failure.challenge!)),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilledButton extends StatelessWidget {
  const _FilledButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
        color: context.palette.primary,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        borderRadius: BorderRadius.circular(Radii.button),
        onPressed: onPressed,
        child: Text(label, style: IosType.body.semibold.copyWith(color: context.palette.onPrimary)),
      );
}

class _BorderedButton extends StatelessWidget {
  const _BorderedButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
        color: context.palette.primary.withValues(alpha: 0.14),
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        borderRadius: BorderRadius.circular(Radii.button),
        onPressed: onPressed,
        child: Text(label, style: IosType.body.semibold.copyWith(color: context.palette.primary)),
      );
}

/// Placeholder covers while a list loads.
class NovelSkeletonGrid extends StatelessWidget {
  const NovelSkeletonGrid({super.key, this.count = 9, this.browse = false});
  final int count;

  /// Browse uses the manga source grid's 10 pt margin; the Library grid keeps the page margin.
  final bool browse;

  @override
  Widget build(BuildContext context) {
    final fill = context.palette.onSurface.withValues(alpha: 0.08);
    return Semantics(
      label: context.l10n.novelsLoading,
      child: ExcludeSemantics(
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: browse ? 10 : 16),
          gridDelegate: NovelGridDelegate(spacing: browse ? 10 : 12, runSpacing: browse ? 12 : 16, captionLines: 2, minWidth: browse ? 110 : 104, maxWidth: browse ? 400 : 180),
          itemCount: count,
          itemBuilder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: coverAspectRatio,
                child: DecoratedBox(decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(8))),
              ),
              const SizedBox(height: 6),
              Container(height: 10, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 4),
              FractionallySizedBox(
                widthFactor: 0.5,
                child: Container(height: 10, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(4))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Novels grid: as many columns as fit with covers between [minWidth] and [maxWidth] wide (SwiftUI's
/// `GridItem(.adaptive(minimum: 104, maximum: 180))`), each tall enough for a 2:3 cover and [captionLines] lines.
class NovelGridDelegate extends SliverGridDelegate {
  const NovelGridDelegate({
    this.minWidth = 104,
    this.maxWidth = 180,
    this.spacing = 12,
    this.runSpacing = 16,
    this.captionLines = 3,
  });

  final double minWidth;
  final double maxWidth;
  final double spacing;
  final double runSpacing;
  final int captionLines;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final extent = constraints.crossAxisExtent;
    final columns = ((extent + spacing) / (minWidth + spacing)).floor().clamp(1, 12);
    var tileWidth = (extent - spacing * (columns - 1)) / columns;
    if (tileWidth > maxWidth) tileWidth = maxWidth;
    final captionHeight = 6 + 15 * 1.25 * captionLines + 1;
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
  bool shouldRelayout(NovelGridDelegate old) =>
      old.minWidth != minWidth || old.maxWidth != maxWidth || old.spacing != spacing || old.runSpacing != runSpacing || old.captionLines != captionLines;
}

import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../design/widgets/ios_type.dart';
import '../../design/widgets/source_image.dart';
import '../../design/widgets/states.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import 'page_decoder.dart';
import 'page_enhance.dart';
import 'page_loader.dart';
import 'reader_filters.dart';
import 'strip_slicing.dart';

/// What the long strip does to a page wider than tall (Android's "Rotate wide pages to fit" and "Split wide pages" in
/// the long strip; rotating takes precedence): it stands a quarter turn, or is cut in two halves shown one above the
/// other (the right half first unless [splitInvert]).
class StripFit {
  const StripFit({this.quarterTurns = 0, this.split = false, this.splitInvert = false});

  static const none = StripFit();

  final int quarterTurns;
  final bool split;
  final bool splitInvert;

  bool get active => quarterTurns != 0 || split;

  @override
  bool operator ==(Object other) =>
      other is StripFit && other.quarterTurns == quarterTurns && other.split == split && other.splitInvert == splitInvert;

  @override
  int get hashCode => Object.hash(quarterTurns, split, splitInvert);

  /// Whether this fit changes a page of [size]: it is wider than tall.
  bool appliesTo(Size size) => active && size.width > size.height;

  /// The shape of a page of [size] after the fit: turned, or its two halves one above the other.
  Size shape(Size size) {
    if (!appliesTo(size)) return size;
    if (quarterTurns != 0) return Size(size.height, size.width);
    return Size(size.width / 2, size.height * 2);
  }
}

/// One reader page: its bytes from the [PageLoader] (fetched ahead by the prefetch), decoded at the width it is
/// shown. In a long strip ([strip]) the slot keeps the page's aspect ratio from the file header, so pages above do
/// not jump when the image decodes; a page much taller than the screen is decoded in slices (no texture taller
/// than the GPU allows), and with [crop] the blank border around the page is cut away.
class ReaderPageImage extends StatefulWidget {
  const ReaderPageImage({
    super.key,
    required this.page,
    required this.loader,
    this.strip = false,
    this.crop = false,
    this.enhance = false,
    this.viewportHeight = 0,
    this.fill = false,
  });

  final ReaderPage page;
  final PageLoader loader;
  final bool strip;

  /// "Crop borders".
  final bool crop;

  /// "Enhance" (long strip): a page narrower than the screen in pixels is upscaled with Lanczos and sharpened (iOS
  /// `EnhancedPageImage`); the plain page shows until the enhanced one is ready.
  final bool enhance;

  /// The strip's viewport height, for slicing tall pages.
  final double viewportHeight;

  /// Fill the box exactly (the parent sized it from the page's own aspect) instead of fitting inside it.
  final bool fill;

  /// Height over width of a strip slot whose page has not arrived yet when the viewport is not known.
  static const placeholderAspect = 1.5;

  /// The height a strip slot [width] wide has for [page] right now (with its crop when [crop]): the page's own
  /// shape once its size is known, else [placeholder] (iOS `StripScrolling.pageHeight`, whose placeholder is the
  /// viewport's height), so an unloaded page keeps one height until its image arrives.
  static double slotHeight(
    PageLoader loader,
    ReaderPage page, {
    required double width,
    required double placeholder,
    bool crop = false,
    StripFit fit = StripFit.none,
  }) {
    final size = loader.displaySizeOf(page, crop: crop);
    if (size != null && size.width > 0 && size.height > 0 && width > 0) {
      final shape = fit.shape(size);
      return width * shape.height / shape.width;
    }
    if (size != null && size.width > 0 && size.height > 0 && width > 0) return width * size.height / size.width;
    return placeholder > 0 ? placeholder : width * placeholderAspect;
  }

  @override
  State<ReaderPageImage> createState() => _ReaderPageImageState();
}

class _ReaderPageImageState extends State<ReaderPageImage> {
  LoadedPage? _loaded;
  MemoryImage? _image;
  Object? _error;
  DecodedPage? _decoded;
  Object? _decodedFor;
  Object? _decoding;

  @override
  void initState() {
    super.initState();
    widget.loader.translationVersion.addListener(_translationChanged);
    _start();
  }

  /// A translation of this page arrived, or the original/translated switch moved.
  void _translationChanged() {
    final cached = widget.loader.peek(widget.page);
    if (!mounted || cached == null) return;
    final wanted = widget.loader.translatedOf(widget.page);
    final shown = _shownTranslated;
    final blurNow = widget.loader.blurUntilTranslated && widget.loader.isTranslating(widget.page);
    if (identical(wanted, shown) && blurNow == _blurred) return;
    setState(() {
      _dropDecoded();
      _show(cached);
    });
  }

  /// The translated bytes this widget shows instead of the original, if any.
  Uint8List? _shownTranslated;
  bool _blurred = false;

  @override
  void didUpdateWidget(ReaderPageImage old) {
    super.didUpdateWidget(old);
    if (old.loader != widget.loader) {
      old.loader.translationVersion.removeListener(_translationChanged);
      widget.loader.translationVersion.addListener(_translationChanged);
    }
    if (old.page.url != widget.page.url || old.page.imageUrl != widget.page.imageUrl || old.loader != widget.loader) {
      _dropDecoded();
      _start();
    } else if (old.crop != widget.crop || old.enhance != widget.enhance) {
      _dropDecoded();
    }
  }

  @override
  void dispose() {
    widget.loader.translationVersion.removeListener(_translationChanged);
    _dropDecoded();
    super.dispose();
  }

  void _dropDecoded() {
    _decoded?.dispose();
    _decoded = null;
    _decodedFor = null;
    _decoding = null;
  }

  void _start() {
    _error = null;
    final cached = widget.loader.peek(widget.page);
    if (cached != null) {
      _show(cached);
      return;
    }
    _loaded = null;
    _image = null;
    final page = widget.page;
    widget.loader.load(page).then((loaded) {
      if (mounted && page == widget.page) setState(() => _show(loaded));
    }, onError: (Object error) {
      if (mounted && page == widget.page) setState(() => _error = error);
    });
  }

  void _show(LoadedPage loaded) {
    // A translated page is the same picture with the balloons lettered: it takes the original's place everywhere
    // below (crop, slices, enhancing) and is as large.
    final translated = widget.loader.translatedOf(widget.page);
    _shownTranslated = translated;
    _blurred = widget.loader.blurUntilTranslated && widget.loader.isTranslating(widget.page);
    _loaded = translated == null ? loaded : LoadedPage(translated, loaded.size);
    _image = MemoryImage(_loaded!.bytes);
    if (widget.crop && !widget.loader.hasCrop(widget.page)) _findCrop(loaded);
  }

  Future<void> _findCrop(LoadedPage loaded) async {
    final page = widget.page;
    try {
      final rect = await detectCropRect(loaded.bytes);
      if (mounted && page == widget.page) widget.loader.setCrop(page, rect);
    } catch (_) {
      if (mounted && page == widget.page) widget.loader.setCrop(page, null);
    }
  }

  void _retry() => setState(_start);

  /// Decodes in pieces when the page is cropped or much taller than the screen; null keeps the plain image path.
  void _ensureDecoded(double width, double height, double ratio) {
    final loaded = _loaded;
    final size = loaded?.size;
    if (loaded == null || size == null || size.width == 0) return;
    final crop = widget.crop ? widget.loader.cropOf(widget.page) : null;
    if (widget.crop && !widget.loader.hasCrop(widget.page)) return;
    final shown = widget.loader.displaySizeOf(widget.page, crop: widget.crop)!;
    final pageHeight = width * shown.height / shown.width;
    final bands = widget.strip && widget.viewportHeight > 0
        ? StripSlicing.slices(pageHeight: pageHeight, viewport: widget.viewportHeight, devicePixelRatio: ratio)
        : const [Band(0, 0)];
    final sliced = bands.length > 1;
    final displayPixelWidth = (width * ratio).roundToDouble();
    final sourceWidth = crop == null ? size.width : (size.width * crop.width).round();
    final enhance = widget.enhance &&
        widget.strip &&
        PageEnhance.parameters(imagePixelWidth: sourceWidth, displayPixelWidth: displayPixelWidth) != null;
    if (enhance) {
      _enhance(loaded, crop: crop, displayPixelWidth: displayPixelWidth, pieceRows: _pieceRows(bands.length, displayPixelWidth, shown));
      return;
    }
    if (crop == null && !sliced) {
      if (_decoded != null) _dropDecoded();
      return;
    }
    final targetWidth = (width * ratio).ceil().clamp(1, 4096);
    final key = (targetWidth, crop, bands.length);
    if (_decodedFor == key || _decoding == key) return;
    _decoding = key;
    final pixelHeight = (targetWidth * shown.height / shown.width).ceil();
    final maxPiece = (pixelHeight / bands.length).ceil().clamp(1, 8192);
    final page = widget.page;
    decodeSliced(loaded.bytes, targetWidth: targetWidth, maxPieceHeight: maxPiece, crop: crop).then((decoded) {
      if (!mounted || page != widget.page || _decoding != key) {
        decoded.dispose();
        return;
      }
      setState(() {
        _decoded?.dispose();
        _decoded = decoded;
        _decodedFor = key;
        _decoding = null;
      });
    }, onError: (Object _) {
      if (mounted && _decoding == key) _decoding = null;
    });
  }

  int _pieceRows(int bands, double displayPixelWidth, Size shown) =>
      ((displayPixelWidth * shown.height / shown.width) / bands).ceil().clamp(1, 8192);

  /// The page upscaled and sharpened for a strip [displayPixelWidth] pixels wide, from the cache or made off the main
  /// thread; the page shows as it is meanwhile.
  void _enhance(LoadedPage loaded, {required Rect? crop, required double displayPixelWidth, required int pieceRows}) {
    final cacheKey = '${widget.loader.keyOf(widget.page)}|$crop@${displayPixelWidth.round()}';
    final key = ('enhance', cacheKey);
    if (_decodedFor == key || _decoding == key) return;
    final cached = PageEnhanceCache.shared.lookup(cacheKey);
    if (cached != null) {
      setState(() {
        _decoded?.dispose();
        _decoded = cached;
        _decodedFor = key;
        _decoding = null;
      });
      return;
    }
    _decoding = key;
    final page = widget.page;
    decodeEnhanced(loaded.bytes, displayPixelWidth: displayPixelWidth, maxPieceHeight: pieceRows, crop: crop).then((decoded) {
      if (decoded == null) {
        if (mounted && _decoding == key) _decoding = null;
        return;
      }
      PageEnhanceCache.shared.store(cacheKey, decoded);
      if (!mounted || page != widget.page || _decoding != key) {
        decoded.dispose();
        return;
      }
      setState(() {
        _decoded?.dispose();
        _decoded = decoded;
        _decodedFor = key;
        _decoding = null;
      });
    }, onError: (Object _) {
      if (mounted && _decoding == key) _decoding = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    const quality = FilterQuality.medium;
    final content = LayoutBuilder(builder: (context, box) {
      final image = _image;
      if (_error case final error?) return _PageError(message: describeError(error), onRetry: _retry);
      if (image == null) return _PageLoading(number: widget.page.index + 1);
      final ratio = MediaQuery.devicePixelRatioOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureDecoded(box.maxWidth, box.maxHeight, ratio);
      });
      final decoded = _decoded;
      if (decoded != null) {
        // In the strip the pieces share the slot (which has the page's own shape) by their rows, so the page is
        // drawn at its true aspect even if a decode came back a few rows off.
        final rows = decoded.height;
        final share = widget.strip && box.maxHeight.isFinite && rows > 0;
        return ReaderPageFilters.apply(context, Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final piece in decoded.pieces)
              RawImage(
                image: piece,
                width: box.maxWidth,
                height: share ? box.maxHeight * piece.height / rows : box.maxWidth * piece.height / piece.width,
                fit: BoxFit.fill,
                filterQuality: quality,
              ),
          ],
        ));
      }
      // While the cropped decode is under way the uncropped image fills the slot, so the page never blanks.
      final known = widget.loader.sizeOf(widget.page);
      final fit = known == null
          ? (widget.strip ? BoxFit.fitWidth : BoxFit.contain)
          : (widget.strip || widget.fill ? BoxFit.fill : BoxFit.contain);
      // A contained page is laid out at its own size, so the filters (drawn on the page image, as iOS
      // `PageFilterRenderer`) leave the background around it alone.
      final fitted = fit == BoxFit.contain && known != null && known.width > 0 && known.height > 0 && box.biggest.isFinite
          ? applyBoxFit(BoxFit.contain, Size(known.width.toDouble(), known.height.toDouble()), box.biggest).destination
          : null;
      final picture = Image(
        image: ResizeImage(image, width: decodeWidth(context, box.maxWidth), policy: ResizeImagePolicy.fit),
        fit: fitted == null ? fit : BoxFit.fill,
        width: fitted?.width ?? box.maxWidth,
        height: fitted?.height ?? (box.maxHeight.isFinite ? box.maxHeight : null),
        gaplessPlayback: true,
        filterQuality: quality,
        semanticLabel: context.l10n.readerPageLabel(widget.page.index + 1),
        frameBuilder: (context, child, frame, sync) => ReaderPageFilters.apply(context, child),
        errorBuilder: (context, error, stack) => _PageError(message: describeError(error), onRetry: _retry),
      );
      return fitted == null ? picture : Center(child: picture);
    });
    final shown = _blurred ? ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: content) : content;
    if (!widget.strip) return shown;
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        width: box.maxWidth,
        height: ReaderPageImage.slotHeight(
          widget.loader,
          widget.page,
          width: box.maxWidth,
          placeholder: widget.viewportHeight,
          crop: widget.crop,
        ),
        child: shown,
      ),
    );
  }
}

/// iOS `ReaderPageView`'s loading state: a white spinner with the page number in grey caption under it.
class _PageLoading extends StatelessWidget {
  const _PageLoading({required this.number});
  final int number;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 400),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              const CupertinoActivityIndicator(color: Color(0xFFFFFFFF)),
              Text('$number', style: IosType.caption.copyWith(color: CupertinoColors.systemGrey)),
            ],
          ),
        ),
      );
}

/// iOS `ReaderPageView`'s failed state: a large triangle, the error itself in footnote and a filled Retry.
class _PageError extends StatelessWidget {
  const _PageError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 300),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle, color: Color(0xFFFFFFFF), size: 34),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: IosType.footnote.copyWith(color: const Color(0xFFFFFFFF)),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  minimumSize: Size.zero,
                  color: CupertinoTheme.of(context).primaryColor,
                  borderRadius: BorderRadius.circular(100),
                  onPressed: onRetry,
                  child: Text(context.l10n.commonRetry, style: IosType.subheadline.medium.copyWith(color: const Color(0xFFFFFFFF))),
                ),
              ],
            ),
          ),
        ),
      );
}

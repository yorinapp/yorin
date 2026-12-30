/// The long screenshot screen (iOS `LongCaptureView`, the original Tachiyomi's long screenshot): the strip without
/// the reader's controls, a selection with handles to drag over it (the strip still scrolls, and dragging a handle
/// to an edge scrolls it along), then the selected parts of the page images stitched at full resolution, to share,
/// save, stylise or (Friends) make a card.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/social_features.dart';
import '../../design/system_bars.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../domain/manga.dart';
import '../habits/recap_share.dart' show imageSharerProvider, shareFileName;
import '../../l10n/l10n.dart';
import 'page_loader.dart';
import 'reader_capture.dart';
import 'reader_chrome.dart';
import 'reader_platform.dart';
import 'stylised_shot.dart';

const _white = Color(0xFFFFFFFF);

/// What the long screenshot screen opens with.
class LongCaptureRequest {
  const LongCaptureRequest({
    required this.pages,
    required this.selection,
    required this.scrollTo,
    required this.info,
    this.series,
    this.total = 0,
  });

  /// The chapter's pages (or the one page in paged modes).
  final List<ReaderPage> pages;
  final StripSelection selection;

  /// What sits at the screen's top when it opens, so it opens where the reader was.
  final StripAnchor scrollTo;
  final ShotInfo info;
  final ShotSeries? series;

  /// The chapter's page count, for "Pages 5–7 of 40".
  final int total;
}

/// Shows the long screenshot screen over the reader, fading in and out as iOS does.
Future<void> showLongCapture(BuildContext context, {required LongCaptureRequest request, required PageLoader loader}) =>
    Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 250),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, _, _) => LongCaptureScreen(request: request, loader: loader),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut), child: child),
    ));

/// Points per frame while a handle is held near an edge: up to 22 within the top fifth or bottom quarter of the
/// screen (under the bars), faster closer to the edge (iOS `LongCaptureView.autoscrollSpeed`).
double longCaptureAutoscrollSpeed({required double fingerY, required double viewport}) {
  if (viewport <= 0) return 0;
  final top = viewport * 0.2;
  final bottom = viewport * 0.75;
  if (fingerY < top) return -22 * math.min((top - fingerY) / top, 1);
  if (fingerY > bottom) return 22 * math.min((fingerY - bottom) / (viewport - bottom), 1);
  return 0;
}

enum _Handle { top, bottom }

enum _Output { share, save, stylise, social }

class LongCaptureScreen extends ConsumerStatefulWidget {
  const LongCaptureScreen({super.key, required this.request, required this.loader});
  final LongCaptureRequest request;
  final PageLoader loader;

  @override
  ConsumerState<LongCaptureScreen> createState() => _LongCaptureScreenState();
}

class _LongCaptureScreenState extends ConsumerState<LongCaptureScreen> {
  /// The selection never gets thinner than this, in points.
  static const _minHeight = 48.0;

  late StripSelection _selection = widget.request.selection;
  final _scroll = ScrollController();
  Size _viewport = Size.zero;
  _Handle? _dragging;
  double _fingerY = 0;
  Timer? _autoscroll;
  bool _positioned = false;
  bool _working = false;
  String? _notice;
  bool _noticeFailed = false;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => setState(() {}));
    widget.loader.sizeVersion.addListener(_sizesChanged);
  }

  @override
  void dispose() {
    widget.loader.sizeVersion.removeListener(_sizesChanged);
    _autoscroll?.cancel();
    _noticeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _sizesChanged() {
    if (mounted) setState(() {});
  }

  // Layout ----------------------------------------------------------------------------------------------------------

  /// Pages full width, at their own aspect (an estimate until loaded).
  StripLayout get _layout {
    final width = math.max(_viewport.width, 1.0);
    return StripLayout([
      for (final page in widget.request.pages)
        if (widget.loader.sizeOf(page) case final size? when size.width > 0) width * size.height / size.width else width * 1.4,
    ]);
  }

  /// A strip shorter than the screen (a single page) sits in the middle.
  double _origin(StripLayout layout) => math.max(0, (_viewport.height - layout.totalHeight) / 2);

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  StitchPlan? get _plan => StitchPlan.make(_selection, [
        for (final page in widget.request.pages)
          if (widget.loader.sizeOf(page) case final size?) Size(size.width.toDouble(), size.height.toDouble()) else null,
      ]);

  String _pagesLabel(StitchPlan plan) {
    final numbers = [for (final s in plan.slices) widget.request.pages[s.page].index + 1];
    if (numbers.isEmpty) return '';
    return numbers.first == numbers.last
        ? context.l10n.readerShotPage(numbers.first)
        : context.l10n.readerShotPages(numbers.first, numbers.last);
  }

  /// Scrolls to where the reader was once the screen's size is known; both handles start on screen, between the
  /// bars, whatever the selection asked for.
  void _position() {
    if (_positioned || _viewport.height <= 0 || !_scroll.hasClients) return;
    _positioned = true;
    final layout = _layout;
    final origin = _origin(layout);
    final y = origin + layout.y(widget.request.scrollTo);
    final offset = y.clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.jumpTo(offset);
    final range = layout.range(_selection);
    final visibleTop = offset - origin + _viewport.height * 0.18;
    final visibleBottom = offset - origin + _viewport.height * 0.8;
    setState(() => _selection = layout.selection(
          math.max(range.$1, visibleTop),
          math.min(range.$2, visibleBottom),
          minHeight: _minHeight,
        ));
  }

  /// Selects what is on screen between the bars.
  void _selectScreen() {
    final layout = _layout;
    final offset = _offset - _origin(layout);
    setState(() => _selection = layout.selection(
          offset + _viewport.height * 0.18,
          offset + _viewport.height * 0.8,
          minHeight: _minHeight,
        ));
  }

  // Handles ---------------------------------------------------------------------------------------------------------

  void _move() {
    final dragging = _dragging;
    if (dragging == null) return;
    final layout = _layout;
    final range = layout.range(_selection);
    final y = _offset + _fingerY - _origin(layout);
    final before = _selection;
    final next = switch (dragging) {
      _Handle.top => _selection.copyWith(top: layout.anchor(math.min(math.max(y, 0), range.$2 - _minHeight))),
      _Handle.bottom =>
        _selection.copyWith(bottom: layout.anchor(math.max(math.min(y, layout.totalHeight), range.$1 + _minHeight))),
    };
    if (next.top.page != before.top.page || next.bottom.page != before.bottom.page) HapticFeedback.selectionClick();
    setState(() => _selection = next);
  }

  /// The finger's height on the screen.
  double _screenY(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    return box == null ? global.dy : box.globalToLocal(global).dy;
  }

  void _startAutoscroll() {
    _autoscroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_dragging == null || !_scroll.hasClients) {
        _autoscroll?.cancel();
        _autoscroll = null;
        return;
      }
      final speed = longCaptureAutoscrollSpeed(fingerY: _fingerY, viewport: _viewport.height);
      if (speed == 0) return;
      final target = (_scroll.offset + speed).clamp(0.0, _scroll.position.maxScrollExtent);
      if (target != _scroll.offset) {
        _scroll.jumpTo(target);
        _move();
      }
    });
  }

  // Output ----------------------------------------------------------------------------------------------------------

  void _show(String text, {required bool failed}) {
    _noticeTimer?.cancel();
    setState(() {
      _notice = text;
      _noticeFailed = failed;
    });
    _noticeTimer = Timer(const Duration(seconds: 2), () => mounted ? setState(() => _notice = null) : null);
  }

  Future<void> _run(_Output output) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final shot = await ReaderShot.stitch(widget.request.pages, _selection, widget.loader);
      if (!mounted) return;
      if (shot == null) return _show(context.l10n.readerLongCaptureUnreadable, failed: true);
      final info = widget.request.info.withPages(_pagesLabel(shot.plan));
      switch (output) {
        case _Output.share:
          await ref.read(imageSharerProvider).share(shot.png, name: shareFileName('${info.title} ${info.pages}'.trim()));
        case _Output.save:
          final error = await ref.read(readerPlatformProvider).savePage(shot.png);
          if (mounted) {
            final message = switch (error) {
              null => context.l10n.readerToastSavedToPhotos,
              ReaderPlatform.saveUnavailable => context.l10n.readerToastSaveFailed,
              _ => error,
            };
            _show(message, failed: error != null);
          }
        case _Output.stylise:
          await showStylisedShotSheet(context, image: shot.image, png: shot.png, info: info, series: widget.request.series);
        case _Output.social:
          final series = widget.request.series;
          final social = ref.read(socialFeaturesProvider);
          if (series != null && social != null) await social.openCaptureSheet(context, image: shot.png, series: series);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  // Build -----------------------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final padding = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarStyle(lightIcons: true),
      child: ColoredBox(
        color: const Color(0xFF000000),
        child: LayoutBuilder(builder: (context, box) {
          if (box.biggest != _viewport) {
            _viewport = box.biggest;
            WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 60), () {
                  if (mounted) _position();
                }));
          }
          final layout = _layout;
          final origin = _origin(layout);
          final pages = widget.request.pages;
          return Stack(children: [
            ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.symmetric(vertical: origin),
              itemCount: pages.length,
              itemBuilder: (context, i) => SizedBox(
                height: layout.heights[i],
                child: _CapturePage(page: pages[i], loader: widget.loader),
              ),
            ),
            Positioned.fill(child: _selectionOverlay(layout, origin, palette)),
            // The bars float over the strip, inside the safe area, as the reader's menu.
            Positioned(left: 10, right: 10, top: padding.top, child: _topBar()),
            Positioned(left: 10, right: 10, bottom: padding.bottom + 4, child: _bottomBar(palette)),
            if (_working)
              const Center(
                child: SizedBox.square(
                  dimension: 84,
                  child: ReaderBar(child: Center(child: CupertinoActivityIndicator(color: _white, radius: 14))),
                ),
              ),
            if (_notice case final notice?)
              Positioned(
                top: padding.top + 8,
                left: 0,
                right: 0,
                child: Center(child: ExportNoticePill(text: notice, failed: _noticeFailed)),
              ),
          ]);
        }),
      ),
    );
  }

  /// The pages outside the selection dimmed, its outline, the handles, and where the image would stop when the
  /// selection is too long.
  Widget _selectionOverlay(StripLayout layout, double origin, Palette palette) {
    final range = layout.range(_selection);
    final shift = origin - _offset;
    final top = range.$1 + shift;
    final bottom = range.$2 + shift;
    final end = layout.totalHeight + shift;
    final plan = _plan;
    final cut = plan?.truncatedAt == null ? null : layout.y(plan!.truncatedAt!) + shift;
    final dim = const Color(0xFF000000).withValues(alpha: 0.62);
    Widget handle(_Handle which, double y) {
      final active = _dragging == which;
      return Positioned(
        left: 0,
        right: 0,
        top: y - 22,
        height: 44,
        child: Semantics(
          label: which == _Handle.top ? context.l10n.readerLongCaptureTopHandle : context.l10n.readerLongCaptureBottomHandle,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (d) {
              setState(() => _dragging = which);
              _fingerY = _screenY(d.globalPosition);
            },
            onVerticalDragUpdate: (d) {
              _fingerY = _screenY(d.globalPosition);
              _move();
              _startAutoscroll();
            },
            onVerticalDragEnd: (_) => setState(() => _dragging = null),
            onVerticalDragCancel: () => setState(() => _dragging = null),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: active ? 64 : 54,
                height: 22,
                decoration: ShapeDecoration(
                  color: palette.primary,
                  shape: const StadiumBorder(),
                  shadows: const [BoxShadow(color: Color(0x73000000), blurRadius: 12, offset: Offset(0, 2))],
                ),
                child: Icon(CupertinoIcons.line_horizontal_3, size: 13, color: palette.onPrimary),
              ),
            ),
          ),
        ),
      );
    }

    return Stack(clipBehavior: Clip.none, children: [
      IgnorePointer(
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(left: 0, right: 0, top: shift, height: math.max(top - shift, 0), child: ColoredBox(color: dim)),
          Positioned(left: 0, right: 0, top: bottom, height: math.max(end - bottom, 0), child: ColoredBox(color: dim)),
          if (cut != null && cut < bottom) ...[
            Positioned(
              left: 0,
              right: 0,
              top: cut,
              height: bottom - cut,
              child: ColoredBox(color: CupertinoColors.systemOrange.withValues(alpha: 0.28)),
            ),
            Positioned(left: 0, right: 0, top: cut - 1, height: 2, child: const CustomPaint(painter: _DashPainter())),
          ],
          Positioned(
            left: 0,
            right: 0,
            top: top,
            height: math.max(bottom - top, 0),
            child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: palette.primary, width: 2))),
          ),
        ]),
      ),
      handle(_Handle.top, top),
      handle(_Handle.bottom, bottom),
    ]);
  }

  Widget _topBar() => ReaderBar(
        child: Row(spacing: 10, children: [
          ReaderControl(icon: CupertinoIcons.xmark, label: context.l10n.commonClose, onPressed: () => Navigator.of(context).pop()),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
              Text(context.l10n.readerShortcutLongScreenshot, style: IosType.headline.copyWith(color: _white)),
              Text(
                context.l10n.readerLongCaptureHint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.7)),
              ),
            ]),
          ),
          ReaderControl(glyph: ReaderGlyph.squareDashed, label: context.l10n.readerLongCaptureSelectScreen, onPressed: _selectScreen),
        ]),
      );

  Widget _bottomBar(Palette palette) {
    final plan = _plan;
    final social = widget.request.series == null ? null : ref.watch(socialFeaturesProvider);
    final action = social?.captureAction;
    final enabled = !_working && plan != null;
    Widget readout() {
      if (plan == null) {
        return Text(context.l10n.readerLongCaptureWaiting, style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.7)));
      }
      if (plan.truncated) {
        return Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
          const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 13, color: CupertinoColors.systemOrange),
          Flexible(
            child: Text(
              context.l10n.readerLongCaptureTooLong(_grouped(StitchPlan.maxHeight.toInt())),
              style: IosType.caption.semibold.copyWith(color: CupertinoColors.systemOrange),
            ),
          ),
        ]);
      }
      return Text(
        context.l10n.readerLongCaptureSize('${plan.width.toInt()}', _grouped(plan.height.toInt()), _pagesLabel(plan)),
        style: IosType.caption.semibold.copyWith(
          color: _white.withValues(alpha: 0.8),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    return ReaderBar(
      padding: const EdgeInsets.all(14),
      child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
        readout(),
        Row(spacing: 10, children: [
          if (action != null)
            _CaptureButton(title: action.shortTitle, icon: action.icon, prominent: false, onTap: enabled ? () => _run(_Output.social) : null),
          _CaptureButton(title: context.l10n.readerLongCaptureStylise, icon: CupertinoIcons.sparkles, prominent: false, onTap: enabled ? () => _run(_Output.stylise) : null),
          _CaptureButton(title: context.l10n.commonSave, icon: CupertinoIcons.arrow_down_to_line, prominent: false, onTap: enabled ? () => _run(_Output.save) : null),
          _CaptureButton(title: context.l10n.readerShare, icon: CupertinoIcons.share, prominent: true, onTap: enabled ? () => _run(_Output.share) : null),
        ]),
      ]),
    );
  }

  static String _grouped(int value) {
    final text = '$value';
    final out = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      if (i > 0 && (text.length - i) % 3 == 0) out.write(',');
      out.write(text[i]);
    }
    return out.toString();
  }
}

/// The orange dashed line where a too-long image stops.
class _DashPainter extends CustomPainter {
  const _DashPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = CupertinoColors.systemOrange
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += 14) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(math.min(x + 8, size.width), size.height / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}

/// A page on the capture screen: the image, or a placeholder with the page number while it loads.
class _CapturePage extends StatefulWidget {
  const _CapturePage({required this.page, required this.loader});
  final ReaderPage page;
  final PageLoader loader;

  @override
  State<_CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<_CapturePage> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    final cached = widget.loader.peek(widget.page);
    if (cached != null) {
      _bytes = cached.bytes;
    } else {
      widget.loader.load(widget.page).then((loaded) {
        if (mounted) setState(() => _bytes = loaded.bytes);
      }, onError: (Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(bytes, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium);
    }
    return ColoredBox(
      color: const Color.fromRGBO(20, 20, 20, 1),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
          const CupertinoActivityIndicator(color: _white),
          Text('${widget.page.index + 1}', style: IosType.caption.copyWith(color: CupertinoColors.systemGrey)),
        ]),
      ),
    );
  }
}

/// The capture screen's buttons: icon over caption, the main one in the accent.
class _CaptureButton extends StatelessWidget {
  const _CaptureButton({required this.title, required this.icon, required this.prominent, required this.onTap});
  final String title;
  final IconData icon;
  final bool prominent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = prominent ? palette.onPrimary : _white;
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: title,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? 0.45 : 1,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: prominent ? palette.primary : _white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                Icon(icon, size: 19, color: color),
                Text(title, style: IosType.caption.semibold.copyWith(color: color)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

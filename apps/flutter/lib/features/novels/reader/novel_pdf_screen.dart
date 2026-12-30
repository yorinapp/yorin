/// The PDF reader (iOS `NovelPDFReaderView`, `NovelPDFKitView`, `NovelPDFSheets`): pages on a desk in the chosen theme,
/// paged (one page or a spread) or scrolling, fit width, whole page or a zoom, a tap in the middle shows the same
/// bars as the EPUB reader (title, contents, search, display on top; whole-book scrubber and status below). The
/// pages come from a [PdfDocumentSource] (the report's wiring names the PDF engine package).
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../data/db/providers.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/novels/pdf_reading.dart';
import '../../../design/widgets/states.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../settings/widgets/settings_controls.dart' show SettingsStepper;
import '../../sources/sheet_frame.dart';
import '../browse/novel_hub.dart';
import '../library/novel_components.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_pdf_model.dart';
import 'novel_reader_chrome.dart';
import 'novel_volume_keys.dart';
import 'novel_reader_host.dart';
import 'novel_reader_settings.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../../l10n/l10n.dart';

class NovelPdfScreen extends ConsumerStatefulWidget {
  const NovelPdfScreen({super.key, required this.novelId, required this.chapterId, this.args = const NovelReaderArgs()});
  final int novelId;
  final int chapterId;
  final NovelReaderArgs args;

  @override
  ConsumerState<NovelPdfScreen> createState() => _NovelPdfScreenState();
}

class _NovelPdfScreenState extends ConsumerState<NovelPdfScreen> {
  late final NovelPdfModel _model;
  Timer? _hide;
  int _lastTick = -1;
  bool _sheetShown = false;
  bool _settingsShown = false;
  bool? _immersive;

  @override
  void initState() {
    super.initState();
    final store = ref.read(settingsStoreProvider).value;
    _model = NovelPdfModel(
      novelId: widget.novelId,
      chapterId: widget.chapterId,
      novels: ref.read(novelRepositoryProvider),
      host: ref.read(novelReaderHostProvider),
      platform: ref.read(novelPlatformProvider),
      store: store,
      incognito: store?.get(SettingKeys.incognitoMode) ?? false,
      startPage: widget.args.pdfPage,
    )..addListener(_changed);
    _model.start();
    if (Platform.isAndroid) HardwareKeyboard.instance.addHandler(_volumeKey);
  }

  /// Android "Turn pages with volume keys" in a book's PDF: down turns forward, up back, the system volume stays.
  bool _volumeKey(KeyEvent event) => NovelVolumeKeys.handle(
        event,
        enabled: _model.handlesVolumeKeys && _model.turnPage != null,
        turn: ({required forward}) => _model.turnPage?.call(forward: forward),
      );

  @override
  void dispose() {
    if (Platform.isAndroid) HardwareKeyboard.instance.removeHandler(_volumeKey);
    _hide?.cancel();
    _model.removeListener(_changed);
    _model.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final m = _model;
    if (m.sheet != null && !_sheetShown) {
      _sheetShown = true;
      _showSheet().whenComplete(() => _sheetShown = false);
    }
    if (m.showingSettings && !_settingsShown) {
      _settingsShown = true;
      _showSettings().whenComplete(() {
        _settingsShown = false;
        m.openSettings(false);
      });
    }
    if (m.chromeVisible && m.chromeTick != _lastTick) {
      _lastTick = m.chromeTick;
      _hide?.cancel();
      _hide = Timer(const Duration(seconds: 5), () {
        if (mounted && !_sheetShown && !_settingsShown && !m.searchOpen) m.hideChrome();
      });
    }
    final immersive = !m.chromeVisible;
    if (_immersive != immersive) {
      _immersive = immersive;
      SystemChrome.setEnabledSystemUIMode(immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    }
  }

  /// iOS `zoom(_:)`: one step from the custom zoom, or from 100% when fitting.
  void _zoom(int direction) {
    final prefs = _model.bookPrefs;
    final base = prefs.fit == PdfFit.custom ? prefs.zoom : 1.0;
    _model.setFit(PdfFit.custom, zoom: PdfReading.zoomStep(base, direction: direction));
  }

  void _back() => context.canPop() ? context.pop() : Navigator.of(context).maybePop();

  Color get _desk => novelHexColor(_model.viewPrefs.theme.deskBg);
  Color get _ink => novelHexColor(_model.viewPrefs.theme.deskFg);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) {
          final m = _model;
          final desk = _desk;
          final ink = _ink;
          return CupertinoPageScaffold(
            backgroundColor: desk,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (m.source != null)
                  SafeArea(
                    child: Column(
                      children: [
                        Expanded(
                          child: Semantics(
                            label: context.l10n.novelsReaderPageOf(m.page + 1, m.pages),
                            child: _PdfPages(model: m, onTapMiddle: m.toggleChrome),
                          ),
                        ),
                        if (m.status.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10, top: 4),
                            child: Text(m.status, style: IosType.caption.tabular.copyWith(color: ink.withValues(alpha: 0.65))),
                          ),
                      ],
                    ),
                  ),
                _overlay(m, ink),
                if (m.chromeVisible || m.searchOpen)
                  Column(
                    children: [
                      if (m.chromeVisible) _topBar(m, desk, ink),
                      const Spacer(),
                      if (m.searchOpen) _findBar(m, desk, ink),
                      if (m.chromeVisible) _bottomBar(m, desk, ink),
                    ],
                  )
                else if (m.source != null)
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: 6 + MediaQuery.paddingOf(context).bottom,
                    child: IgnorePointer(child: NovelProgressBar(value: m.progress, height: 3, track: ink.withValues(alpha: 0.22))),
                  ),
              ],
            ),
          );
        },
      );

  Widget _overlay(NovelPdfModel m, Color ink) {
    if (m.loading) return Center(child: CupertinoActivityIndicator(color: ink));
    final failure = m.failure;
    if (failure == null) return const SizedBox.shrink();
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NovelErrorView(failure: NovelLoadFailure(failure), title: context.l10n.novelsPdfOpenFailed, retry: () {}),
          CupertinoButton(onPressed: _back, child: Text(context.l10n.novelsReaderBack, style: IosType.body.copyWith(color: ink))),
        ],
      ),
    );
  }

  Widget _topBar(NovelPdfModel m, Color desk, Color ink) => NovelBarFrame(
        background: desk,
        ink: ink,
        top: true,
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              const SizedBox(width: 4),
              NovelBarButton(icon: CupertinoIcons.chevron_left, label: context.l10n.novelsReaderBack, color: ink, onPressed: _back),
              Expanded(
                child: Text(
                  m.novel?.title ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: IosType.subheadline.semibold.copyWith(color: ink, fontFamily: 'serif'),
                ),
              ),
              NovelBarButton(icon: CupertinoIcons.list_bullet, label: context.l10n.novelsPdfContentsAndPages, color: ink, onPressed: () => m.openSheet(NovelPdfTab.contents)),
              NovelBarButton(
                icon: CupertinoIcons.search,
                label: context.l10n.novelsReaderSearchInBook,
                color: ink,
                onPressed: () {
                  m.searchOpen = true;
                  m.chromeTick++;
                  m.openSheet(null);
                },
              ),
              NovelBarButton(icon: CupertinoIcons.textformat_size, label: context.l10n.novelsPdfDisplay, color: ink, onPressed: () => m.openSettings(true)),
              // iOS: More with the zoom and fit commands, and Book details (back to the title page).
              YorinMenuButton(
                semanticLabel: context.l10n.novelsReaderMore,
                alignEnd: true,
                entries: () => [
                  YorinMenuAction(label: context.l10n.novelsPdfZoomIn, icon: CupertinoIcons.zoom_in, onTap: () => _zoom(1)),
                  YorinMenuAction(label: context.l10n.novelsPdfZoomOut, icon: CupertinoIcons.zoom_out, onTap: () => _zoom(-1)),
                  YorinMenuAction(
                    label: context.l10n.novelsPdfFitPage,
                    icon: CupertinoIcons.arrow_up_left_arrow_down_right,
                    symbol: 'arrow.up.left.and.down.right.magnifyingglass',
                    onTap: () => m.setFit(PdfFit.page),
                  ),
                  YorinMenuAction(label: context.l10n.novelsPdfFitWidth, icon: CupertinoIcons.arrow_left_right, onTap: () => m.setFit(PdfFit.width)),
                  YorinMenuAction(label: context.l10n.novelsReaderBookDetails, icon: CupertinoIcons.info_circle, onTap: _back),
                ],
                child: SizedBox.square(dimension: 44, child: Icon(CupertinoIcons.ellipsis, size: 20, color: ink)),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      );

  Widget _bottomBar(NovelPdfModel m, Color desk, Color ink) => NovelBarFrame(
        background: desk,
        ink: ink,
        top: false,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                NovelBarButton(icon: CupertinoIcons.chevron_left, label: context.l10n.novelsPdfPreviousPage, color: ink, onPressed: m.page > 0 ? () => m.seek(m.page - 1) : null),
                Expanded(
                  child: NovelScrubber(
                    value: m.scrubValue,
                    ticks: m.scrubTicks,
                    tint: ink,
                    track: ink.withValues(alpha: 0.22),
                    label: (v) => context.l10n.novelsReaderPageOf((v * (m.pages - 1)).round() + 1, m.pages),
                    accessibilityName: context.l10n.novelsReaderPositionInBook,
                    onCommit: (v) => m.seek((v * (m.pages - 1)).round()),
                    onAdjust: (d) => m.seek(m.page + d),
                    onInteract: () => m.chromeTick++,
                  ),
                ),
                NovelBarButton(icon: CupertinoIcons.chevron_right, label: context.l10n.novelsPdfNextPage, color: ink, onPressed: m.page < m.pages - 1 ? () => m.seek(m.page + 1) : null),
              ],
            ),
          ),
        ),
      );

  Widget _findBar(NovelPdfModel m, Color desk, Color ink) => NovelBarFrame(
        background: desk,
        ink: ink,
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: ScrollQuiet(child: CupertinoSearchTextField(
                  placeholder: context.l10n.novelsReaderSearchInBook,
                  style: TextStyle(color: ink),
                  onSubmitted: m.runSearch,
                  onChanged: (v) {
                    if (v.trim().runes.length >= PdfReading.minSearch) m.runSearch(v);
                  },
                )),
              ),
              const SizedBox(width: 6),
              if (m.searching)
                const CupertinoActivityIndicator()
              else
                Text(
                  m.hits.isEmpty ? (m.query.trim().length >= PdfReading.minSearch ? context.l10n.novelsPdfNoMatches : '') : context.l10n.novelsReaderMatchOf(m.hitAt + 1, m.hits.length),
                  style: IosType.footnote.semibold.tabular.copyWith(color: ink),
                ),
              NovelBarButton(icon: CupertinoIcons.chevron_up, label: context.l10n.novelsReaderPreviousMatch, color: ink, onPressed: m.hits.isEmpty ? null : () => m.stepSearch(-1)),
              NovelBarButton(icon: CupertinoIcons.chevron_down, label: context.l10n.novelsReaderNextMatch, color: ink, onPressed: m.hits.isEmpty ? null : () => m.stepSearch(1)),
              NovelBarButton(icon: CupertinoIcons.xmark, label: context.l10n.novelsReaderCloseSearch, color: ink, onPressed: m.closeSearch),
            ],
          ),
        ),
      );

  // MARK: Sheets

  Future<void> _showSheet() async {
    await showCupertinoModalPopup<void>(
      context: context,
      barrierColor: const Color(0x66000000),
      builder: (sheet) => ListenableBuilder(
        listenable: _model,
        builder: (context, _) => SheetFrame(
          title: _model.novel?.title ?? context.l10n.novelsPdfContents,
          child: _PdfSheet(model: _model, onPick: (p) {
            Navigator.of(sheet).pop();
            _model.seek(p);
          }),
        ),
      ),
    );
    _model.openSheet(null);
  }

  Future<void> _showSettings() => showCupertinoModalPopup<void>(
        context: context,
        barrierColor: const Color(0x66000000),
        builder: (sheet) => SheetFrame(
          title: context.l10n.novelsPdfDisplay,
          heightFactor: 0.8,
          child: ListenableBuilder(listenable: _model, builder: (context, _) => _PdfSettings(model: _model)),
        ),
      );
}

// MARK: Pages

class _PdfPages extends StatefulWidget {
  const _PdfPages({required this.model, required this.onTapMiddle});
  final NovelPdfModel model;
  final VoidCallback onTapMiddle;

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> {
  PageController? _controller;
  final _scroll = ScrollController();
  List<List<int>> _spreads = const [];
  bool _spread = false;

  /// Every page's size, once loaded; the Scroll layout and the pinch need them at once.
  List<PdfPageSize>? _sizes;

  /// The Scroll layout's page tops at [_scrollScale] (one more entry: the end).
  List<double> _offsets = const [];
  double _scrollScale = 0;
  String? _scaleKey;
  Size _box = Size.zero;

  /// Fingers on the page and the pinch they make (PDFKit's pinch zoom): a live factor, then the book's Zoom.
  final Map<int, Offset> _pointers = {};
  double? _pinchStartSpan;
  double _pinch = 1;
  Offset _pinchFocal = Offset.zero;

  NovelPdfModel get m => widget.model;

  @override
  void initState() {
    super.initState();
    m.goToPage = _goTo;
    m.turnPage = _turn;
    _scroll.addListener(_onScroll);
    m.allPageSizes().then((sizes) {
      if (mounted) setState(() => _sizes = sizes);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    if (m.goToPage == _goTo) m.goToPage = null;
    if (m.turnPage == _turn) m.turnPage = null;
    _controller?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<List<int>> _layout(bool spread) {
    final total = m.pages;
    if (!spread) return [for (var i = 0; i < total; i++) [i]];
    final out = <List<int>>[];
    var i = 0;
    if (m.viewPrefs.coverAlone && total > 0) {
      out.add([0]);
      i = 1;
    }
    for (; i < total; i += 2) {
      out.add([i, if (i + 1 < total) i + 1]);
    }
    return out;
  }

  int _spreadOf(int page) {
    final at = _spreads.indexWhere((s) => s.contains(page));
    return at < 0 ? 0 : at;
  }

  /// A page turn: a spread in the paged layout, a page in the scroll one; the book's ends stay.
  void _turn({required bool forward}) {
    final step = forward ? 1 : -1;
    if (m.viewPrefs.layout == PdfLayout.scroll) {
      _goTo((m.page + step).clamp(0, math.max(0, m.pages - 1)));
    } else if (_controller != null && _controller!.hasClients) {
      _controller!.animateToPage(
        (_controller!.page!.round() + step).clamp(0, math.max(0, _spreads.length - 1)),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _goTo(int page) {
    if (m.viewPrefs.layout == PdfLayout.scroll) {
      if (_scroll.hasClients && page < _offsets.length) {
        _scroll.animateTo(_offsets[page], duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    } else {
      _controller?.animateToPage(_spreadOf(page), duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _onScroll() {
    if (_offsets.length < 2 || m.viewPrefs.layout != PdfLayout.scroll) return;
    final index = PdfViewGeometry.pageAt(_scroll.offset, _offsets).clamp(0, m.pages - 1);
    m.shown([index]);
    m.pageChanged(index);
  }

  /// The scale every page is drawn at now (iOS `applyFit`: from the current page, or its spread).
  double? _currentScale() {
    final sizes = _sizes;
    if (sizes == null || sizes.isEmpty || _box.isEmpty) return null;
    final scroll = m.viewPrefs.layout == PdfLayout.scroll;
    // The Scroll layout keeps its scale while pages pass by; only a new Fit, Zoom or size sets it again.
    final key = '${m.bookPrefs.fit}|${m.bookPrefs.zoom}|${_box.width}x${_box.height}';
    if (scroll && key == _scaleKey && _scrollScale > 0) return _scrollScale;
    final pages = m.viewPrefs.layout == PdfLayout.paged ? _spreads[_spreadOf(m.page)] : [m.page.clamp(0, sizes.length - 1)];
    final w = pages.fold<double>(0, (a, p) => a + sizes[p].width);
    final h = pages.fold<double>(0, (a, p) => math.max(a, sizes[p].height));
    final scale = PdfViewGeometry.scale(m.bookPrefs.fit, zoom: m.bookPrefs.zoom, page: PdfSize(w, h), box: PdfSize(_box.width, _box.height));
    if (scroll) _scaleKey = key;
    return scale;
  }

  double _span() {
    final points = _pointers.values.take(2).toList();
    return (points[0] - points[1]).distance;
  }

  void _pointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      final points = _pointers.values.toList();
      setState(() {
        _pinchStartSpan = _span();
        _pinch = 1;
        _pinchFocal = (points[0] + points[1]) / 2;
      });
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    final start = _pinchStartSpan;
    if (start == null || start <= 0 || _pointers.length < 2) return;
    final base = _currentScale() ?? 1;
    // The live factor stops where the zoom would leave its range.
    final factor = (_span() / start).clamp(PdfReading.minZoom / base, PdfReading.maxZoom / base);
    setState(() => _pinch = factor);
  }

  void _pointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    final start = _pinchStartSpan;
    if (start == null || _pointers.length >= 2) return;
    final factor = _pinch;
    setState(() {
      _pinchStartSpan = null;
      _pinch = 1;
    });
    final base = _currentScale();
    // A pinch in any layout sets Fit to Zoom and keeps the scale for the book (iOS `scaleChanged`).
    if (base != null && (factor - 1).abs() > 0.01) m.setFit(PdfFit.custom, zoom: PdfViewGeometry.zoomAfterPinch(base, factor));
  }

  @override
  Widget build(BuildContext context) {
    final prefs = m.viewPrefs;
    final theme = prefs.theme;
    return LayoutBuilder(
      builder: (context, box) {
        final spread = prefs.layout == PdfLayout.paged &&
            PdfReading.usesSpread(prefs.spread, boxW: box.maxWidth, boxH: box.maxHeight, total: m.pages);
        if (_controller == null || _spread != spread || _spreads.isEmpty) {
          final current = m.page;
          _spread = spread;
          _spreads = _layout(spread);
          _controller?.dispose();
          _controller = PageController(initialPage: _spreadOf(_controller == null ? m.initialPage : current));
        }
        _box = Size(box.maxWidth, box.maxHeight);
        final filter = ColorFilter.matrix(_matrix(theme, prefs.brightness));
        final pinching = _pinchStartSpan != null;
        Widget body = prefs.layout == PdfLayout.scroll ? _scrolling(box, pinching) : _paged(box, pinching);
        if (pinching) {
          body = Transform.scale(
            scale: _pinch,
            alignment: Alignment(
              _pinchFocal.dx / math.max(1, box.maxWidth) * 2 - 1,
              _pinchFocal.dy / math.max(1, box.maxHeight) * 2 - 1,
            ),
            child: body,
          );
        }
        body = Listener(
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerUp: _pointerUp,
          onPointerCancel: _pointerUp,
          child: body,
        );
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (d) {
            final x = d.localPosition.dx / box.maxWidth;
            if (prefs.layout == PdfLayout.paged && (x < 0.28 || x > 0.72) && !m.chromeVisible) {
              final to = x < 0.28 ? -1 : 1;
              _controller?.animateToPage(
                (_controller!.page!.round() + to).clamp(0, _spreads.length - 1),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
              );
            } else {
              widget.onTapMiddle();
            }
          },
          child: ColorFiltered(colorFilter: filter, child: body),
        );
      },
    );
  }

  /// The theme and brightness as one colour matrix: Night and Black turn the page inside out, Sepia warms it.
  static List<double> _matrix(PdfTheme theme, double brightness) {
    final k = theme.invertStrength;
    final w = theme.warmth;
    const tint = [242 / 255, 230 / 255, 207 / 255];
    List<double> gain = [for (var i = 0; i < 3; i++) (1 - 2 * k) * ((1 - w) + w * tint[i]) * brightness];
    final bias = [for (var i = 0; i < 3; i++) 255 * k * ((1 - w) + w * tint[i]) * brightness];
    return [
      gain[0], 0, 0, 0, bias[0], //
      0, gain[1], 0, 0, bias[1],
      0, 0, gain[2], 0, bias[2],
      0, 0, 0, 1, 0,
    ];
  }

  Widget _paged(BoxConstraints box, bool pinching) => PageView.builder(
        controller: _controller,
        // Two fingers zoom; the pages hold still meanwhile.
        physics: pinching ? const NeverScrollableScrollPhysics() : null,
        itemCount: _spreads.length,
        onPageChanged: (i) {
          final pages = _spreads[i];
          m.shown(pages);
          m.pageChanged(pages.first);
        },
        itemBuilder: (context, i) => _SpreadView(model: m, pages: _spreads[i], box: Size(box.maxWidth, box.maxHeight)),
      );

  /// iOS `.singlePageContinuous`: every page at its own size, all at the scale the Fit and Zoom give the current
  /// page, one under the other; wider than the screen scrolls sideways.
  Widget _scrolling(BoxConstraints box, bool pinching) {
    final sizes = _sizes;
    final scale = _currentScale();
    if (sizes == null || scale == null) return const SizedBox.shrink();
    if (scale != _scrollScale || _offsets.length != sizes.length + 1) {
      final first = _offsets.isEmpty;
      final keep = m.page;
      _scrollScale = scale;
      _offsets = PdfViewGeometry.offsets(sizes, scale);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        // The first layout opens at the saved page; a new scale keeps the page that was showing.
        final target = first ? m.initialPage : keep;
        if (target > 0 && target < _offsets.length) _scroll.jumpTo(_offsets[target]);
      });
    }
    final widest = sizes.fold<double>(0, (a, s) => math.max(a, s.width)) * scale;
    final list = ListView.builder(
      controller: _scroll,
      physics: pinching ? const NeverScrollableScrollPhysics() : null,
      itemCount: m.pages,
      itemBuilder: (context, i) => SizedBox(
        height: _offsets[i + 1] - _offsets[i],
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Align(
            alignment: Alignment.topCenter,
            child: _ScrollPage(model: m, index: i, size: sizes[i], scale: scale),
          ),
        ),
      ),
    );
    if (widest <= box.maxWidth) return list;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: pinching ? const NeverScrollableScrollPhysics() : null,
      child: SizedBox(width: widest, height: box.maxHeight, child: list),
    );
  }
}

/// One page of the Scroll layout at the shared scale.
class _ScrollPage extends StatelessWidget {
  const _ScrollPage({required this.model, required this.index, required this.size, required this.scale});
  final NovelPdfModel model;
  final int index;
  final PdfPageSize size;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return _PageImage(
      future: model.image(index, scale * dpr, crop: model.viewPrefs.crop),
      scale: scale,
      size: size,
      matches: model.matches(index),
      current: model.currentHitPage == index,
    );
  }
}

class _SpreadView extends StatelessWidget {
  const _SpreadView({required this.model, required this.pages, required this.box});
  final NovelPdfModel model;
  final List<int> pages;
  final Size box;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return FutureBuilder<List<PdfPageSize>>(
      future: Future.wait([for (final p in pages) model.pageSize(p)]),
      builder: (context, snap) {
        final sizes = snap.data;
        if (sizes == null) return const Center(child: CupertinoActivityIndicator());
        final totalW = sizes.fold<double>(0, (a, s) => a + s.width);
        final maxH = sizes.fold<double>(0, (a, s) => math.max(a, s.height));
        final fit = model.bookPrefs.fit;
        final scale = PdfReading.fitScale(fit, zoom: model.bookPrefs.zoom, page: PdfSize(totalW, maxH), box: PdfSize(box.width, box.height));
        final crop = model.viewPrefs.crop;
        final row = Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < pages.length; i++)
              _PageImage(
                future: model.image(pages[i], scale * dpr, crop: crop),
                scale: scale,
                size: sizes[i],
                matches: model.matches(pages[i]),
                current: model.currentHitPage == pages[i],
              ),
          ],
        );
        // Centred in the box; a page larger than the box (Width on a tall page, or Zoom) scrolls inside it.
        final wide = totalW * scale > box.width + 0.5;
        final tall = maxH * scale > box.height + 0.5;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: wide ? null : const NeverScrollableScrollPhysics(),
          child: SizedBox(
            width: math.max(box.width, totalW * scale),
            child: SingleChildScrollView(
              physics: tall ? null : const NeverScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.height),
                child: Center(child: row),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PageImage extends StatelessWidget {
  const _PageImage({required this.future, required this.scale, required this.size, this.matches, this.current = false});
  final Future<NovelPdfPageImage> future;
  final double scale;
  final PdfPageSize size;

  /// The search's matches on this page (PDFKit's `highlightedSelections`); [current] when it holds the current one.
  final Future<List<PdfRect>>? matches;
  final bool current;

  @override
  Widget build(BuildContext context) => FutureBuilder<NovelPdfPageImage>(
        future: future,
        builder: (context, snap) {
          final data = snap.data;
          final w = size.width * scale;
          final h = size.height * scale;
          if (data == null) {
            return Container(width: w, height: h, color: const Color(0xFFFFFFFF), child: snap.hasError ? null : const Center(child: CupertinoActivityIndicator()));
          }
          final c = data.crop;
          final shownW = w * (c.x1 - c.x0);
          final shownH = h * (c.y1 - c.y0);
          final page = CustomPaint(size: Size(shownW, shownH), painter: _PagePainter(data.image, c));
          final found = matches;
          if (found == null) return page;
          return FutureBuilder<List<PdfRect>>(
            future: found,
            builder: (context, hits) => CustomPaint(
              size: Size(shownW, shownH),
              foregroundPainter: _MatchPainter(hits.data ?? const [], c, current: current),
              child: page,
            ),
          );
        },
      );
}

/// The search's matches over a page: every one in yellow, the current one (the first on the current page) as the
/// selection, as PDFKit draws `highlightedSelections` and the current selection.
class _MatchPainter extends CustomPainter {
  _MatchPainter(this.rects, this.crop, {required this.current});
  final List<PdfRect> rects;
  final PdfRect crop;
  final bool current;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = crop.x1 - crop.x0;
    final ch = crop.y1 - crop.y0;
    if (cw <= 0 || ch <= 0) return;
    final highlight = Paint()..color = const Color(0x66FFD60A);
    final selected = Paint()..color = const Color(0x660A84FF);
    for (var i = 0; i < rects.length; i++) {
      final r = rects[i];
      final rect = Rect.fromLTRB(
        (r.x0 - crop.x0) / cw * size.width,
        (r.y0 - crop.y0) / ch * size.height,
        (r.x1 - crop.x0) / cw * size.width,
        (r.y1 - crop.y0) / ch * size.height,
      ).inflate(1);
      canvas.drawRect(rect, current && i == 0 ? selected : highlight);
    }
  }

  @override
  bool shouldRepaint(_MatchPainter old) => old.rects != rects || old.crop != crop || old.current != current;
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.image, this.crop);
  final dynamic image;
  final PdfRect crop;

  @override
  void paint(Canvas canvas, Size size) {
    final iw = (image.width as int).toDouble();
    final ih = (image.height as int).toDouble();
    final src = Rect.fromLTRB(crop.x0 * iw, crop.y0 * ih, crop.x1 * iw, crop.y1 * ih);
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.image != image || old.crop != crop;
}

// MARK: Sheets

class _PdfSheet extends StatelessWidget {
  const _PdfSheet({required this.model, required this.onPick});
  final NovelPdfModel model;
  final void Function(int page) onPick;

  @override
  Widget build(BuildContext context) {
    final tab = model.sheet ?? NovelPdfTab.contents;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.s),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<NovelPdfTab>(
              groupValue: tab,
              children: {
                NovelPdfTab.contents: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(context.l10n.novelsPdfContents)),
                NovelPdfTab.pages: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(context.l10n.novelsPdfPages)),
              },
              onValueChanged: (v) => v == null ? null : model.openSheet(v),
            ),
          ),
        ),
        Expanded(child: tab == NovelPdfTab.contents ? _contents(context) : _pages(context)),
      ],
    );
  }

  Widget _contents(BuildContext context) {
    final entries = model.outline;
    if (entries.isEmpty) {
      return Center(
        child: EmptyStateView(
          icon: CupertinoIcons.list_bullet,
          title: context.l10n.novelsPdfNoContents,
          message: context.l10n.novelsPdfNoOutline,
        ),
      );
    }
    final current = PdfReading.currentEntry(entries, page: model.page);
    return ListView.builder(
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final isCurrent = e.id == current?.id;
        return PressableRow(
          onTap: () => onPick(e.page),
          padding: EdgeInsets.only(left: Spacing.l + e.depth * 16.0, right: Spacing.l),
          child: Row(
            children: [
              Container(width: 3, height: 26, decoration: BoxDecoration(color: isCurrent ? context.novelsAccent : null, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 10),
              Expanded(child: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: context.palette.onSurface))),
              Text('${e.page + 1}', style: IosType.footnote.tabular.copyWith(color: context.novelsMuted)),
            ],
          ),
        );
      },
    );
  }

  Widget _pages(BuildContext context) => GridView.builder(
        padding: const EdgeInsets.all(Spacing.l),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 110, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.62),
        itemCount: model.pages,
        itemBuilder: (context, i) => GestureDetector(
          onTap: () => onPick(i),
          child: Column(
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    border: Border.all(color: i == model.page ? context.novelsAccent : context.palette.separator, width: i == model.page ? 2 : 0.5),
                  ),
                  child: FutureBuilder<NovelPdfPageImage>(
                    future: model.image(i, 0.25, crop: false),
                    builder: (context, snap) => snap.data == null
                        ? const SizedBox.expand()
                        : RawImage(image: snap.data!.image, fit: BoxFit.contain),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text('${i + 1}', style: IosType.caption2.tabular.copyWith(color: context.novelsMuted)),
            ],
          ),
        ),
      );
}

class _PdfSettings extends StatelessWidget {
  const _PdfSettings({required this.model});
  final NovelPdfModel model;

  @override
  Widget build(BuildContext context) {
    final prefs = model.viewPrefs;
    final fit = model.bookPrefs.fit;
    Widget segmented<T extends Object>(T value, Map<T, String> options, void Function(T) onChanged) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<T>(
              groupValue: value,
              children: {for (final e in options.entries) e.key: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(e.value))},
              onValueChanged: (v) => v == null ? null : onChanged(v),
            ),
          ),
        );
    Widget swatch(PdfTheme theme) {
      final selected = prefs.theme == theme;
      final name = switch (theme) {
        PdfTheme.paper => context.l10n.novelsSettingsThemePaper,
        PdfTheme.sepia => context.l10n.novelsSettingsThemeSepia,
        PdfTheme.night => context.l10n.novelsSettingsThemeNight,
        PdfTheme.black => context.l10n.novelsSettingsThemeBlack,
      };
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: name,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => model.setView(prefs.copyWith(theme: theme)),
            child: Column(children: [
              Container(
                constraints: const BoxConstraints(minHeight: 52),
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: novelHexColor(theme.deskBg),
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: selected ? context.novelsAccent : context.palette.onSurface.withValues(alpha: 0.2),
                      width: selected ? 3 : 1,
                    ),
                  ),
                ),
                child: Text('Aa', style: IosType.title3.semibold.copyWith(fontFamily: 'serif', color: novelHexColor(theme.deskFg))),
              ),
              const SizedBox(height: 6),
              Text(name, style: IosType.caption.copyWith(color: context.palette.onSurface)),
            ]),
          ),
        ),
      );
    }

    final zoomPercent = (model.bookPrefs.zoom * 100).round();
    return ListView(
      padding: const EdgeInsets.only(top: Spacing.s, bottom: Spacing.xxl).plusBottomInset(context),
      children: [
        GroupedSection(header: context.l10n.novelsReaderTheme, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 12),
            child: Row(children: [
              for (final (i, theme) in PdfTheme.values.indexed) ...[if (i > 0) const SizedBox(width: 12), swatch(theme)],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.xs),
            child: Row(children: [
              Icon(CupertinoIcons.sun_min, size: 18, color: context.novelsMuted),
              Expanded(
                child: Semantics(
                  label: context.l10n.novelsPdfBrightness,
                  child: CupertinoSlider(
                    value: prefs.brightness,
                    min: PdfReading.minBrightness,
                    max: PdfReading.maxBrightness,
                    activeColor: context.novelsAccent,
                    onChanged: (v) => model.setView(prefs.copyWith(brightness: v)),
                  ),
                ),
              ),
              Icon(CupertinoIcons.sun_max, size: 18, color: context.novelsMuted),
            ]),
          ),
        ]),
        GroupedSection(header: context.l10n.novelsPdfPages, children: [
          segmented(prefs.layout, {PdfLayout.paged: context.l10n.novelsModePaged, PdfLayout.scroll: context.l10n.novelsModeScroll}, (v) => model.setView(prefs.copyWith(layout: v))),
          // A segmented picker in a form shows no label; VoiceOver reads "Two pages".
          Semantics(label: context.l10n.novelsPdfTwoPages, child: segmented(prefs.spread, {PdfSpread.auto: context.l10n.novelsSettingsAuto, PdfSpread.off: context.l10n.commonOff, PdfSpread.on: context.l10n.novelsSettingsOn}, (v) => model.setView(prefs.copyWith(spread: v)))),
          SwitchRow(title: context.l10n.novelsPdfFirstPageAlone, value: prefs.coverAlone, onChanged: (v) => model.setView(prefs.copyWith(coverAlone: v))),
          SwitchRow(title: context.l10n.novelsPdfCropMargins, value: prefs.crop, onChanged: (v) => model.setView(prefs.copyWith(crop: v))),
        ]),
        GroupedSection(
          header: context.l10n.novelsPdfThisBook,
          footer: context.l10n.novelsPdfThisBookFooter,
          children: [
            segmented(fit, {PdfFit.page: context.l10n.novelsPdfFitPageOption, PdfFit.width: context.l10n.novelsPdfFitWidthOption, PdfFit.custom: context.l10n.novelsPdfZoomOption}, (v) => model.setFit(v)),
            if (fit == PdfFit.custom)
              PressableRow(
                child: Row(children: [
                  Expanded(child: Text(context.l10n.novelsPdfZoom(zoomPercent), style: IosType.body.copyWith(color: context.palette.onSurface))),
                  SettingsStepper(
                    canDecrement: model.bookPrefs.zoom > PdfReading.minZoom,
                    canIncrement: model.bookPrefs.zoom < PdfReading.maxZoom,
                    onDecrement: () => model.setFit(PdfFit.custom, zoom: PdfReading.zoomStep(model.bookPrefs.zoom, direction: -1)),
                    onIncrement: () => model.setFit(PdfFit.custom, zoom: PdfReading.zoomStep(model.bookPrefs.zoom, direction: 1)),
                  ),
                ]),
              ),
          ],
        ),
      ],
    );
  }
}

/// The Minimal overlay (iOS `ReaderMinimalOverlay.swift`): small glass controls at the edges and none across the
/// page. A close button and a title capsule along the top; the settings gear with up to three chosen buttons on one
/// edge; the shortcuts button, the page slider and the chapter buttons in a column on the other (or the slider along
/// the bottom). A tap on the dashed shortcuts button opens its menu; its long press, double tap and swipes run the
/// actions set for them.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';
import 'reader_chrome.dart';
import 'reader_settings.dart';
import 'reading_mode.dart';
import 'sleep_timer.dart';

const _white = Color(0xFFFFFFFF);
const _shadow = [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 3))];

/// A button under the gear: how it looks now and what it does.
class MinimalButtonSpec {
  const MinimalButtonSpec({
    required this.label,
    this.onTap,
    this.shortcut,
    this.icon,
    this.glyph,
    this.highlighted = false,
    this.semanticValue,
    this.menu,
    this.anchorKey,
  }) : assert(onTap != null || shortcut != null || menu != null);
  final IconData? icon;
  final ReaderGlyph? glyph;
  final String label;
  final bool highlighted;
  final VoidCallback? onTap;
  final String? semanticValue;

  /// Opens this menu instead of running [onTap] (Translate once it is on).
  final List<YorinMenuEntry> Function()? menu;

  /// Marks the button, for the one-time tip that points at it.
  final GlobalKey? anchorKey;

  /// Runs through the shortcuts menu instead (iOS `runMinimalButton` → `runShortcut`): Reading mode and Sleep
  /// timer open the menu on their own page beside the column.
  final ShortcutAction? shortcut;
}

/// iOS `chapterSubtitle`'s number: `.number.precision(.fractionLength(0...2))`, so 10, 10.5 or 10.33, grouped by
/// thousands.
String minimalChapterNumber(double number) {
  final fixed = number.toStringAsFixed(2);
  var (whole, fraction) = (fixed.substring(0, fixed.length - 3), fixed.substring(fixed.length - 2));
  fraction = fraction.replaceFirst(RegExp(r'0+$'), '');
  final negative = whole.startsWith('-');
  if (negative) whole = whole.substring(1);
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
    grouped.write(whole[i]);
  }
  return '${negative ? '-' : ''}$grouped${fraction.isEmpty ? '' : '.$fraction'}';
}

/// A row of the shortcuts menu.
class ShortcutRowSpec {
  const ShortcutRowSpec({required this.action, required this.title, required this.icon, this.glyph, this.hint});
  final ShortcutAction action;
  final String title;
  final IconData icon;
  final ReaderGlyph? glyph;
  final String? hint;
}

enum _ShortcutsPage { main, readingMode, sleepTimer }

/// The symbol of a shortcut action (iOS `ReaderShortcutAction.systemImage`).
({IconData icon, ReaderGlyph? glyph}) shortcutSymbol(ShortcutAction action) => switch (action) {
      ShortcutAction.none => (icon: CupertinoIcons.slash_circle, glyph: null),
      ShortcutAction.stylisedScreenshot => (icon: CupertinoIcons.sparkles, glyph: null),
      ShortcutAction.longScreenshot => (icon: CupertinoIcons.rectangle_expand_vertical, glyph: null),
      ShortcutAction.bookmarkPage => (icon: CupertinoIcons.bookmark, glyph: ReaderGlyph.bookmarkSquare),
      ShortcutAction.autoScroll => (icon: CupertinoIcons.play_fill, glyph: null),
      ShortcutAction.selectText => (icon: CupertinoIcons.text_cursor, glyph: null),
      ShortcutAction.savePage => (icon: CupertinoIcons.arrow_down_to_line, glyph: null),
      ShortcutAction.sharePage => (icon: CupertinoIcons.share, glyph: null),
      ShortcutAction.chapters => (icon: CupertinoIcons.list_bullet, glyph: null),
      ShortcutAction.readingMode => (icon: CupertinoIcons.book, glyph: null),
      ShortcutAction.sleepTimer => (icon: CupertinoIcons.moon_zzz, glyph: null),
      ShortcutAction.nextChapter => (icon: CupertinoIcons.forward_end, glyph: null),
      ShortcutAction.previousChapter => (icon: CupertinoIcons.backward_end, glyph: null),
      ShortcutAction.cropBorders => (icon: CupertinoIcons.crop, glyph: null),
    };

class ReaderMinimalOverlay extends StatefulWidget {
  const ReaderMinimalOverlay({
    super.key,
    required this.settings,
    required this.title,
    required this.subtitle,
    required this.onClose,
    required this.onInfo,
    required this.page,
    required this.pageCount,
    required this.rightToLeft,
    required this.onSlide,
    required this.onSlideEnd,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.onSettings,
    required this.buttons,
    this.translate,
    required this.shortcutRows,
    required this.runShortcut,
    required this.mode,
    required this.onMode,
    required this.sleepMinutes,
    required this.onSleep,
    required this.onEditShortcuts,
  });

  final ReaderSettings settings;
  final String title;
  final String? subtitle;
  final VoidCallback onClose;
  final VoidCallback onInfo;
  final int page;
  final int pageCount;
  final bool rightToLeft;
  final ValueChanged<int> onSlide;
  final ValueChanged<int> onSlideEnd;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  final VoidCallback onSettings;
  final List<MinimalButtonSpec> buttons;

  /// Translate, fixed under the gear above the chosen [buttons] (iOS `minimalTranslateButton`); null when it is not
  /// one of the bottom bar's buttons.
  final MinimalButtonSpec? translate;
  final List<ShortcutRowSpec> shortcutRows;
  final ValueChanged<ShortcutAction> runShortcut;
  final ReadingMode mode;
  final ValueChanged<ReadingMode> onMode;
  final int sleepMinutes;
  final ValueChanged<int> onSleep;
  final VoidCallback onEditShortcuts;

  @override
  State<ReaderMinimalOverlay> createState() => _ReaderMinimalOverlayState();
}

class _ReaderMinimalOverlayState extends State<ReaderMinimalOverlay> {
  bool _menu = false;
  var _page = _ShortcutsPage.main;

  void _run(ShortcutAction action) {
    if (action == ShortcutAction.readingMode || action == ShortcutAction.sleepTimer) {
      setState(() {
        _page = action == ShortcutAction.readingMode ? _ShortcutsPage.readingMode : _ShortcutsPage.sleepTimer;
        _menu = true;
      });
      return;
    }
    setState(() => _menu = false);
    widget.runShortcut(action);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final side = s.minimalSliderSide;
    final flipped = side == MinimalSliderSide.right;
    final buttonsLeft = s.minimalButtonsSide == MinimalButtonsSide.left;
    final stacked = s.minimalButtonsSide.sharesEdge(side);
    // The gear, Translate and the chosen buttons.
    final stackedHeight = stacked ? 44 + (widget.buttons.length + (widget.translate == null ? 0 : 1)) * 52.0 : 0.0;
    final showsSideSlider = side != MinimalSliderSide.bottom && s.showPageSlider && widget.pageCount > 1;
    final showsBottomSlider = side == MinimalSliderSide.bottom && s.showPageSlider && widget.pageCount > 1;
    final padding = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16 + padding.left, padding.top + 4, 16 + padding.right, padding.bottom + 4),
      child: LayoutBuilder(builder: (context, box) {
        final fraction = side == MinimalSliderSide.bottom ? 0.0 : s.minimalSliderPlacement.fraction;
        Widget sliderColumn(double height) => _FractionalColumn(
              fraction: fraction,
              trailing: flipped,
              child: _leftColumn(showsSideSlider, height, stackedHeight, showsBottomSlider),
            );
        return Stack(children: [
          if (_menu)
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _menu = false)),
            ),
          Column(spacing: 8, children: [
            _topRow(),
            Expanded(
              child: stacked
                  ? Column(spacing: 8, children: [
                      Align(alignment: flipped ? Alignment.centerRight : Alignment.centerLeft, child: _buttonsColumn()),
                      Expanded(child: sliderColumn(box.maxHeight)),
                    ])
                  : Stack(children: [
                      Align(alignment: buttonsLeft ? Alignment.topLeft : Alignment.topRight, child: _buttonsColumn()),
                      Positioned.fill(child: sliderColumn(box.maxHeight)),
                    ]),
            ),
            if (showsBottomSlider)
              SizedBox(
                height: 44,
                child: _MinimalHorizontalSlider(
                  page: widget.page,
                  count: widget.pageCount,
                  rightToLeft: widget.rightToLeft,
                  onChanged: widget.onSlide,
                  onChangeEnd: widget.onSlideEnd,
                ),
              ),
          ]),
          if (_menu)
            Align(
              alignment: flipped ? Alignment.centerRight : Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(left: flipped ? 0 : 68, right: flipped ? 68 : 0),
                child: _shortcutsMenu(),
              ),
            ),
        ]);
      }),
    );
  }

  Widget _topRow() => Row(spacing: 8, children: [
        MinimalButton(icon: CupertinoIcons.xmark, label: context.l10n.readerCloseReader, onTap: widget.onClose),
        Expanded(
          child: ReaderGlass(
            radius: BorderRadius.circular(100),
            tint: 0.3,
            shadow: _shadow,
            padding: const EdgeInsets.only(left: 16, right: 2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(spacing: 6, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, spacing: 1, children: [
                    Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: _white)),
                    if (widget.subtitle case final subtitle?)
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.7))),
                  ]),
                ),
                Semantics(
                  button: true,
                  label: context.l10n.readerChapterInfo,
                  hint: context.l10n.readerChapterInfoHint,
                  onTap: widget.onInfo,
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onInfo,
                    child: const SizedBox.square(dimension: 44, child: Icon(CupertinoIcons.info_circle, size: 24, color: _white)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]);

  Widget _buttonsColumn() => Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        MinimalButton(icon: CupertinoIcons.gear, label: context.l10n.readerSettingsTitle, onTap: widget.onSettings),
        for (final b in [?widget.translate, ...widget.buttons])
          MinimalButton(
            key: b.anchorKey,
            icon: b.icon,
            glyph: b.glyph,
            label: b.label,
            semanticValue: b.semanticValue,
            highlighted: b.highlighted,
            menu: b.menu,
            onTap: switch (b.shortcut) {
              final action? => () => _run(action),
              null => b.onTap,
            },
          ),
      ]);

  Widget _leftColumn(bool showsSlider, double height, double stackedHeight, bool bottomSlider) {
    final s = widget.settings;
    var reserved = 8.0 + 52 + 8 + 44 + 8;
    if (s.showChapterButtons) reserved += 96;
    if (bottomSlider) reserved += 52;
    if (stackedHeight > 0) reserved += stackedHeight + 8;
    final fitting = math.max(height - reserved, 60.0);
    final sliderHeight = math.min(math.min(math.max(height * 0.22, 110.0), 220.0), fitting);
    return Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
      _ShortcutsButton(
        settings: s,
        onOpen: () => setState(() {
          _page = _ShortcutsPage.main;
          _menu = !_menu;
        }),
        run: _run,
      ),
      if (showsSlider)
        SizedBox(
          width: 44,
          height: sliderHeight,
          child: _MinimalPageSlider(page: widget.page, count: widget.pageCount, onChanged: widget.onSlide, onChangeEnd: widget.onSlideEnd),
        ),
      if (s.showChapterButtons)
        ReaderGlass(
          radius: BorderRadius.circular(100),
          tint: 0.3,
          shadow: _shadow,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _chapterButton(previous: true),
            _chapterButton(previous: false),
          ]),
        ),
    ]);
  }

  Widget _chapterButton({required bool previous}) {
    final onTap = previous ? widget.onPreviousChapter : widget.onNextChapter;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: previous ? context.l10n.readerShortcutPreviousChapter : context.l10n.readerShortcutNextChapter,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.lightImpact();
                onTap();
              },
        child: Opacity(
          opacity: onTap == null ? 0.35 : 1,
          child: SizedBox.square(
            dimension: 44,
            child: Icon(previous ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, size: 19, color: _white),
          ),
        ),
      ),
    );
  }

  Widget _shortcutsMenu() {
    Widget header(String title, {required bool back}) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: back ? () => setState(() => _page = _ShortcutsPage.main) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(spacing: 6, children: [
              if (back) Icon(CupertinoIcons.chevron_left, size: 12, color: _white.withValues(alpha: 0.6)),
              Text(title, style: IosType.caption.semibold.copyWith(color: _white.withValues(alpha: 0.6))),
            ]),
          ),
        );
    Widget row(String title, {IconData? icon, ReaderGlyph? glyph, String? hint, required VoidCallback onTap}) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: _white.withValues(alpha: 0.08)))),
            child: Row(spacing: 12, children: [
              SizedBox(width: 22, child: Center(child: ReaderSymbol(icon: icon, glyph: glyph, size: 17, color: _white))),
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: _white))),
              if (hint != null) Text(hint, style: TextStyle(fontSize: 12, color: _white.withValues(alpha: 0.55))),
            ]),
          ),
        );
    final children = switch (_page) {
      _ShortcutsPage.main => [
          header(context.l10n.readerShortcutsMenuTitle, back: false),
          for (final r in widget.shortcutRows) row(r.title, icon: r.icon, glyph: r.glyph, hint: r.hint, onTap: () => _run(r.action)),
          row(context.l10n.readerEditShortcuts, icon: CupertinoIcons.slider_horizontal_3, onTap: () {
            setState(() => _menu = false);
            widget.onEditShortcuts();
          }),
        ],
      _ShortcutsPage.readingMode => [
          header(context.l10n.readerShortcutReadingMode, back: true),
          for (final mode in ReadingMode.values)
            row(
              mode.label(context.l10n),
              icon: mode == widget.mode ? CupertinoIcons.checkmark : readingModeSymbol(mode).icon,
              glyph: mode == widget.mode ? null : readingModeSymbol(mode).glyph,
              onTap: () {
                setState(() => _menu = false);
                widget.onMode(mode);
              },
            ),
        ],
      _ShortcutsPage.sleepTimer => [
          header(context.l10n.readerShortcutSleepTimer, back: true),
          for (final minutes in [...SleepTimerState.choices, SleepTimerState.chapterEnd])
            row(
              SleepTimerState.title(context.l10n, minutes),
              icon: minutes == widget.sleepMinutes ? CupertinoIcons.checkmark : CupertinoIcons.moon_zzz,
              onTap: () {
                widget.onSleep(minutes);
                setState(() => _menu = false);
              },
            ),
        ],
    };
    return SizedBox(
      width: 268,
      child: ReaderGlass(
        radius: BorderRadius.circular(18),
        tint: 0.5,
        shadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, 8))],
        child: Semantics(label: context.l10n.readerShortcutsMenuTitle, container: true, child: Column(mainAxisSize: MainAxisSize.min, children: children)),
      ),
    );
  }
}

/// A 44 point glass circle (iOS `MinimalButton`): an 18 pt medium symbol, the accent when [highlighted].
class MinimalButton extends StatelessWidget {
  const MinimalButton({
    super.key,
    this.icon,
    this.glyph,
    required this.label,
    required this.onTap,
    this.highlighted = false,
    this.semanticValue,
    this.menu,
  }) : assert(onTap != null || menu != null);
  final IconData? icon;
  final ReaderGlyph? glyph;
  final String label;
  final bool highlighted;
  final VoidCallback? onTap;
  final String? semanticValue;

  /// Opens this menu from the button instead of [onTap].
  final List<YorinMenuEntry> Function()? menu;

  @override
  Widget build(BuildContext context) {
    final face = SizedBox.square(
      dimension: 44,
      child: ReaderGlass(
        radius: BorderRadius.circular(22),
        tint: 0.3,
        shadow: _shadow,
        child: Center(
          child: ReaderSymbol(icon: icon, glyph: glyph, size: 18, color: highlighted ? context.palette.primary : _white),
        ),
      ),
    );
    if (menu case final entries?) {
      return Semantics(value: semanticValue, child: YorinMenuButton(semanticLabel: label, entries: entries, child: face));
    }
    return Semantics(
      button: true,
      label: label,
      value: semanticValue,
      excludeSemantics: true,
      child: GestureDetector(onTap: onTap, child: face),
    );
  }
}

/// The dashed-square button (iOS `ShortcutsButton`): a tap opens the menu; a long press, double tap and the swipes
/// run their actions.
class _ShortcutsButton extends StatelessWidget {
  const _ShortcutsButton({required this.settings, required this.onOpen, required this.run});
  final ReaderSettings settings;
  final VoidCallback onOpen;
  final ValueChanged<ShortcutAction> run;

  @override
  Widget build(BuildContext context) {
    Offset drag = Offset.zero;
    // VoiceOver gets an action for each gesture's assigned shortcut (iOS `accessibilityActions`), as the gestures
    // themselves cannot be made with VoiceOver on.
    final actions = <CustomSemanticsAction, VoidCallback>{
      for (final gesture in ShortcutGesture.values)
        if (settings.shortcut(gesture) case final action when action != ShortcutAction.none)
          CustomSemanticsAction(label: action.label(context.l10n)): () => run(action),
    };
    return Semantics(
      button: true,
      label: context.l10n.readerShortcutsMenuTitle,
      hint: context.l10n.readerShortcutsMenuHint,
      excludeSemantics: true,
      onTap: onOpen,
      customSemanticsActions: actions,
      child: GestureDetector(
        onTap: onOpen,
        onDoubleTap: () => run(settings.shortcut(ShortcutGesture.doubleTap)),
        onLongPress: () {
          Haptics.play(HapticEvent.toggle);
          run(settings.shortcut(ShortcutGesture.longPress));
        },
        onPanStart: (_) => drag = Offset.zero,
        onPanUpdate: (d) => drag += d.delta,
        onPanEnd: (_) {
          if (ShortcutGesture.swipe(drag.dx, drag.dy) case final gesture?) run(settings.shortcut(gesture));
        },
        child: SizedBox.square(
          dimension: 44,
          child: ReaderGlass(
            radius: BorderRadius.circular(22),
            tint: 0.3,
            shadow: _shadow,
            child: const Center(child: ReaderGlyphIcon(ReaderGlyph.squareDashed, size: 18, color: _white)),
          ),
        ),
      ),
    );
  }
}

/// Puts its child on an edge, [fraction] of the way up the free height (iOS `MinimalFractionalColumn`).
class _FractionalColumn extends SingleChildRenderObjectWidget {
  const _FractionalColumn({required this.fraction, required this.trailing, required super.child});
  final double fraction;
  final bool trailing;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFractional(fraction, trailing);

  @override
  void updateRenderObject(BuildContext context, _RenderFractional render) => render
    ..fraction = fraction
    ..trailing = trailing
    ..markNeedsLayout();
}

class _RenderFractional extends RenderShiftedBox {
  _RenderFractional(this.fraction, this.trailing) : super(null);
  double fraction;
  bool trailing;

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child;
    if (child == null) return;
    child.layout(constraints.loosen(), parentUsesSize: true);
    final top = math.max(size.height - child.size.height, 0) * (1 - fraction.clamp(0.0, 1.0));
    (child.parentData! as BoxParentData).offset = Offset(trailing ? size.width - child.size.width : 0, top);
  }
}

/// The vertical page slider in a capsule (iOS `MinimalPageSlider`): the filled part is the progress, the page number
/// under its edge, the count at the bottom.
class _MinimalPageSlider extends StatelessWidget {
  const _MinimalPageSlider({required this.page, required this.count, required this.onChanged, required this.onChangeEnd});
  final int page;
  final int count;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final height = box.maxHeight;
        final index = page.clamp(0, math.max(count - 1, 0)).toInt();
        final fraction = count > 1 ? index / (count - 1) : 0.0;
        final fill = math.max(height * 0.1, math.min(height * fraction, height));
        final late = fill > height * 0.62;
        int? last;
        void move(double y) {
          final p = VerticalPageSlider.pageAt(y, height, count);
          if (p != last) {
            last = p;
            HapticFeedback.selectionClick();
            onChanged(p);
          }
        }

        return Semantics(
          slider: true,
          label: context.l10n.readerPageSliderLabel,
          value: context.l10n.readerPageOf(index + 1, count),
          child: GestureDetector(
            onVerticalDragStart: (d) => move(d.localPosition.dy),
            onVerticalDragUpdate: (d) => move(d.localPosition.dy),
            onVerticalDragEnd: (_) => onChangeEnd(last ?? index),
            onTapUp: (d) => onChangeEnd(VerticalPageSlider.pageAt(d.localPosition.dy, height, count)),
            child: ReaderGlass(
              radius: BorderRadius.circular(22),
              tint: 0.3,
              shadow: _shadow,
              child: Stack(children: [
                Positioned(left: 0, right: 0, top: 0, height: fill, child: ColoredBox(color: _white.withValues(alpha: 0.92))),
                Positioned(
                  left: 0,
                  right: 0,
                  top: late ? fill - 20 : fill + 4,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: late ? const Color(0xCC000000) : _white,
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 8,
                  child: Text(
                    '$count',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: fill > height - 24 ? const Color(0x8C000000) : _white.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      });
}

/// The page slider along the bottom in a capsule (iOS `MinimalHorizontalSlider`), filled from the edge the first
/// page is at.
class _MinimalHorizontalSlider extends StatelessWidget {
  const _MinimalHorizontalSlider({
    required this.page,
    required this.count,
    required this.rightToLeft,
    required this.onChanged,
    required this.onChangeEnd,
  });
  final int page;
  final int count;
  final bool rightToLeft;
  final ValueChanged<int> onChanged;
  final ValueChanged<int> onChangeEnd;

  int _pageAt(double x, double width) {
    if (count <= 1) return 0;
    var fraction = ((x - 11) / math.max(width - 22, 1)).clamp(0.0, 1.0);
    if (rightToLeft) fraction = 1 - fraction;
    return (fraction * (count - 1)).round();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth;
        final index = page.clamp(0, math.max(count - 1, 0)).toInt();
        final fraction = count > 1 ? index / (count - 1) : 0.0;
        final fill = math.max(width * 0.1, math.min(width * fraction, width));
        final late = fill > width - 70;
        int? last;
        void move(double x) {
          final p = _pageAt(x, width);
          if (p != last) {
            last = p;
            HapticFeedback.selectionClick();
            onChanged(p);
          }
        }

        final numberOffset = late ? math.max(fill - 30, 6.0) : fill + 8;
        return Semantics(
          slider: true,
          label: context.l10n.readerPageSliderLabel,
          value: context.l10n.readerPageOf(index + 1, count),
          child: GestureDetector(
            onHorizontalDragStart: (d) => move(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => move(d.localPosition.dx),
            onHorizontalDragEnd: (_) => onChangeEnd(last ?? index),
            onTapUp: (d) => onChangeEnd(_pageAt(d.localPosition.dx, width)),
            child: ReaderGlass(
              radius: BorderRadius.circular(22),
              tint: 0.3,
              shadow: _shadow,
              child: Stack(alignment: Alignment.centerLeft, children: [
                Positioned(
                  top: 0,
                  bottom: 0,
                  width: fill,
                  left: rightToLeft ? null : 0,
                  right: rightToLeft ? 0 : null,
                  child: ColoredBox(color: _white.withValues(alpha: 0.92)),
                ),
                Positioned(
                  left: rightToLeft ? null : numberOffset,
                  right: rightToLeft ? numberOffset : null,
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: late ? const Color(0xCC000000) : _white,
                    ),
                  ),
                ),
                if (!late)
                  Positioned(
                    left: rightToLeft ? 14 : null,
                    right: rightToLeft ? null : 14,
                    child: Text(
                      '$count',
                      style: TextStyle(fontSize: 11, fontFeatures: const [FontFeature.tabularFigures()], color: _white.withValues(alpha: 0.6)),
                    ),
                  ),
              ]),
            ),
          ),
        );
      });
}

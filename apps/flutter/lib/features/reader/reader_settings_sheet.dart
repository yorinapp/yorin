/// The reader's Settings sheet (iOS `ReaderSettingsSheet` and `ReaderInterfaceSettingsSections`): "Reader settings"
/// with Reading and Interface tabs, in a sheet that opens at half height and drags up to full. Reading has this
/// series' mode and panel reading, then the defaults; Interface has the overlay style, what shows on screen, the
/// Minimal style's layout, behaviour and the shortcuts button's gestures. The defaults' sections
/// ([readerDisplaySettingsSections]) are shared with Settings › Reader.
library;

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_nav_bar.dart' show ScrollEdgeEffect;
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import 'reader_args.dart';
import 'reader_controller.dart';
import 'filter_colour_picker.dart';
import 'reader_android_options.dart';
import 'reader_android_section.dart';
import 'reader_platform.dart';
import 'reader_settings.dart';
import 'reading_mode.dart';
import 'tap_navigation.dart';
import '../../design/widgets/yorin_page_route.dart';

/// The tabs of the settings sheet.
enum ReaderSettingsTab {
  reading,
  interface;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        reading => l10n.readerSettingsTabReading,
        interface => l10n.readerSettingsTabInterface,
      };
}

/// J2K's reader backgrounds (`pref_reader_theme_key`) with iOS's titles, in its order.
List<PickerOption<int>> readerBackgrounds(L10n l10n) => [
      (0, l10n.readerBackgroundWhite),
      (1, l10n.readerBackgroundBlack),
      (2, l10n.readerBackgroundSmartPage),
      (3, l10n.readerBackgroundSmartPageTheme),
      (4, l10n.readerBackgroundGray),
    ];

List<PickerOption<String>> _inverts(L10n l10n) => [
      ('NONE', l10n.readerInvertTappingNone),
      ('HORIZONTAL', l10n.readerInvertTappingHorizontal),
      ('VERTICAL', l10n.readerInvertTappingVertical),
      ('BOTH', l10n.readerInvertTappingBoth),
    ];

List<PickerOption<int>> _tapZones(L10n l10n) => [for (final (c, title) in TapNavigation.codeTitles(l10n).indexed) (c, title)];

/// Opens the sheet on [tab].
/// [onTab] hears the tab chosen, so the reader opens the sheet on it next time (iOS `settingsTab` binding).
Future<void> showReaderSettingsSheet(
  BuildContext context, {
  required ReaderArgs args,
  ReaderSettingsTab tab = ReaderSettingsTab.reading,
  ValueChanged<ReaderSettingsTab>? onTab,
}) =>
    Navigator.of(context, rootNavigator: true).push(ReaderSheetRoute<void>(
      builder: (context) => _ReaderSettingsSheet(args: args, tab: tab, onTab: onTab),
    ));

// MARK: Sheet route

/// An iOS 26 sheet with the medium and large detents: it opens at the medium detent, floating 8 points in from the
/// edges with rounded corners all round and without dimming the reader, and drags up to the large detent (full
/// width, just under the status bar) or down to close. A grabber sits at the top. As on iOS, the sheet's list
/// ([ReaderSheetScroll]) grows the sheet when swiped up at the medium detent and shrinks or closes it when pulled
/// down from its top.
class ReaderSheetRoute<T> extends PopupRoute<T> {
  ReaderSheetRoute({required this.builder, this.startLarge = false});
  final WidgetBuilder builder;
  final bool startLarge;

  /// The dimming is drawn by the sheet itself ([_DetentSheet]), so it fades with the route and with a drag down; the
  /// barrier stays clear and only closes the sheet when tapped.
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => (navigator?.context.l10n ?? currentL10n()).commonClose;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  /// Whether the sheet shows as an iPad form sheet (iOS `.formSheetSizing()`): an iPad whose window is wide enough
  /// for the regular size class; a narrow Split View or Slide Over window keeps the phone sheet with its detents.
  static bool usesFormSheet(Size window) => isPadDevice() && window.width >= 600 && window.height >= 600;

  /// UIKit's form sheet size (540 × 620 points), kept inside the window's safe area.
  static Size formSize(Size window, EdgeInsets padding) => Size(
        math.min(540, window.width - 40),
        math.min(620, window.height - padding.vertical - 40),
      );

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      _DetentSheet(animation: animation, startLarge: startLarge, child: Builder(builder: builder));
}

/// The scroll controller of the enclosing reader sheet: a list that uses it drives the sheet's detents first, as a
/// UIKit sheet's scroll view does. Null outside a [ReaderSheetRoute].
class ReaderSheetScroll extends InheritedWidget {
  const ReaderSheetScroll({super.key, required this.controller, required super.child});
  final ScrollController controller;

  static ScrollController? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ReaderSheetScroll>()?.controller;

  @override
  bool updateShouldNotify(ReaderSheetScroll oldWidget) => controller != oldWidget.controller;
}

class _DetentSheet extends StatefulWidget {
  const _DetentSheet({required this.animation, required this.child, required this.startLarge});
  final Animation<double> animation;
  final Widget child;
  final bool startLarge;

  @override
  State<_DetentSheet> createState() => _DetentSheetState();
}

class _DetentSheetState extends State<_DetentSheet> with SingleTickerProviderStateMixin {
  /// The sheet's height between the detents, null until the first layout (then the start detent).
  double? _height;

  /// How far the sheet is pulled down below the medium detent, on the way to closing.
  double _down = 0;

  /// The sheet moved during the current drag, so it settles on a detent when the drag ends.
  bool _moved = false;

  /// The current drag's recent moves (microseconds on [_clock], the sheet's total travel, positive down): the release
  /// velocity when the gesture's own tracker reports none (a short, quick swipe with few touch samples).
  final _clock = Stopwatch()..start();
  final _samples = <(int, double)>[];
  double _travel = 0;

  double _medium = 0;
  double _large = 0;
  late final _scroll = _SheetScrollController(this);
  late final _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  ({double height, double down})? _from;
  ({double height, double down})? _to;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      final (from, to) = (_from, _to);
      if (from == null || to == null) return;
      final t = Curves.easeOutCubic.transform(_settle.value);
      setState(() {
        _height = from.height + (to.height - from.height) * t;
        _down = from.down + (to.down - from.down) * t;
      });
    });
  }

  @override
  void dispose() {
    _settle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _atLarge => _down == 0 && (_height ?? 0) >= _large - 0.5;

  /// Whether a list drag of [delta] (positive when the finger moves down) moves the sheet instead of the list,
  /// with the list at [pixels] from its top.
  bool _takes(double delta, double pixels) => delta < 0 ? !_atLarge : pixels <= 0;

  /// Moves the sheet by [dy] (positive down): first between the detents, then below the medium one to close.
  void _dragBy(double dy) {
    _settle.stop();
    final height = _height ?? _medium;
    if (!_moved) {
      _samples.clear();
      _travel = 0;
    }
    _travel += dy;
    final now = _clock.elapsedMicroseconds;
    _samples
      ..add((now, _travel))
      ..removeWhere((e) => now - e.$1 > 100000);
    setState(() {
      _moved = true;
      if (dy < 0) {
        final up = -dy;
        final fromDown = math.min(_down, up);
        _down -= fromDown;
        _height = math.min(_large, height + up - fromDown);
      } else {
        final shrink = math.min(dy, height - _medium);
        _height = height - math.max(shrink, 0);
        _down += dy - math.max(shrink, 0);
      }
    });
  }

  /// The speed of the drag's last 100 ms from its own samples (points per second, positive down), 0 when the finger
  /// rested before lifting.
  double get _recentVelocity {
    final now = _clock.elapsedMicroseconds;
    final recent = [for (final e in _samples) if (now - e.$1 <= 100000) e];
    if (recent.length < 2) return 0;
    final dt = recent.last.$1 - recent.first.$1;
    if (dt < 8000) return 0;
    return (recent.last.$2 - recent.first.$2) / dt * 1e6;
  }

  /// Ends a drag with [velocity] (points per second, positive down): close, or settle on the detent UIKit would pick,
  /// the one nearest to where the release velocity carries the sheet.
  void _settleWith(double velocity) {
    if (!_moved) return;
    _moved = false;
    if (velocity.abs() < 50) velocity = _recentVelocity;
    final height = _height ?? _medium;
    if (_down > 0) {
      if (velocity > 700 || _down > _medium * 0.3) {
        Navigator.of(context).pop();
        return;
      }
      _animateTo(height: _medium, down: 0);
      return;
    }
    // As UIKit, a swipe goes on to the detent in its direction; a slow drag lands on the one nearest to where it
    // would carry on to.
    final projected = height - velocity * 0.25;
    final target = velocity < -300
        ? _large
        : velocity > 300
            ? _medium
            : (projected > (_medium + _large) / 2 ? _large : _medium);
    _animateTo(height: target, down: 0);
  }

  void _animateTo({required double height, required double down}) {
    _from = (height: _height ?? _medium, down: _down);
    _to = (height: height, down: down);
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (ReaderSheetRoute.usesFormSheet(media.size)) return _formSheet(context, media);
    final screen = media.size.height;
    // UIKit's medium detent on iPhone, measured on the iPhone 17 Pro (450 of 874 points); the large one stops just
    // under the status bar.
    _medium = math.min(screen / 2 + 13, screen - media.padding.top);
    _large = screen - media.padding.top;
    final height = (_height ??= widget.startLarge ? _large : _medium).clamp(_medium, _large);
    return AnimatedBuilder(
      animation: widget.animation,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(widget.animation.value);
        final grown = _large > _medium ? ((height - _medium) / (_large - _medium)).clamp(0.0, 1.0) : 1.0;
        final inset = 8 * (1 - grown);
        const radius = 38.0;
        // iOS `.sheet` without `presentationBackgroundInteraction` dims the reader behind it at both detents (more in
        // dark mode), fading in with the sheet and out as it is pulled down to close.
        final dim = context.isDark ? const Color(0x7A000000) : const Color(0x33000000);
        final shown = t * (1 - (_down / height).clamp(0.0, 1.0));
        final sheet = Align(
          alignment: Alignment.bottomCenter,
          child: Transform.translate(
            offset: Offset(0, _down + (1 - t) * (height + inset)),
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, inset, inset),
              child: SizedBox(
                height: height,
                child: GestureDetector(
                  onVerticalDragUpdate: (d) => _dragBy(d.delta.dy),
                  onVerticalDragEnd: (d) => _settleWith(d.primaryVelocity ?? 0),
                  child: ClipRSuperellipse(
                    borderRadius: BorderRadius.vertical(
                      top: const Radius.circular(radius),
                      bottom: Radius.circular(radius * (1 - grown)),
                    ),
                    child: MediaQuery(
                      data: media.copyWith(padding: media.padding.copyWith(top: 0, bottom: grown * media.padding.bottom)),
                      // iOS 26 draws a medium-detent sheet's picker values in the label colour, in the accent at large.
                      child: SettingsPickerValueTint(accent: grown, child: child!),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(child: ColoredBox(color: dim.withValues(alpha: dim.a * shown))),
            sheet,
          ],
        );
      },
      child: ReaderSheetScroll(controller: _scroll, child: widget.child),
    );
  }
}

extension on _DetentSheetState {
  /// iOS `.formSheetSizing()` (`presentationSizing(.form)`) on an iPad in regular width: a centred form-sized card
  /// that rises from the bottom over the dimmed reader. iPadOS ignores the detents there, so the card keeps one
  /// height ([_medium] = [_large]) and a pull down from the list's top or the card closes it, as before.
  Widget _formSheet(BuildContext context, MediaQueryData media) {
    final size = ReaderSheetRoute.formSize(media.size, media.padding);
    _medium = size.height;
    _large = size.height;
    final height = _height = size.height;
    const radius = 38.0;
    final dim = context.isDark ? const Color(0x7A000000) : const Color(0x33000000);
    return AnimatedBuilder(
      animation: widget.animation,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(widget.animation.value);
        final shown = t * (1 - (_down / height).clamp(0.0, 1.0));
        final rise = (media.size.height + height) / 2;
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(child: ColoredBox(color: dim.withValues(alpha: dim.a * shown))),
            Center(
              child: Transform.translate(
                offset: Offset(0, _down + (1 - t) * rise),
                child: SizedBox(
                  width: size.width,
                  height: height,
                  child: GestureDetector(
                    onVerticalDragUpdate: (d) => _dragBy(d.delta.dy),
                    onVerticalDragEnd: (d) => _settleWith(d.primaryVelocity ?? 0),
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(radius),
                      child: MediaQuery(
                        data: media.copyWith(size: size, padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero),
                        child: SettingsPickerValueTint(accent: 1, child: child!),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: ReaderSheetScroll(controller: _scroll, child: widget.child),
    );
  }
}

/// The sheet's list controller: its positions hand drags to the sheet while it is between detents.
class _SheetScrollController extends ScrollController {
  _SheetScrollController(this.sheet);
  final _DetentSheetState sheet;

  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _SheetScrollPosition(sheet: sheet, physics: physics, context: context, oldPosition: oldPosition);
}

class _SheetScrollPosition extends ScrollPositionWithSingleContext {
  _SheetScrollPosition({required this.sheet, required super.physics, required super.context, super.oldPosition});
  final _DetentSheetState sheet;

  /// This list's current drag moved the sheet. Only then does the drag's end settle the sheet: the list also goes
  /// ballistic when the sheet resizes it during a drag on the sheet's top, which must not end that drag.
  bool _movedSheet = false;

  @override
  void applyUserOffset(double delta) {
    // [delta] is positive when the finger moves down, as for the sheet.
    if (sheet.mounted && sheet._takes(delta, pixels - minScrollExtent)) {
      _movedSheet = true;
      sheet._dragBy(delta);
    } else {
      super.applyUserOffset(delta);
    }
  }

  @override
  void goBallistic(double velocity) {
    // [velocity] is positive when the content scrolls on (the finger moving up).
    if (_movedSheet && activity is DragScrollActivity) {
      _movedSheet = false;
      if (sheet.mounted && sheet._moved) {
        sheet._settleWith(-velocity);
        super.goBallistic(0);
        return;
      }
    }
    super.goBallistic(velocity);
  }
}

/// The sheet's page: the grabber, an inline title, then [child] on the themed background.
class ReaderSheetScaffold extends StatelessWidget {
  const ReaderSheetScaffold({
    super.key,
    required this.title,
    required this.child,
    this.leading,
    this.below,
    this.background,
    this.handle = true,
    this.scrollController,
  });

  /// The controller of [child]'s list, for its scroll indicator; the sheet's ([ReaderSheetScroll]) when null.
  final ScrollController? scrollController;

  /// The grab handle over the title bar; off where the list is not in a sheet (the iPad side panel).
  final bool handle;
  final String title;
  final Widget child;
  final Widget? leading;

  /// Under the title bar (the sheet's tab picker).
  final Widget? below;

  /// The page colour; the grouped background when null.
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ColoredBox(
      color: background ?? palette.background,
      child: Column(
        children: [
          if (handle) ...[
            const SizedBox(height: 5),
            Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(color: CupertinoColors.tertiaryLabel.resolveFrom(context), borderRadius: BorderRadius.circular(3)),
            ),
          ],
          // The inline navigation bar: the title 37 points below the sheet's top, the content from 66.
          SizedBox(
            // The full width: sized by the title alone, the bar put the leading button on top of the title.
            width: double.infinity,
            // A plain inline navigation bar (44 points) where there is no sheet around it.
            height: handle ? 54 : 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(title, style: IosType.headline.copyWith(color: palette.onSurface)),
                // A 44-point box at the leading edge.
                if (leading != null)
                  Positioned(
                    left: 8,
                    top: 0,
                    bottom: 0,
                    child: Center(child: SizedBox(width: 44, height: 44, child: leading)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          ?below,
          Expanded(
            child: SheetListChrome(
              controller: scrollController ?? ReaderSheetScroll.of(context),
              color: background ?? palette.background,
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// What an iOS 26 sheet's Form or List shows while it scrolls: the system scroll indicator, and the scroll-edge
/// fade (a light blur under a veil of the page colour) where the content goes under the title bar or the picker
/// above it. The fade shows once the list is scrolled off its top, as on iOS.
class SheetListChrome extends StatefulWidget {
  const SheetListChrome({super.key, required this.child, required this.color, this.controller});
  final Widget child;
  final Color color;

  /// The list's controller; null for a list on the primary scroll controller.
  final ScrollController? controller;

  /// The fade's height over the list's top, before its own fade out.
  static const edge = 16.0;

  @override
  State<SheetListChrome> createState() => _SheetListChromeState();
}

class _SheetListChromeState extends State<SheetListChrome> {
  bool _scrolled = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) return false;
    final scrolled = notification.metrics.extentBefore > 0;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            Positioned.fill(child: CupertinoScrollbar(controller: widget.controller, child: widget.child)),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: ScrollEdgeEffect(visible: _scrolled, height: SheetListChrome.edge, color: widget.color),
            ),
          ],
        ),
      );
}

class _ReaderSettingsSheet extends StatefulWidget {
  const _ReaderSettingsSheet({required this.args, required this.tab, this.onTab});
  final ReaderArgs args;
  final ReaderSettingsTab tab;
  final ValueChanged<ReaderSettingsTab>? onTab;

  @override
  State<_ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<_ReaderSettingsSheet> {
  late var _tab = widget.tab;

  @override
  Widget build(BuildContext context) => Navigator(
        onGenerateRoute: (_) => YorinPageRoute<void>(
          builder: (context) => ReaderSheetScaffold(
            title: context.l10n.readerSettingsTitle,
            below: Padding(
              // iOS `.padding(.horizontal, 16).padding(.bottom, 8)`; the picker sits at y≈152 on the simulator, 5
              // points under the scaffold's title bar.
              padding: const EdgeInsets.fromLTRB(16, 5, 16, 8),
              child: SizedBox(
                width: double.infinity,
                // iOS 26's segmented Picker, as the app's settings draw it.
                child: SegmentedCapsule<ReaderSettingsTab>(
                  value: _tab,
                  options: [for (final t in ReaderSettingsTab.values) (t, t.label(context.l10n))],
                  onChanged: (t) {
                    // Each tab opens at its top, as the Form shows the other tab's sections from the start.
                    final scroll = ReaderSheetScroll.of(context);
                    if (scroll != null) {
                      for (final position in scroll.positions) {
                        position.jumpTo(position.minScrollExtent);
                      }
                    }
                    setState(() => _tab = t);
                    widget.onTab?.call(_tab);
                  },
                ),
              ),
            ),
            child: Consumer(builder: (context, ref, _) {
              final sections = _tab == ReaderSettingsTab.interface
                  ? readerInterfaceSections(context, ref)
                  : [..._seriesAndGeneral(context, ref), ...readerDisplaySettingsSections(context, ref)];
              // A Form with standard rows (iOS `ReaderSettingsSheet`): full Form height, 52 pt.
              // A list of its own per tab: the other tab's laid-out rows would correct the jump to the top.
              return ListView(
                key: ValueKey(_tab),
                controller: ReaderSheetScroll.of(context),
                padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
                children: [for (final (i, s) in sections.indexed) i == 0 ? SettingsFirstSection(child: s) : s],
              );
            }),
          ),
        ),
      );

  List<Widget> _seriesAndGeneral(BuildContext context, WidgetRef ref) {
    final reader = ref.watch(readerProvider(widget.args));
    final notifier = ref.read(readerProvider(widget.args).notifier);
    final settings = ref.watch(readerSettingsProvider);
    final series = reader.series;
    final defaultMode = ReadingMode.fromCode(settings.defaultReadingMode == 0 ? 2 : settings.defaultReadingMode);
    final l10n = context.l10n;
    return [
      SettingsGroup(
        header: l10n.readerSeriesHeader,
        footer: l10n.readerSeriesFooter,
        hasLeading: false,
        children: [
          SettingsPickerRow<ReadingMode?>(
            title: l10n.readerReadingMode,
            value: series.readingMode,
            options: [
              (null, l10n.readerDefaultValue(defaultMode.label(l10n))),
              for (final m in ReadingMode.values) (m, m.label(l10n)),
            ],
            onChanged: (m) => notifier.setSeries(m == null ? series.copyWith(clearReadingMode: true) : series.copyWith(readingMode: m)),
          ),
          SettingsSwitchRow(
            title: l10n.readerPanelByPanel,
            value: series.panelByPanel,
            onChanged: reader.mode.isWebtoon ? null : (on) => notifier.setSeries(series.copyWith(panelByPanel: on)),
          ),
          if (series.isCustomized)
            SettingsButtonRow(title: l10n.readerSeriesUseDefaults, onTap: () => notifier.setSeries(const SeriesReaderFlags())),
        ],
      ),
      ...readerGeneralSections(context, ref, sheet: true),
      ...readerAndroidSections(context, ref),
    ];
  }
}

// MARK: Reading sections

/// General, (in the sheet) Display, Paged and Long strip: the first sections of Settings › Reader and of the
/// sheet's Reading tab.
List<Widget> readerGeneralSections(BuildContext context, WidgetRef ref, {bool sheet = false}) {
  final settings = ref.watch(readerSettingsProvider);
  final update = ref.read(readerSettingsProvider.notifier).update;
  final defaultMode = ReadingMode.fromCode(settings.defaultReadingMode == 0 ? 2 : settings.defaultReadingMode);
  final l10n = context.l10n;
  return [
    SettingsGroup(header: l10n.readerGeneralHeader, hasLeading: false, children: [
      SettingsPickerRow<ReadingMode>(
        title: l10n.readerDefaultReadingMode,
        value: defaultMode,
        options: [for (final m in ReadingMode.values) (m, m.label(l10n))],
        onChanged: (m) => update((s) => s.copyWith(defaultReadingMode: m.code)),
      ),
      SettingsPickerRow<int>(
        title: l10n.readerBackground,
        value: settings.background,
        options: readerBackgrounds(l10n),
        onChanged: (c) => update((s) => s.copyWith(background: c)),
      ),
      SettingsSwitchRow(title: l10n.readerShowPageNumber, value: settings.showPageNumber, onChanged: (v) => update((s) => s.copyWith(showPageNumber: v))),
      SettingsSwitchRow(title: l10n.readerKeepScreenOn, value: settings.keepScreenOn, onChanged: (v) => update((s) => s.copyWith(keepScreenOn: v))),
      SettingsSwitchRow(
        title: l10n.readerLongTapActions,
        value: settings.longTapActions,
        onChanged: (v) => update((s) => s.copyWith(longTapActions: v)),
      ),
      SettingsStepperRow(
        title: l10n.readerPreloadPages(settings.preloadSize),
        value: settings.preloadSize,
        min: 2,
        max: 20,
        onChanged: (v) => update((s) => s.copyWith(preloadSize: v)),
      ),
    ]),
    if (sheet)
      SettingsGroup(
        header: l10n.readerDisplayHeader,
        footer: l10n.readerDisplayFooter,
        hasLeading: false,
        children: [
          SettingsPickerRow<ReaderSliderPlacement>(
            title: l10n.readerPageSlider,
            value: settings.sliderPlacement,
            options: [for (final p in ReaderSliderPlacement.values) (p, p.label(l10n))],
            onChanged: (p) => update((s) => s.copyWith(sliderPlacement: p)),
          ),
          SettingsSwitchRow(
            title: l10n.readerShowWebButton,
            value: settings.showWebButton,
            onChanged: (v) => update((s) => s.copyWith(showWebButton: v)),
          ),
          SettingsSwitchRow(
            title: l10n.readerShowTapZonesOnOpen,
            value: settings.showTapZonesOnOpen,
            onChanged: (v) => update((s) => s.copyWith(showTapZonesOnOpen: v)),
          ),
        ],
      ),
    SettingsGroup(header: l10n.readerPagedHeader, hasLeading: false, children: [
      SettingsPickerRow<int>(
        title: l10n.readerTapZones,
        value: settings.pagerNavigation,
        options: _tapZones(l10n),
        onChanged: (c) => update((s) => s.copyWith(pagerNavigation: c)),
      ),
      SettingsPickerRow<String>(
        title: l10n.readerInvertTapping,
        value: settings.invertTapping,
        options: _inverts(l10n),
        onChanged: (k) => update((s) => s.copyWith(invertTapping: k)),
      ),
    ]),
    SettingsGroup(header: l10n.readerLongStripHeader, hasLeading: false, children: [
      SettingsPickerRow<int>(
        title: l10n.readerTapZones,
        value: settings.webtoonNavigation,
        options: _tapZones(l10n),
        onChanged: (c) => update((s) => s.copyWith(webtoonNavigation: c)),
      ),
      // Android keeps the long strip's tap zone inversion apart from the paged reader's.
      if (Platform.isAndroid)
        SettingsPickerRow<String>(
          title: l10n.readerInvertTapping,
          value: ref.watch(readerAndroidOptionsProvider.select((o) => o.invertTappingWebtoon)),
          options: _inverts(l10n),
          onChanged: (k) => ref.read(readerAndroidOptionsProvider.notifier).update((o) => o.copyWith(invertTappingWebtoon: k)),
        ),
      SettingsStepperRow(
        title: l10n.readerSidePadding(settings.webtoonSidePadding),
        value: settings.webtoonSidePadding,
        min: 0,
        max: 25,
        step: 5,
        onChanged: (v) => update((s) => s.copyWith(webtoonSidePadding: v)),
      ),
    ]),
  ];
}

/// J2K's zoom, crop, filter and auto-scroll defaults (iOS `ReaderDisplaySettingsSections`), shared by the sheet and
/// Settings › Reader.
List<Widget> readerDisplaySettingsSections(BuildContext context, WidgetRef ref) {
  final settings = ref.watch(readerSettingsProvider);
  final notifier = ref.read(readerSettingsProvider.notifier);
  final update = notifier.update;
  final filters = settings.filters;
  void filter(ReaderFilterConfig next) => update((s) => s.copyWith(filters: next));
  final l10n = context.l10n;
  return [
    SettingsGroup(header: l10n.readerZoomHeader, hasLeading: false, children: [
      SettingsSwitchRow(title: l10n.readerDoubleTapToZoom, value: settings.doubleTapZoom, onChanged: (v) => update((s) => s.copyWith(doubleTapZoom: v))),
      SettingsPickerRow<DoubleTapSpeed>(
        title: l10n.readerDoubleTapSpeed,
        value: settings.doubleTapSpeed,
        enabled: settings.doubleTapZoom,
        options: [for (final d in DoubleTapSpeed.values) (d, d.label(l10n))],
        onChanged: (d) => update((s) => s.copyWith(doubleTapSpeed: d)),
      ),
    ]),
    SettingsGroup(header: l10n.readerPagedDisplayHeader, hasLeading: false, children: [
      SettingsPickerRow<PageScaleType>(
        title: l10n.readerScaleType,
        value: settings.scaleType,
        options: [for (final t in PageScaleType.values) (t, t.label(l10n))],
        onChanged: (t) => update((s) => s.copyWith(scaleType: t)),
      ),
      SettingsPickerRow<ZoomStart>(
        title: l10n.readerZoomStartPosition,
        value: settings.zoomStart,
        options: [for (final z in ZoomStart.values) (z, z.label(l10n))],
        onChanged: (z) => update((s) => s.copyWith(zoomStart: z)),
      ),
      SettingsSwitchRow(title: l10n.readerCropBorders, value: settings.cropBorders, onChanged: (v) => update((s) => s.copyWith(cropBorders: v))),
      SettingsSwitchRow(title: l10n.readerNavigateToPan, value: settings.navigateToPan, onChanged: (v) => update((s) => s.copyWith(navigateToPan: v))),
      SettingsPickerRow<PageLayout>(
        title: l10n.readerPageLayout,
        value: settings.pageLayout,
        options: [for (final l in PageLayout.values) (l, l.label(l10n))],
        onChanged: (l) => update((s) => s.copyWith(pageLayout: l)),
      ),
      if (settings.pageLayout != PageLayout.single) ...[
        SettingsSwitchRow(
          title: l10n.readerInvertDoublePages,
          value: settings.invertDoublePages,
          onChanged: (v) => update((s) => s.copyWith(invertDoublePages: v)),
        ),
        SettingsSwitchRow(
          title: l10n.readerShiftDoublePages,
          value: settings.shiftDoublePages,
          onChanged: (v) => update((s) => s.copyWith(shiftDoublePages: v)),
        ),
      ],
    ]),
    SettingsGroup(
      header: l10n.readerLongStripDisplayHeader,
      footer: l10n.readerLongStripDisplayFooter,
      hasLeading: false,
      children: [
        SettingsSwitchRow(
          title: l10n.readerCropBorders,
          value: settings.cropBordersWebtoon,
          onChanged: (v) => update((s) => s.copyWith(cropBordersWebtoon: v)),
        ),
        SettingsSwitchRow(
          title: l10n.readerEnhancePages,
          value: settings.enhancePages,
          onChanged: (v) => update((s) => s.copyWith(enhancePages: v)),
        ),
        SettingsPickerRow<int>(
          title: l10n.readerPageGap,
          value: settings.webtoonPageGap,
          options: [for (final g in StripWidth.gaps) (g, StripWidth.gapTitle(l10n, g))],
          onChanged: (g) => update((s) => s.copyWith(webtoonPageGap: g)),
        ),
      ],
    ),
    if (isPadDevice())
      SettingsGroup(
        header: 'iPad',
        footer: l10n.readerSidePanelFooter,
        hasLeading: false,
        children: [
          SettingsSwitchRow(
            title: l10n.readerSidePanel,
            value: settings.sidePanel,
            onChanged: (v) => update((s) => s.copyWith(sidePanel: v)),
          ),
        ],
      ),
    SettingsGroup(
      header: l10n.readerGeneralHeader,
      footer: l10n.readerGeneralSeriesFooter,
      hasLeading: false,
      children: [
        if (orientationLockSupported(context))
          SettingsPickerRow<ReaderOrientation>(
            title: l10n.readerRotation,
            value: settings.orientation,
            options: [
              for (final o in ReaderOrientation.values)
                if (o != ReaderOrientation.defaultOrientation) (o, o.label(l10n)),
            ],
            onChanged: (o) => update((s) => s.copyWith(orientation: o)),
          ),
        SettingsStepperRow(
          title: l10n.readerAutoScrollSpeed(AutoScrollSpeed.title(l10n, settings.autoScrollSpeed)),
          value: settings.autoScrollSpeed,
          min: AutoScrollSpeed.minLevel,
          max: AutoScrollSpeed.maxLevel,
          onChanged: (v) => update((s) => s.copyWith(autoScrollSpeed: v)),
        ),
        SettingsStepperRow(
          title: l10n.readerAutoTurnEvery(settings.autoPageInterval),
          value: settings.autoPageInterval,
          min: AutoScrollSpeed.minInterval,
          max: AutoScrollSpeed.maxInterval,
          onChanged: (v) => update((s) => s.copyWith(autoPageInterval: v)),
        ),
      ],
    ),
    SettingsGroup(header: l10n.readerFilterHeader, hasLeading: false, children: [
      SettingsSwitchRow(
        title: l10n.readerCustomBrightness,
        value: filters.customBrightness,
        onChanged: (v) => filter(filters.copyWith(customBrightness: v)),
      ),
      if (filters.customBrightness)
        SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          child: Row(spacing: 10, children: [
            Icon(CupertinoIcons.sun_min, size: 20, color: context.palette.onSurface),
            Expanded(
              child: FormSlider(
                value: filters.brightness.toDouble(),
                min: -75,
                max: 100,
                label: l10n.readerBrightness,
                onChanged: (v) => filter(filters.copyWith(brightness: v.round())),
              ),
            ),
            Icon(CupertinoIcons.sun_max, size: 22, color: context.palette.onSurface),
          ]),
        ),
      SettingsSwitchRow(title: l10n.readerColourFilter, value: filters.colorFilter, onChanged: (v) => filter(filters.copyWith(colorFilter: v))),
      if (filters.colorFilter) ...[
        FilterColourRow(value: filters.colorFilterValue, onChanged: (argb) => filter(filters.copyWith(colorFilterValue: argb))),
        SettingsPickerRow<ColorFilterMode>(
          title: l10n.readerBlendMode,
          value: filters.colorFilterMode,
          options: [for (final m in ColorFilterMode.values) (m, m.label(l10n))],
          onChanged: (m) => filter(filters.copyWith(colorFilterMode: m)),
        ),
      ],
      SettingsSwitchRow(title: l10n.readerGrayscale, value: filters.grayscale, onChanged: (v) => filter(filters.copyWith(grayscale: v))),
      SettingsSwitchRow(title: l10n.readerInvertedColours, value: filters.invertedColors, onChanged: (v) => filter(filters.copyWith(invertedColors: v))),
    ]),
  ];
}

/// A SwiftUI `Slider` in a light or dark `Form`: the accent up to a 37 by 24 point white capsule thumb, the rest
/// tertiary fill.
class FormSlider extends StatelessWidget {
  const FormSlider({super.key, required this.value, required this.min, required this.max, required this.onChanged, required this.label});
  final double value;
  final double min;
  final double max;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = context.palette.primary;
    final track = context.isDark ? const Color(0x3D767680) : const Color(0x1F767680);
    return Semantics(
      slider: true,
      label: label,
      value: value.round().toString(),
      child: LayoutBuilder(builder: (context, box) {
        const thumbW = 37.0;
        final travel = box.maxWidth - thumbW;
        final left = ((value - min) / (max - min)).clamp(0.0, 1.0) * travel;
        void set(double x) => onChanged((min + ((x - thumbW / 2) / travel).clamp(0.0, 1.0) * (max - min)).roundToDouble());
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => set(d.localPosition.dx),
          onTapUp: (d) => set(d.localPosition.dx),
          child: SizedBox(
            height: 28,
            child: Stack(alignment: Alignment.centerLeft, children: [
              Container(height: 6, decoration: BoxDecoration(color: track, borderRadius: BorderRadius.circular(3))),
              Container(width: left + thumbW / 2, height: 6, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3))),
              Positioned(
                left: left,
                child: Container(
                  width: thumbW,
                  height: 24,
                  decoration: const ShapeDecoration(
                    color: Color(0xFFFFFFFF),
                    shape: StadiumBorder(),
                    shadows: [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                ),
              ),
            ]),
          ),
        );
      }),
    );
  }
}

/// "Filter colour" with its colour well (SwiftUI `ColorPicker`): any colour and opacity.
class FilterColourRow extends StatelessWidget {
  const FilterColourRow({super.key, required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SettingsRow(
        title: context.l10n.readerFilterColour,
        chevron: false,
        trailing: FilterColourWell(value: value, onChanged: onChanged),
        onTap: () => showFilterColourPicker(context, value: value, onChanged: onChanged),
      );
}

// MARK: Interface

/// The Interface tab (iOS `ReaderInterfaceSettingsSections`).
List<Widget> readerInterfaceSections(BuildContext context, WidgetRef ref) {
  final settings = ref.watch(readerSettingsProvider);
  final update = ref.read(readerSettingsProvider.notifier).update;
  final l10n = context.l10n;
  SettingsPickerRow<ShortcutAction> shortcut(String title, ShortcutGesture gesture) => SettingsPickerRow<ShortcutAction>(
        title: title,
        value: settings.shortcut(gesture),
        options: [for (final a in ShortcutAction.pickerOrder) (a, a.label(l10n))],
        onChanged: (a) => update((s) => s.copyWith(shortcuts: {...s.shortcuts, gesture: a})),
      );
  return [
    _StyleSection(
      selected: settings.overlayStyle,
      onChanged: (style) => update((s) => s.copyWith(overlayStyle: style)),
    ),
    SettingsGroup(
      header: l10n.readerShowOnScreenHeader,
      footer: l10n.readerShowOnScreenFooter,
      hasLeading: false,
      children: [
        SettingsSwitchRow(title: l10n.readerPageSlider, value: settings.showPageSlider, onChanged: (v) => update((s) => s.copyWith(showPageSlider: v))),
        SettingsSwitchRow(
          title: l10n.readerChapterButtons,
          value: settings.showChapterButtons,
          onChanged: (v) => update((s) => s.copyWith(showChapterButtons: v)),
        ),
        SettingsSwitchRow(
          title: l10n.readerPageNumberWhileReading,
          value: settings.showPageNumber,
          onChanged: (v) => update((s) => s.copyWith(showPageNumber: v)),
        ),
      ],
    ),
    readerBarButtonsGroup(context, ref),
    SettingsGroup(
      header: l10n.readerMinimalStyleHeader,
      footer: l10n.readerMinimalStyleFooter,
      hasLeading: false,
      children: [
        SettingsPickerRow<MinimalSliderSide>(
          title: l10n.readerMinimalSliderPosition,
          value: settings.minimalSliderSide,
          options: [for (final v in MinimalSliderSide.values) (v, v.label(l10n))],
          onChanged: (v) => update((s) => s.copyWith(minimalSliderSide: v)),
        ),
        SettingsPickerRow<MinimalButtonsSide>(
          title: l10n.readerMinimalButtonsPosition,
          value: settings.minimalButtonsSide,
          options: [for (final v in MinimalButtonsSide.values) (v, v.label(l10n))],
          onChanged: (v) => update((s) => s.copyWith(minimalButtonsSide: v)),
        ),
        if (settings.minimalSliderSide != MinimalSliderSide.bottom)
          SettingsPickerRow<MinimalSliderPlacement>(
            title: l10n.readerMinimalSliderHeight,
            value: settings.minimalSliderPlacement,
            options: [for (final v in MinimalSliderPlacement.values) (v, v.label(l10n))],
            onChanged: (v) => update((s) => s.copyWith(minimalSliderPlacement: v)),
          ),
        SettingsValueRow(
          title: l10n.readerMinimalButtons,
          value: settings.minimalButtons.isEmpty
              ? l10n.readerMinimalButtonsNone
              : l10n.readerMinimalButtonsCount(settings.minimalButtons.length, MinimalButtonKind.maxCount),
          onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const MinimalButtonsPicker())),
        ),
      ],
    ),
    SettingsGroup(header: l10n.readerBehaviourHeader, hasLeading: false, children: [
      SettingsSwitchRow(
        title: l10n.readerHideControlsWhenScrolling,
        value: settings.hideControlsWhenScrolling,
        onChanged: (v) => update((s) => s.copyWith(hideControlsWhenScrolling: v)),
      ),
    ]),
    SettingsGroup(header: l10n.readerShortcutsHeader, hasLeading: false, children: [
      SettingsValueRow(title: l10n.readerShortcutsTap, value: l10n.readerShortcutsShow),
      shortcut(l10n.readerShortcutsLongPress, ShortcutGesture.longPress),
      shortcut(l10n.readerShortcutsDoubleTap, ShortcutGesture.doubleTap),
      shortcut(l10n.readerShortcutsSwipeRight, ShortcutGesture.swipeRight),
      shortcut(l10n.readerShortcutsSwipeLeft, ShortcutGesture.swipeLeft),
    ]),
  ];
}

/// The two style cards (iOS `StyleCard`s in a clear row).
class _StyleSection extends StatelessWidget {
  const _StyleSection({required this.selected, required this.onChanged});
  final ReaderOverlayStyle selected;
  final ValueChanged<ReaderOverlayStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final secondary = settingsSecondaryLabel(context);
    final base = CupertinoTheme.of(context).textTheme.textStyle;
    return Padding(
      padding: EdgeInsets.only(top: SettingsFirstSection.maybeOf(context) != null ? SettingsMetrics.firstHeaderGap : SettingsMetrics.headerGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, SettingsMetrics.headerToCard),
          child: SizedBox(
            height: SettingsMetrics.headerLine,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(context.l10n.readerStyleHeader, style: base.copyWith(fontSize: 17, fontWeight: FontWeight.w600, color: secondary, letterSpacing: -0.43)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
          child: Row(spacing: 10, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final style in ReaderOverlayStyle.values)
              Expanded(child: _StyleCard(style: style, selected: style == selected, onTap: () => onChanged(style))),
          ]),
        ),
      ]),
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({required this.style, required this.selected, required this.onTap});
  final ReaderOverlayStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final regular = style == ReaderOverlayStyle.regular;
    return Semantics(
      button: true,
      selected: selected,
      label: regular ? context.l10n.readerStyleRegular : context.l10n.readerStyleMinimal,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: ShapeDecoration(
            color: palette.surface,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: selected ? palette.primary : const Color(0x00000000), width: 2),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            Container(
              height: 130,
              decoration: BoxDecoration(color: const Color(0xFF2A3050), borderRadius: BorderRadius.circular(8)),
              child: CustomPaint(painter: _StylePreviewPainter(style), size: Size.infinite),
            ),
            Text(regular ? context.l10n.readerStyleRegular : context.l10n.readerStyleMinimal, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            Text(
              regular ? context.l10n.readerStyleRegularDetail : context.l10n.readerStyleMinimalDetail,
              style: IosType.caption.copyWith(color: settingsSecondaryLabel(context)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The tiny previews of iOS `StyleCard`: the same page under both, then the Regular bars or Minimal's pieces.
class _StylePreviewPainter extends CustomPainter {
  _StylePreviewPainter(this.style);
  final ReaderOverlayStyle style;

  static const _piece = Color(0x9E000000);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final card = Paint()..color = const Color(0x38FFFFFF);
    void panel(double w, double h, double deg, Offset at) {
      canvas.save();
      canvas.translate(c.dx + at.dx, c.dy + at.dy);
      canvas.rotate(deg * math.pi / 180);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), const Radius.circular(3)), card);
      canvas.restore();
    }

    panel(70, 28, -4, const Offset(-4, -30));
    panel(64, 32, 3, const Offset(8, 6));
    panel(70, 26, -2, const Offset(2, 40));
    final piece = Paint()..color = _piece;
    Paint white(double a) => Paint()..color = Color.fromRGBO(255, 255, 255, a);
    void dot(Offset at, double d) => canvas.drawCircle(at, d / 2, white(0.7));
    void capsule(Rect r, Paint p) => canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide / 2)), p);
    if (style == ReaderOverlayStyle.regular) {
      final top = Rect.fromLTWH(5, 5, size.width - 10, 22);
      canvas.drawRRect(RRect.fromRectAndRadius(top, const Radius.circular(7)), piece);
      dot(Offset(top.left + 10, top.center.dy), 10);
      capsule(Rect.fromLTWH(top.left + 19, top.center.dy - 4, 34, 3), white(0.8));
      capsule(Rect.fromLTWH(top.left + 19, top.center.dy + 1, 22, 2), white(0.45));
      for (var i = 0; i < 4; i++) {
        dot(Offset(top.right - 9 - i * 12, top.center.dy), 8);
      }
      final bottom = Rect.fromLTWH(5, size.height - 49, size.width - 10, 44);
      canvas.drawRRect(RRect.fromRectAndRadius(bottom, const Radius.circular(8)), piece);
      final row1 = bottom.top + 6 + 4.5;
      dot(Offset(bottom.left + 10.5, row1), 9);
      dot(Offset(bottom.right - 10.5, row1), 9);
      capsule(Rect.fromLTRB(bottom.left + 19, row1 - 1.5, bottom.right - 19, row1 + 1.5), white(0.35));
      capsule(Rect.fromLTWH(bottom.left + 19, row1 - 1.5, 26, 3), white(0.85));
      final row2 = row1 + 14;
      capsule(Rect.fromLTWH(bottom.left + 6, row2 - 4.5, 30, 9), white(0.7));
      for (var i = 0; i < 3; i++) {
        dot(Offset(bottom.right - 10.5 - i * 13, row2), 9);
      }
    } else {
      canvas.drawCircle(const Offset(11, 11), 6, piece);
      dot(const Offset(11, 11), 12);
      final bar = Rect.fromLTWH(21, 5, size.width - 26, 12);
      capsule(bar, piece);
      capsule(Rect.fromLTWH(bar.left + 6, bar.center.dy - 1.5, 36, 3), white(0.8));
      dot(Offset(bar.right - 9.5, bar.center.dy), 7);
      for (var i = 0; i < 2; i++) {
        final at = Offset(size.width - 11, 27 + i * 16.0);
        canvas.drawCircle(at, 6, piece);
        dot(at, 12);
      }
      final x = 11.0;
      var y = size.height - 5 - 20;
      capsule(Rect.fromLTWH(x - 6, y, 12, 20), piece);
      y -= 4 + 32;
      final slider = Rect.fromLTWH(x - 6, y, 12, 32);
      capsule(slider, piece);
      capsule(Rect.fromLTWH(x - 6, y, 12, 8), white(0.85));
      y -= 4 + 12;
      canvas.drawCircle(Offset(x, y + 6), 6, piece);
      final dash = Paint()
        ..color = const Color(0xCCFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawCircle(Offset(x, y + 6), 6, dash);
    }
  }

  @override
  bool shouldRepaint(_StylePreviewPainter old) => old.style != style;
}

IconData _barButtonIcon(ReaderBarButton b) => switch (b) {
      ReaderBarButton.readingMode => CupertinoIcons.arrow_left_square,
      ReaderBarButton.translate => CupertinoIcons.chat_bubble_text,
      ReaderBarButton.autoScroll => CupertinoIcons.play_fill,
      ReaderBarButton.quickSettings => CupertinoIcons.slider_horizontal_3,
    };

/// The Regular bottom bar's buttons (iOS `BarButtonsSection`): which show and their order, moved with the arrows;
/// Settings always stays last. The ones not shown follow, a tap adds one. A plain [SettingsGroup] like its
/// neighbours, so switching the sheet's tabs keeps the list's elements (and its scroll reset) as before.
SettingsGroup readerBarButtonsGroup(BuildContext context, WidgetRef ref) {
  {
    final palette = context.palette;
    final l10n = context.l10n;
    final chosen = ref.watch(readerSettingsProvider.select((s) => s.barButtons));
    final update = ref.read(readerSettingsProvider.notifier).update;
    void set(List<ReaderBarButton> list) => update((s) => s.copyWith(barButtons: list));
    void move(int index, int by) {
      final target = index + by;
      if (target < 0 || target >= chosen.length) return;
      final list = [...chosen];
      list.insert(target, list.removeAt(index));
      set(list);
    }

    Widget label(IconData icon, String title, Color color) => Row(spacing: 14, children: [
          Icon(icon, size: 20, color: color),
          Flexible(child: Text(title, style: IosType.body.copyWith(color: color))),
        ]);
    Widget arrow(IconData icon, String semantic, VoidCallback? onTap, {Color? color}) => Semantics(
          button: true,
          label: semantic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              width: 32,
              height: 44,
              child: Icon(icon, size: 18, color: onTap == null ? CupertinoColors.tertiaryLabel.resolveFrom(context) : (color ?? palette.primary)),
            ),
          ),
        );
    return SettingsGroup(
      header: l10n.readerBarButtonsHeader,
      footer: l10n.readerBarButtonsFooter,
      hasLeading: false,
      children: [
        for (final (i, b) in chosen.indexed)
          SettingsRowBody(
            minHeight: SettingsMetrics.rowHeight,
            padding: const EdgeInsets.only(left: SettingsMetrics.inset, right: 8),
            child: Row(children: [
              Expanded(child: label(_barButtonIcon(b), b.label(l10n), palette.primary)),
              arrow(CupertinoIcons.chevron_up, l10n.readerMoveUp, i == 0 ? null : () => move(i, -1)),
              arrow(CupertinoIcons.chevron_down, l10n.readerMoveDown, i == chosen.length - 1 ? null : () => move(i, 1)),
              arrow(CupertinoIcons.minus_circle_fill, l10n.commonRemove, () => set([...chosen]..removeAt(i)),
                  color: CupertinoColors.systemRed.resolveFrom(context)),
            ]),
          ),
        SettingsRowBody(
          minHeight: SettingsMetrics.rowHeight,
          child: label(CupertinoIcons.gear_solid, l10n.readerSettingsButton, settingsSecondaryLabel(context)),
        ),
        for (final b in ReaderBarButton.values)
          if (!chosen.contains(b))
            SettingsRowBody(
              minHeight: SettingsMetrics.rowHeight,
              onTap: () => set([...chosen, b]),
              child: Semantics(hint: l10n.readerMinimalButtonsAddHint, child: label(_barButtonIcon(b), b.label(l10n), palette.onSurface)),
            ),
      ],
    );
  }
}

/// Chooses the buttons under Minimal's gear: up to three, ordered with the arrows (iOS `MinimalButtonsPicker`).
class MinimalButtonsPicker extends ConsumerWidget {
  const MinimalButtonsPicker({super.key});

  static IconData iconOf(MinimalButtonKind b) => switch (b) {
        MinimalButtonKind.rotationLock => CupertinoIcons.lock_rotation,
        MinimalButtonKind.cropBorders => CupertinoIcons.crop,
        MinimalButtonKind.bookmarkChapter => CupertinoIcons.bookmark,
        MinimalButtonKind.bookmarkPage => CupertinoIcons.bookmark_fill,
        MinimalButtonKind.readingMode => CupertinoIcons.book,
        MinimalButtonKind.chapters => CupertinoIcons.list_bullet,
        MinimalButtonKind.sleepTimer => CupertinoIcons.moon_zzz,
        MinimalButtonKind.autoScroll => CupertinoIcons.play_fill,
        MinimalButtonKind.sharePage => CupertinoIcons.share,
        MinimalButtonKind.savePage => CupertinoIcons.arrow_down_to_line,
        MinimalButtonKind.stylisedScreenshot => CupertinoIcons.sparkles,
        MinimalButtonKind.longScreenshot => CupertinoIcons.rectangle_expand_vertical,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final settings = ref.watch(readerSettingsProvider);
    final update = ref.read(readerSettingsProvider.notifier).update;
    final chosen = settings.minimalButtons;
    final full = chosen.length >= MinimalButtonKind.maxCount;
    final l10n = context.l10n;
    void move(int index, int by) {
      final list = [...chosen];
      final target = index + by;
      if (target < 0 || target >= list.length) return;
      final item = list.removeAt(index);
      list.insert(target, item);
      update((s) => s.copyWith(minimalButtons: list));
    }

    Widget label(MinimalButtonKind b, Color color) => Row(spacing: 14, children: [
          Icon(iconOf(b), size: 20, color: color),
          Flexible(child: Text(b.label(l10n), style: IosType.body.copyWith(color: color))),
        ]);
    Widget arrow(IconData icon, String semantic, VoidCallback? onTap, {Color? color}) => Semantics(
          button: true,
          label: semantic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              width: 32,
              height: 44,
              child: Icon(icon, size: 18, color: onTap == null ? CupertinoColors.tertiaryLabel.resolveFrom(context) : (color ?? palette.primary)),
            ),
          ),
        );
    return ReaderSheetScaffold(
      title: l10n.readerMinimalButtons,
      leading: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.of(context).pop(),
        child: Icon(CupertinoIcons.chevron_back, color: palette.primary),
      ),
      child: ListView(
        controller: ReaderSheetScroll.of(context),
        padding: const EdgeInsets.only(bottom: 32).plusBottomInset(context),
        children: [
          SettingsFirstSection(
            child: SettingsGroup(
              header: l10n.readerMinimalButtonsShownHeader,
              footer: full
                  ? l10n.readerMinimalButtonsFullFooter(MinimalButtonKind.maxCount)
                  : l10n.readerMinimalButtonsFooter,
              hasLeading: false,
              children: [
                for (final (i, b) in chosen.indexed)
                  // Swipe to delete, as the list's `.onDelete`.
                  Dismissible(
                    key: ValueKey(('minimal-button', b)),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) => update((s) => s.copyWith(minimalButtons: [...chosen]..remove(b))),
                    background: ColoredBox(
                      color: CupertinoColors.systemRed.resolveFrom(context),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 20),
                          child: Text(l10n.commonDelete, style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 17)),
                        ),
                      ),
                    ),
                    child: SettingsRowBody(
                      minHeight: SettingsMetrics.rowHeight,
                      padding: const EdgeInsets.only(left: SettingsMetrics.inset, right: 8),
                      child: Row(children: [
                        Expanded(child: label(b, palette.primary)),
                        arrow(CupertinoIcons.chevron_up, l10n.readerMoveUp, i == 0 ? null : () => move(i, -1)),
                        arrow(CupertinoIcons.chevron_down, l10n.readerMoveDown, i == chosen.length - 1 ? null : () => move(i, 1)),
                        arrow(CupertinoIcons.minus_circle_fill, l10n.commonRemove, () => update((s) => s.copyWith(minimalButtons: [...chosen]..removeAt(i))),
                            color: CupertinoColors.systemRed.resolveFrom(context)),
                      ]),
                    ),
                  ),
                if (chosen.isEmpty) SettingsRow(title: l10n.readerMinimalButtonsEmpty, titleColor: settingsSecondaryLabel(context), chevron: false),
              ],
            ),
          ),
          SettingsGroup(header: l10n.readerMinimalButtonsAvailableHeader, hasLeading: false, children: [
            for (final b in MinimalButtonKind.values)
              if (!chosen.contains(b))
                SettingsRowBody(
                  minHeight: SettingsMetrics.rowHeight,
                  onTap: full ? null : () => update((s) => s.copyWith(minimalButtons: [...chosen, b])),
                  // iOS `.accessibilityHint("Adds this button")`, merged into the row's button.
                  child: Semantics(
                    hint: l10n.readerMinimalButtonsAddHint,
                    child: Opacity(opacity: full ? 0.4 : 1, child: label(b, palette.onSurface)),
                  ),
                ),
          ]),
        ],
      ),
    );
  }
}

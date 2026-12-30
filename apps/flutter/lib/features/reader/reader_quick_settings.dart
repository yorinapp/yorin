/// J2K's reader quick settings as iOS draws them (`ReaderQuickSettings.swift`, `ReaderQuickSettingsRows.swift`): a
/// compact panel on the reader's dark glass at the bottom, so the page stays visible. Brightness, then Reading
/// (for this series, the reading mode, scale, zoom start, crop, zoom and pan, panel by panel, page layout, rotation,
/// the sleep timer and auto-scroll) or Filter (grayscale, invert, the colour filter). Dragged down, it closes.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/differentiate_without_color.dart';
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../l10n/l10n.dart';
import 'auto_scroll.dart';
import 'reader_args.dart';
import 'reader_chrome.dart';
import 'reader_controller.dart';
import 'filter_colour_picker.dart';
import 'page_width.dart';
import 'reader_platform.dart';
import 'reader_settings.dart';
import 'reading_mode.dart';
import 'sleep_timer.dart';

const _white = Color(0xFFFFFFFF);

/// The panel's two tabs.
enum QuickSettingsTab { reading, filter }

class ReaderQuickSettings extends ConsumerStatefulWidget {
  const ReaderQuickSettings({
    super.key,
    required this.args,
    required this.autoScroll,
    required this.onAllSettings,
    required this.onClose,
    this.embedded = false,
  });

  final ReaderArgs args;
  final ReaderAutoScroll autoScroll;

  /// In the iPad side panel: no grab handle or close button, and no glass of its own (iOS `embedded`).
  final bool embedded;
  final VoidCallback onAllSettings;
  final VoidCallback onClose;

  @override
  ConsumerState<ReaderQuickSettings> createState() => _ReaderQuickSettingsState();
}

class _ReaderQuickSettingsState extends ConsumerState<ReaderQuickSettings> {
  var _tab = QuickSettingsTab.reading;
  double _drag = 0;

  ReaderNotifier get _reader => ref.read(readerProvider(widget.args).notifier);
  ReaderSettingsNotifier get _settings => ref.read(readerSettingsProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final reader = ref.watch(readerProvider(widget.args));
    final settings = ref.watch(readerSettingsProvider);
    final theme = CupertinoTheme.of(context);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _header(),
        _BrightnessRow(mangaId: reader.mangaId),
        ReaderSegmented<QuickSettingsTab>(
          value: _tab,
          options: [(QuickSettingsTab.reading, context.l10n.readerQuickTabReading), (QuickSettingsTab.filter, context.l10n.readerQuickTabFilter)],
          onChanged: (tab) => setState(() => _tab = tab),
        ),
        switch (_tab) {
          QuickSettingsTab.reading => _reading(reader, settings),
          QuickSettingsTab.filter => _FiltersTab(mangaId: reader.mangaId),
        },
      ],
    );
    if (widget.embedded) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(platformBrightness: Brightness.dark),
        child: CupertinoTheme(
          data: theme.copyWith(brightness: Brightness.dark),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16).copyWith(bottom: 16 + MediaQuery.paddingOf(context).bottom),
            child: DefaultTextStyle.merge(style: const TextStyle(color: _white), child: content),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, MediaQuery.paddingOf(context).bottom + 4),
      child: Transform.translate(
        offset: Offset(0, _drag.clamp(0, double.infinity)),
        child: GestureDetector(
          onVerticalDragUpdate: (d) => setState(() => _drag += d.delta.dy),
          onVerticalDragEnd: (d) {
            if (_drag > 80 || (d.primaryVelocity ?? 0) > 700) widget.onClose();
            setState(() => _drag = 0);
          },
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(platformBrightness: Brightness.dark),
            child: CupertinoTheme(
              data: theme.copyWith(brightness: Brightness.dark),
              child: ReaderBar(
                padding: const EdgeInsets.all(16),
                // iOS `ViewThatFits(in: .vertical)`: the panel scrolls only when it is taller than the safe area
                // leaves room for (its 16 point padding and the 4 points under it included).
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: _maxContentHeight(MediaQuery.of(context))),
                  child: SingleChildScrollView(physics: const ClampingScrollPhysics(), child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _maxContentHeight(MediaQueryData media) =>
      math.max(0, media.size.height - media.padding.top - media.padding.bottom - 4 - 32);

  Widget _header() => Padding(
        padding: const EdgeInsets.only(top: 0),
        child: Column(
          spacing: 8,
          children: [
            if (!widget.embedded)
              Transform.translate(
                offset: const Offset(0, -6),
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(color: _white.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(3)),
                ),
              ),
            Row(
              children: [
                Semantics(header: true, child: Text(context.l10n.readerQuickSettingsTitle, style: IosType.headline.copyWith(color: _white))),
                const Spacer(),
                GestureDetector(
                  onTap: widget.onAllSettings,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: ShapeDecoration(color: _white.withValues(alpha: 0.14), shape: const StadiumBorder()),
                    child: Text(context.l10n.readerQuickAllSettings, style: IosType.subheadline.medium.copyWith(color: _white)),
                  ),
                ),
                if (!widget.embedded) ...[
                  const SizedBox(width: 8),
                  SizedBox.square(
                    dimension: 34,
                    child: Center(
                      child: Transform.scale(
                        scale: 0.8,
                        child: ReaderControl(icon: CupertinoIcons.xmark, label: context.l10n.commonClose, onPressed: widget.onClose),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      );

  // Reading -----------------------------------------------------------------------------------------------------------

  Widget _reading(ReaderState reader, ReaderSettings settings) {
    final series = reader.series;
    final mode = reader.mode;
    final display = settings.displayFor(series, mode);
    final strip = mode.isWebtoon;
    final media = MediaQuery.sizeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        QuickSeriesToggle(
          on: series.isCustomized,
          ownNote: context.l10n.readerQuickSeriesReadingNote,
          onChanged: (on) => _rememberForSeries(on, reader, settings),
        ),
        _modeRow(reader),
        QuickChipRow(children: [
          if (!strip) ...[
            _menuChip(
              context.l10n.readerQuickScale,
              value: display.scaleType.label(context.l10n),
              icon: CupertinoIcons.arrow_up_left_arrow_down_right,
              entries: [
                for (final t in PageScaleType.values)
                  YorinMenuAction(label: t.label(context.l10n), onTap: () => _setScale(t, reader, settings)),
              ],
            ),
            _menuChip(
              context.l10n.readerQuickZoomStart,
              value: (series.zoomStart ?? settings.zoomStart).label(context.l10n),
              icon: CupertinoIcons.viewfinder,
              entries: [
                for (final z in ZoomStart.values)
                  YorinMenuAction(label: z.label(context.l10n), onTap: () => _setZoomStart(z, reader)),
              ],
            ),
          ],
          QuickToggleChip(
            title: context.l10n.readerCropBorders,
            icon: CupertinoIcons.crop,
            on: display.cropBorders,
            onTap: () => _setCrop(!display.cropBorders, reader),
          ),
          if (strip)
            QuickToggleChip(
              title: context.l10n.readerQuickEnhance,
              icon: CupertinoIcons.wand_stars,
              on: settings.enhancePages,
              onTap: () => _settings.update((s) => s.copyWith(enhancePages: !s.enhancePages)),
            ),
        ]),
        QuickChipRow(children: [
          QuickToggleChip(
            title: context.l10n.readerQuickDoubleTapZoom,
            icon: CupertinoIcons.zoom_in,
            on: settings.doubleTapZoom,
            onTap: () => _settings.update((s) => s.copyWith(doubleTapZoom: !s.doubleTapZoom)),
          ),
          if (!strip)
            QuickToggleChip(
              title: context.l10n.readerQuickTapToPan,
              icon: CupertinoIcons.hand_draw,
              on: settings.navigateToPan,
              onTap: () => _settings.update((s) => s.copyWith(navigateToPan: !s.navigateToPan)),
            ),
        ]),
        if (!strip)
          QuickToggleChip(
            title: context.l10n.readerPanelByPanel,
            icon: CupertinoIcons.square_grid_2x2,
            on: series.panelByPanel,
            onTap: () => _reader.setSeries(series.copyWith(panelByPanel: !series.panelByPanel)),
          ),
        if (!strip)
          QuickChipRow(children: [
            _menuChip(
              context.l10n.readerPageLayout,
              value: settings.pageLayout.label(context.l10n),
              icon: switch (settings.pageLayout) {
                PageLayout.single => CupertinoIcons.rectangle,
                PageLayout.dual => CupertinoIcons.book,
                PageLayout.automatic => CupertinoIcons.rectangle_on_rectangle,
              },
              entries: [
                for (final l in PageLayout.values)
                  YorinMenuAction(label: l.label(context.l10n), onTap: () => _settings.update((s) => s.copyWith(pageLayout: l))),
              ],
            ),
            if (settings.pageLayout != PageLayout.single) ...[
              QuickToggleChip(
                title: context.l10n.readerQuickInvert,
                icon: CupertinoIcons.arrow_right_arrow_left,
                on: settings.invertDoublePages,
                onTap: () => _settings.update((s) => s.copyWith(invertDoublePages: !s.invertDoublePages)),
              ),
              QuickToggleChip(
                title: context.l10n.readerQuickShift,
                icon: CupertinoIcons.arrow_right_to_line,
                on: settings.shiftDoublePages,
                onTap: () => _settings.update((s) => s.copyWith(shiftDoublePages: !s.shiftDoublePages)),
              ),
            ],
          ]),
        QuickChipRow(children: [
          if (orientationLockSupported(context)) _rotationChip(reader, settings),
          _sleepChip(),
        ]),
        if (PageWidth.isWide(width: media.width, height: media.height, pad: isPadDevice())) _pageWidthRow(settings),
        _autoScrollRow(reader, settings),
      ],
    );
  }

  /// Wide screens only: how much of the width the strip or each page takes, centred.
  Widget _pageWidthRow(ReaderSettings settings) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(l10n.readerPageWidth, style: IosType.caption.semibold.copyWith(color: _white.withValues(alpha: 0.65))),
        ReaderSegmented<int>(
          value: settings.pageWidth,
          options: [
            for (final p in PageWidth.choices) (p, p == PageWidth.full ? l10n.readerPageWidthFull : l10n.readerPercent(p)),
          ],
          onChanged: (p) => _settings.update((s) => s.copyWith(pageWidth: p)),
        ),
      ],
    );
  }

  Widget _modeRow(ReaderState reader) {
    final own = reader.series.readingMode;
    final palette = context.palette;
    final differentiate = ref.watch(differentiateWithoutColorProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          own == null ? context.l10n.readerQuickModeDefault : context.l10n.readerQuickModeSeries,
          style: IosType.caption.semibold.copyWith(color: _white.withValues(alpha: 0.65)),
        ),
        Row(
          spacing: 6,
          children: [
            for (final mode in ReadingMode.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: mode == reader.mode,
                  label: mode.label(context.l10n),
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => _reader.setSeries(reader.series.copyWith(readingMode: mode)),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 38),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: mode == reader.mode ? palette.primary.withValues(alpha: 0.35) : _white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        // iOS: the selected mode gets a 2 pt white outline with Differentiate Without Colour on.
                        border: mode == reader.mode && differentiate ? Border.all(color: _white, width: 2) : null,
                      ),
                      child: Builder(builder: (context) {
                        final symbol = readingModeSymbol(mode);
                        return ReaderSymbol(
                          icon: symbol.icon,
                          glyph: symbol.glyph,
                          color: mode == reader.mode ? _white : _white.withValues(alpha: 0.8),
                        );
                      }),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _menuChip(String title, {required String value, required IconData icon, required List<YorinMenuEntry> entries}) =>
      YorinMenuButton(
        semanticLabel: title,
        entries: () => [YorinMenuHeader(title), ...entries],
        child: QuickChipLabel(icon: icon, title: value),
      );

  Widget _rotationChip(ReaderState reader, ReaderSettings settings) {
    final own = reader.series.orientation;
    final shown = settings.orientationFor(reader.series);
    IconData iconOf(ReaderOrientation o) => switch (o) {
          ReaderOrientation.defaultOrientation || ReaderOrientation.free => CupertinoIcons.rotate_right,
          ReaderOrientation.portrait => CupertinoIcons.device_phone_portrait,
          ReaderOrientation.landscape => CupertinoIcons.device_phone_landscape,
          _ => CupertinoIcons.lock_rotation,
        };
    return YorinMenuButton(
      semanticLabel: context.l10n.readerRotation,
      entries: () => [
        YorinMenuHeader(context.l10n.readerRotation),
        YorinMenuAction(
          label: context.l10n.readerDefaultValue(settings.orientation.label(context.l10n)),
          selected: own == ReaderOrientation.defaultOrientation,
          onTap: () => _reader.setSeries(reader.series.copyWith(orientation: ReaderOrientation.defaultOrientation)),
        ),
        for (final o in ReaderOrientation.values)
          if (o != ReaderOrientation.defaultOrientation)
            YorinMenuAction(
              label: o.label(context.l10n),
              icon: iconOf(o),
              selected: own == o,
              onTap: () => _reader.setSeries(reader.series.copyWith(orientation: o)),
            ),
      ],
      child: QuickChipLabel(icon: iconOf(shown), title: shown.label(context.l10n), highlighted: own != ReaderOrientation.defaultOrientation),
    );
  }

  /// The sleep timer chip, its time left refreshed every 15 seconds (iOS `TimelineView(.periodic(by: 15))`).
  Widget _sleepChip() => StreamBuilder<void>(
        stream: Stream<void>.periodic(const Duration(seconds: 15)),
        builder: (context, _) => _sleepChipNow(),
      );

  Widget _sleepChipNow() {
    final timer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);
    return YorinMenuButton(
      semanticLabel: context.l10n.readerShortcutSleepTimer,
      entries: () => [
        YorinMenuHeader(context.l10n.readerShortcutSleepTimer),
        for (final minutes in [...SleepTimerState.choices, SleepTimerState.chapterEnd])
          YorinMenuAction(
            label: SleepTimerState.title(context.l10n, minutes),
            selected: minutes == timer.minutes,
            onTap: () => notifier.set(minutes),
          ),
      ],
      child: QuickChipLabel(
        icon: timer.isOn ? CupertinoIcons.moon_zzz_fill : CupertinoIcons.moon_zzz,
        title: timer.isOn ? timer.status(DateTime.now(), l10n: context.l10n) : context.l10n.readerShortcutSleepTimer,
        highlighted: timer.isOn,
      ),
    );
  }

  Widget _autoScrollRow(ReaderState reader, ReaderSettings settings) {
    final webtoon = reader.mode.isWebtoon;
    final mangaId = reader.mangaId;
    final number = IosType.caption.tabular.copyWith(color: _white.withValues(alpha: 0.75));
    return ListenableBuilder(
      listenable: widget.autoScroll,
      builder: (context, _) {
        final running = widget.autoScroll.isRunning;
        final level = settings.autoScrollSpeedFor(mangaId);
        final own = mangaId != null && settings.seriesAutoScrollSpeeds.containsKey(mangaId);
        return Row(
          spacing: 10,
          children: [
            QuickToggleChip(
              title: running
                  ? context.l10n.readerQuickPause
                  : (webtoon ? context.l10n.readerQuickAutoScroll : context.l10n.readerQuickAutoTurn),
              icon: running ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
              on: running,
              onTap: () {
                widget.autoScroll.toggle(webtoon: webtoon);
                if (widget.autoScroll.isRunning) widget.onClose();
              },
            ),
            if (webtoon) ...[
              Expanded(
                child: ReaderValueSlider(
                  value: level.toDouble(),
                  min: AutoScrollSpeed.minLevel.toDouble(),
                  max: AutoScrollSpeed.maxLevel.toDouble(),
                  step: 1,
                  label: context.l10n.readerQuickAutoScrollSpeed,
                  onChanged: (v) => _settings.setAutoScrollSpeed(v.round(), mangaId: mangaId, series: mangaId != null),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 24),
                child: Text('$level', textAlign: TextAlign.right, style: own ? number.copyWith(color: _white) : number),
              ),
              if (own)
                GestureDetector(
                  onTap: () => _settings.resetAutoScrollSpeed(mangaId),
                  child: Semantics(
                    button: true,
                    label: context.l10n.readerQuickAutoScrollSpeedReset,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: _white.withValues(alpha: 0.12), shape: BoxShape.circle),
                      child: const Icon(CupertinoIcons.arrow_counterclockwise, size: 15, color: _white),
                    ),
                  ),
                ),
            ] else ...[
              Expanded(
                child: ReaderValueSlider(
                  value: settings.autoPageInterval.toDouble(),
                  min: AutoScrollSpeed.minInterval.toDouble(),
                  max: AutoScrollSpeed.maxInterval.toDouble(),
                  step: 1,
                  label: context.l10n.readerQuickSecondsPerPage,
                  onChanged: (v) => _settings.update((s) => s.copyWith(autoPageInterval: AutoScrollSpeed.clampedInterval(v.round()))),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 30),
                child: Text(context.l10n.readerSecondsShort(settings.autoPageInterval), textAlign: TextAlign.right, style: number),
              ),
            ],
          ],
        );
      },
    );
  }

  // Changes -----------------------------------------------------------------------------------------------------------

  /// On: the series keeps what it shows now. Off: back to the defaults (rotation and panel by panel are kept).
  void _rememberForSeries(bool on, ReaderState reader, ReaderSettings settings) {
    final series = reader.series;
    _reader.setSeries(on
        ? SeriesReaderFlags(
            readingMode: reader.mode,
            scaleType: series.scaleType ?? settings.scaleType,
            zoomStart: series.zoomStart ?? settings.zoomStart,
            cropBorders: settings.displayFor(series, reader.mode).cropBorders,
            orientation: series.orientation,
            panelByPanel: series.panelByPanel,
          )
        : SeriesReaderFlags(orientation: series.orientation, panelByPanel: series.panelByPanel));
  }

  void _setScale(PageScaleType type, ReaderState reader, ReaderSettings settings) => reader.series.isCustomized
      ? _reader.setSeries(reader.series.copyWith(scaleType: type))
      : _settings.update((s) => s.copyWith(scaleType: type));

  void _setZoomStart(ZoomStart start, ReaderState reader) => reader.series.isCustomized
      ? _reader.setSeries(reader.series.copyWith(zoomStart: start))
      : _settings.update((s) => s.copyWith(zoomStart: start));

  void _setCrop(bool on, ReaderState reader) {
    if (reader.series.isCustomized) {
      _reader.setSeries(reader.series.copyWith(cropBorders: on));
    } else if (reader.mode.isWebtoon) {
      _settings.update((s) => s.copyWith(cropBordersWebtoon: on));
    } else {
      _settings.update((s) => s.copyWith(cropBorders: on));
    }
  }
}

// MARK: Rows

/// A quick settings chip (iOS `QuickChipLabel`): a 13 pt symbol and a caption on a capsule, the accent at 40% when
/// on.
class QuickChipLabel extends ConsumerWidget {
  const QuickChipLabel({super.key, required this.icon, required this.title, this.highlighted = false});
  final IconData icon;
  final String title;
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = highlighted ? _white : _white.withValues(alpha: 0.85);
    // A checkmark too, for when colour alone shouldn't carry the state.
    final check = highlighted && ref.watch(differentiateWithoutColorProvider);
    final accessibilitySize = MediaQuery.textScalerOf(context).scale(17) / 17 > 1.5;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: ShapeDecoration(
        color: highlighted ? context.palette.primary.withValues(alpha: 0.4) : _white.withValues(alpha: 0.12),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Icon(check ? CupertinoIcons.checkmark : icon, size: 13, color: color),
          // `adaptiveLineLimit(1)`: one line, truncated, except at the accessibility text sizes.
          Flexible(
            child: Text(
              title,
              maxLines: accessibilitySize ? null : 1,
              overflow: accessibilitySize ? null : TextOverflow.ellipsis,
              style: IosType.caption.medium.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of chips (iOS `HStack(spacing: 8)`): one line that never wraps; when the chips are wider than the panel
/// they share its width and their titles truncate.
class QuickChipRow extends StatelessWidget {
  const QuickChipRow({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
        spacing: 8,
        children: [for (final chip in children) Flexible(child: chip)],
      );
}

/// A chip that toggles a setting (iOS `QuickToggleChip`).
class QuickToggleChip extends StatelessWidget {
  const QuickToggleChip({super.key, required this.title, required this.icon, required this.on, required this.onTap});
  final String title;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        toggled: on,
        label: title,
        excludeSemantics: true,
        child: GestureDetector(onTap: onTap, child: QuickChipLabel(icon: icon, title: title, highlighted: on)),
      );
}

/// "For this series" over a group of settings (iOS `QuickSeriesToggle`).
class QuickSeriesToggle extends StatelessWidget {
  const QuickSeriesToggle({super.key, required this.on, required this.ownNote, required this.onChanged});
  final bool on;
  final String ownNote;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(context.l10n.readerSeriesHeader, style: IosType.subheadline.semibold.copyWith(color: _white)),
                Text(on ? ownNote : context.l10n.readerQuickUsingDefaults,
                    style: IosType.caption.copyWith(color: _white.withValues(alpha: 0.65))),
              ],
            ),
          ),
          CupertinoSwitch(
            value: on,
            onChanged: onChanged,
            activeTrackColor: context.palette.primary,
            // The dark scheme's systemFill, so the off track shows on the glass as SwiftUI's does.
            inactiveTrackColor: const Color.fromRGBO(120, 120, 128, 0.36),
          ),
        ],
      );
}

/// A SwiftUI `Slider` on the reader's glass: a 6 point track of white at 13%, the accent up to a 37 by 24 point
/// white capsule thumb.
class ReaderValueSlider extends StatelessWidget {
  const ReaderValueSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.label,
    this.step,
    this.accent,
  });

  /// The filled part's colour: the app's accent when null (the book reader uses the novels accent).
  final Color? accent;
  final double value;
  final double min;
  final double max;
  final double? step;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = this.accent ?? context.palette.primary;
    return Semantics(
      slider: true,
      label: label,
      value: value.round().toString(),
      child: LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth;
        final fraction = max > min ? ((value - min) / (max - min)).clamp(0.0, 1.0) : 0.0;
        final travel = width - ReaderPageSlider.thumbWidth;
        final left = fraction * travel;
        void set(double x) {
          var v = min + ((x - ReaderPageSlider.thumbWidth / 2) / travel).clamp(0.0, 1.0) * (max - min);
          if (step case final s?) v = (v / s).round() * s;
          if (v != value) onChanged(v);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => set(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => set(d.localPosition.dx),
          onTapUp: (d) => set(d.localPosition.dx),
          child: SizedBox(
            height: 28,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: ReaderPageSlider.trackHeight,
                  decoration: BoxDecoration(color: _white.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(3)),
                ),
                Container(
                  width: left + ReaderPageSlider.thumbWidth / 2,
                  height: ReaderPageSlider.trackHeight,
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)),
                ),
                Positioned(
                  left: left,
                  child: Container(
                    width: ReaderPageSlider.thumbWidth,
                    height: ReaderPageSlider.thumbHeight,
                    decoration: const ShapeDecoration(
                      color: _white,
                      shape: StadiumBorder(),
                      shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// J2K's custom brightness (iOS `QuickBrightnessRow`): below zero dims the pages, above sets the screen's.
class _BrightnessRow extends ConsumerWidget {
  const _BrightnessRow({required this.mangaId});
  final int? mangaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerSettingsProvider);
    final filters = settings.filtersFor(mangaId);
    final on = filters.customBrightness;
    void change(ReaderFilterConfig next) => _setFilters(ref, settings, mangaId, next);
    return Row(
      spacing: 10,
      children: [
        Semantics(
          button: true,
          toggled: on,
          label: context.l10n.readerCustomBrightness,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: () => change(filters.copyWith(customBrightness: !on)),
            child: SizedBox(
              width: 28,
              child: Icon(on ? CupertinoIcons.sun_max_fill : CupertinoIcons.sun_max, size: 21, color: on ? context.palette.primary : _white),
            ),
          ),
        ),
        Expanded(
          child: ReaderValueSlider(
            value: filters.brightness.toDouble(),
            min: -75,
            max: 100,
            step: 1,
            label: context.l10n.readerBrightness,
            onChanged: (v) => change(filters.copyWith(brightness: v.round(), customBrightness: true)),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 34),
          child: Text(
            on ? '${filters.brightness}' : context.l10n.readerQuickBrightnessAuto,
            textAlign: TextAlign.right,
            style: IosType.caption.tabular.copyWith(color: _white.withValues(alpha: 0.75)),
          ),
        ),
      ],
    );
  }
}

void _setFilters(WidgetRef ref, ReaderSettings settings, int? mangaId, ReaderFilterConfig next) {
  final notifier = ref.read(readerSettingsProvider.notifier);
  if (settings.hasOwnFilters(mangaId)) {
    notifier.setSeriesFilters(mangaId!, next);
  } else {
    notifier.update((s) => s.copyWith(filters: next));
  }
}

/// J2K's filter tab (iOS `QuickFiltersTab`): grayscale, inverted colours and the colour filter.
class _FiltersTab extends ConsumerWidget {
  const _FiltersTab({required this.mangaId});
  final int? mangaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerSettingsProvider);
    final filters = settings.filtersFor(mangaId);
    final notifier = ref.read(readerSettingsProvider.notifier);
    void change(ReaderFilterConfig next) => _setFilters(ref, settings, mangaId, next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        QuickSeriesToggle(
          on: settings.hasOwnFilters(mangaId),
          ownNote: context.l10n.readerQuickSeriesFiltersNote,
          onChanged: (on) {
            if (mangaId case final id?) notifier.setSeriesFilters(id, on ? settings.filters : null);
          },
        ),
        Row(spacing: 8, children: [
          QuickToggleChip(
            title: context.l10n.readerGrayscale,
            icon: CupertinoIcons.circle_lefthalf_fill,
            on: filters.grayscale,
            onTap: () => change(filters.copyWith(grayscale: !filters.grayscale)),
          ),
          QuickToggleChip(
            title: context.l10n.readerQuickInvert,
            icon: CupertinoIcons.circle_righthalf_fill,
            on: filters.invertedColors,
            onTap: () => change(filters.copyWith(invertedColors: !filters.invertedColors)),
          ),
        ]),
        Row(
          spacing: 10,
          children: [
            QuickToggleChip(
              title: context.l10n.readerColourFilter,
              icon: CupertinoIcons.color_filter,
              on: filters.colorFilter,
              onTap: () => change(filters.copyWith(colorFilter: !filters.colorFilter)),
            ),
            FilterColourWell(
              value: filters.colorFilterValue,
              onChanged: (argb) => change(filters.copyWith(colorFilter: true, colorFilterValue: argb)),
            ),
            const Spacer(),
            YorinMenuButton(
              semanticLabel: context.l10n.readerQuickBlend,
              alignEnd: true,
              entries: () => [
                for (final m in ColorFilterMode.values)
                  YorinMenuAction(
                    label: m.label(context.l10n),
                    selected: m == filters.colorFilterMode,
                    onTap: () => change(filters.copyWith(colorFilterMode: m)),
                  ),
              ],
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                Text(filters.colorFilterMode.label(context.l10n), style: IosType.body.copyWith(color: context.palette.primary)),
                Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: context.palette.primary),
              ]),
            ),
          ],
        ),
      ],
    );
  }
}

/// A `.segmented` Picker in the reader's dark scheme (iOS 26): a 32 pt capsule track of the dark tertiary fill with
/// a sliding grey capsule thumb and white 13 pt labels, as [SegmentedCapsule] draws it in dark mode.
class ReaderSegmented<T extends Object> extends StatelessWidget {
  const ReaderSegmented({super.key, required this.value, required this.options, required this.onChanged});

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final index = options.indexWhere((o) => o.$1 == value);
    final count = options.length;
    return Container(
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: const ShapeDecoration(color: Color.fromRGBO(118, 118, 128, 0.24), shape: StadiumBorder()),
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth / count;
          return Stack(children: [
            if (index >= 0)
              AnimatedPositioned(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                left: width * index,
                top: 0,
                bottom: 0,
                width: width,
                child: const DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Color.fromRGBO(255, 255, 255, 0.24),
                    shape: StadiumBorder(),
                    shadows: [BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))],
                  ),
                ),
              ),
            Row(children: [
              for (var i = 0; i < count; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(options[i].$1),
                      child: Center(
                        child: Text(
                          options[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: i == index ? FontWeight.w600 : FontWeight.w500,
                            letterSpacing: -0.15,
                            color: _white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]);
        },
      ),
    );
  }
}

/// The reader's settings (iOS `ReaderSettings`, `SeriesReaderFlags`): J2K's keys and encodings, so a value means the
/// same in a backup, in sync and on the other apps. Pure values here; [ReaderSettingsNotifier] stores them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import '../../l10n/l10n.dart';
import 'page_width.dart';
import 'reading_mode.dart';

/// J2K's page scale types (`pref_image_scale_type_key`).
enum PageScaleType {
  fitScreen(1),
  stretch(2),
  fitWidth(3),
  fitHeight(4),
  original(5),
  smartFit(6);

  const PageScaleType(this.code);
  final int code;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        fitScreen => l10n.readerScaleTypeFitScreen,
        stretch => l10n.readerScaleTypeStretch,
        fitWidth => l10n.readerScaleTypeFitWidth,
        fitHeight => l10n.readerScaleTypeFitHeight,
        original => l10n.readerScaleTypeOriginal,
        smartFit => l10n.readerScaleTypeSmartFit,
      };

  static PageScaleType? fromCode(int? code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// Where a page larger than the screen opens (`pref_zoom_start_key`).
enum ZoomStart {
  automatic(1),
  left(2),
  right(3),
  center(4);

  const ZoomStart(this.code);
  final int code;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        automatic => l10n.readerZoomStartAutomatic,
        left => l10n.readerZoomStartLeft,
        right => l10n.readerZoomStartRight,
        center => l10n.readerZoomStartCenter,
      };

  static ZoomStart? fromCode(int? code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }

  /// Automatic follows the reading direction, as J2K's `zoomTypeFromPreference`.
  ZoomStart resolved(ReadingMode mode) {
    if (this != automatic) return this;
    return switch (mode) {
      ReadingMode.leftToRight => left,
      ReadingMode.rightToLeft => right,
      _ => center,
    };
  }
}

/// Colour filter blend modes (`color_filter_mode`).
enum ColorFilterMode {
  normal(0),
  multiply(1),
  screen(2),
  overlay(3),
  lighten(4),
  darken(5);

  const ColorFilterMode(this.code);
  final int code;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        normal => l10n.readerColorFilterModeNormal,
        multiply => l10n.readerColorFilterModeMultiply,
        screen => l10n.readerColorFilterModeScreen,
        overlay => l10n.readerColorFilterModeOverlay,
        lighten => l10n.readerColorFilterModeLighten,
        darken => l10n.readerColorFilterModeDarken,
      };

  static ColorFilterMode fromCode(int? code) =>
      values.firstWhere((m) => m.code == code, orElse: () => ColorFilterMode.normal);
}

/// The double tap animation speed (`pref_double_tap_anim_speed`), in milliseconds.
enum DoubleTapSpeed {
  none(1),
  normal(500),
  fast(250);

  const DoubleTapSpeed(this.code);
  final int code;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        none => l10n.readerDoubleTapSpeedNone,
        normal => l10n.readerDoubleTapSpeedNormal,
        fast => l10n.readerDoubleTapSpeedFast,
      };

  Duration get duration => this == none ? Duration.zero : Duration(milliseconds: code);

  static DoubleTapSpeed fromCode(int? code) =>
      values.firstWhere((m) => m.code == code, orElse: () => DoubleTapSpeed.normal);
}

/// Single, double or automatic page layout of the paged viewers (`page_layout`).
enum PageLayout {
  single(0),
  dual(1),
  automatic(2);

  const PageLayout(this.code);
  final int code;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        single => l10n.readerPageLayoutSingle,
        dual => l10n.readerPageLayoutDual,
        automatic => l10n.readerPageLayoutAutomatic,
      };

  static PageLayout fromCode(int? code) => values.firstWhere((m) => m.code == code, orElse: () => PageLayout.single);

  /// Automatic: landscape, and wide enough for two pages (iOS `showsSpreads(in:)`).
  bool showsSpreads(double width, double height) => switch (this) {
        single => false,
        dual => true,
        automatic => width > height && width >= 500,
      };
}

/// Whether this is an iPad (UIKit's `.pad` idiom): iOS with a shortest side of at least 600 points.
bool isPadDevice() {
  if (!Platform.isIOS) return false;
  final views = ui.PlatformDispatcher.instance.views;
  if (views.isEmpty) return false;
  final view = views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return size.shortestSide >= 600;
}

/// J2K's rotation (`pref_rotation_type_key`); a series keeps its own in bits 3-5 of its viewer flags.
enum ReaderOrientation {
  defaultOrientation(0),
  free(1),
  portrait(2),
  landscape(3),
  lockedPortrait(4),
  lockedLandscape(5),
  lockedCurrent(6);

  const ReaderOrientation(this.code);
  final int code;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        defaultOrientation => l10n.readerOrientationDefaultOrientation,
        free => l10n.readerOrientationFree,
        portrait => l10n.readerOrientationPortrait,
        landscape => l10n.readerOrientationLandscape,
        lockedPortrait => l10n.readerOrientationLockedPortrait,
        lockedLandscape => l10n.readerOrientationLockedLandscape,
        lockedCurrent => l10n.readerOrientationLockedCurrent,
      };

  static const shift = 3;
  static const mask = 7 << shift;

  static ReaderOrientation fromCode(int? code) =>
      values.firstWhere((m) => m.code == code, orElse: () => ReaderOrientation.free);

  static ReaderOrientation fromFlag(int viewerFlags) {
    final code = (viewerFlags & mask) >> shift;
    return values.firstWhere((m) => m.code == code, orElse: () => ReaderOrientation.defaultOrientation);
  }

  int get flag => code << shift;
}

/// One manga's own reader settings, packed in its viewer flags (iOS `SeriesReaderFlags`): reading mode in bits
/// 0-2 and rotation in bits 3-5 as J2K; scale type, zoom start and crop in bits 16-23 and panel reading in bit 24,
/// which J2K masks away. Zero in any field means "use the default".
class SeriesReaderFlags {
  const SeriesReaderFlags({
    this.readingMode,
    this.orientation = ReaderOrientation.defaultOrientation,
    this.scaleType,
    this.zoomStart,
    this.cropBorders,
    this.panelByPanel = false,
  });

  static const scaleShift = 16;
  static const zoomShift = 19;
  static const cropShift = 22;
  static const scaleMask = 7 << scaleShift;
  static const zoomMask = 7 << zoomShift;
  static const cropMask = 3 << cropShift;
  static const panelMask = 1 << 24;
  static const ownedMask = ReadingMode.mask | ReaderOrientation.mask | scaleMask | zoomMask | cropMask | panelMask;

  final ReadingMode? readingMode;
  final ReaderOrientation orientation;
  final PageScaleType? scaleType;
  final ZoomStart? zoomStart;
  final bool? cropBorders;
  final bool panelByPanel;

  /// Reads the flags; J2K's -1 ("never set") reads as all defaults.
  factory SeriesReaderFlags.fromViewerFlags(int viewerFlags) {
    final flags = viewerFlags == -1 ? 0 : viewerFlags;
    return SeriesReaderFlags(
      readingMode: ReadingMode.fromViewerFlags(flags),
      orientation: ReaderOrientation.fromFlag(flags),
      scaleType: PageScaleType.fromCode((flags & scaleMask) >> scaleShift),
      zoomStart: ZoomStart.fromCode((flags & zoomMask) >> zoomShift),
      cropBorders: switch ((flags & cropMask) >> cropShift) {
        1 => false,
        2 => true,
        _ => null,
      },
      panelByPanel: flags & panelMask != 0,
    );
  }

  /// [viewerFlags] with these settings written in, every other bit kept.
  int applyTo(int viewerFlags) {
    var flags = (viewerFlags == -1 ? 0 : viewerFlags) & ~ownedMask;
    flags |= readingMode?.code ?? 0;
    flags |= orientation.flag;
    flags |= (scaleType?.code ?? 0) << scaleShift;
    flags |= (zoomStart?.code ?? 0) << zoomShift;
    flags |= (cropBorders == null ? 0 : (cropBorders! ? 2 : 1)) << cropShift;
    if (panelByPanel) flags |= panelMask;
    return flags;
  }

  SeriesReaderFlags copyWith({
    ReadingMode? readingMode,
    bool clearReadingMode = false,
    ReaderOrientation? orientation,
    PageScaleType? scaleType,
    bool clearScaleType = false,
    ZoomStart? zoomStart,
    bool clearZoomStart = false,
    bool? cropBorders,
    bool clearCropBorders = false,
    bool? panelByPanel,
  }) =>
      SeriesReaderFlags(
        readingMode: clearReadingMode ? null : readingMode ?? this.readingMode,
        orientation: orientation ?? this.orientation,
        scaleType: clearScaleType ? null : scaleType ?? this.scaleType,
        zoomStart: clearZoomStart ? null : zoomStart ?? this.zoomStart,
        cropBorders: clearCropBorders ? null : cropBorders ?? this.cropBorders,
        panelByPanel: panelByPanel ?? this.panelByPanel,
      );

  /// A reading mode, scale, zoom start or crop of its own (rotation and panel reading are set apart).
  bool get isCustomized =>
      readingMode != null || scaleType != null || zoomStart != null || cropBorders != null;
}

/// How a viewer shows a page: the defaults overridden by the series' own settings.
class ReaderDisplay {
  const ReaderDisplay({
    this.scaleType = PageScaleType.fitScreen,
    this.zoomStart = ZoomStart.automatic,
    this.cropBorders = false,
  });
  final PageScaleType scaleType;
  final ZoomStart zoomStart;
  final bool cropBorders;

  @override
  bool operator ==(Object other) =>
      other is ReaderDisplay &&
      other.scaleType == scaleType &&
      other.zoomStart == zoomStart &&
      other.cropBorders == cropBorders;
  @override
  int get hashCode => Object.hash(scaleType, zoomStart, cropBorders);
}

/// The iPad reader's side panel sizes (iOS `ReaderPanelLayout`): dragged between 260 and 420 points, leaving the
/// pages at least 55% of the width; too narrow a window (Split View, Slide Over) has no panel.
abstract final class ReaderPanelLayout {
  static const minWidth = 260.0;
  static const maxWidth = 420.0;
  static const defaultWidth = 320.0;

  /// The pages keep at least this share of the reader's width.
  static const minPagesFraction = 0.55;

  /// The widest the panel may be in a reader [total] points wide.
  static double widest(double total) => math.min(maxWidth, (total * (1 - minPagesFraction)).floorToDouble());

  /// Whether a panel fits beside the pages at all.
  static bool fits(double total) => widest(total) >= minWidth;

  /// [proposed] kept within the limits for a reader [total] points wide.
  static double clampedWidth(double proposed, double total) =>
      math.min(math.max(proposed.roundToDouble(), minWidth), math.max(widest(total), minWidth));

  /// Whether the panel shows: the setting is on, on an iPad, open, and there is room.
  static bool shows({required bool enabled, required bool pad, required bool open, required double total}) =>
      enabled && pad && open && fits(total);

  /// Whether the panel's toggle button is offered.
  static bool available({required bool enabled, required bool pad, required double total}) => enabled && pad && fits(total);
}

/// The long strip's gap and side padding choices (iOS `StripWidth`).
abstract final class StripWidth {
  static const gaps = [0, 2, 4, 8, 16, 24];

  static int clampedGap(int gap) => gap.clamp(0, gaps.last);
  static String gapTitle(L10n l10n, int gap) => gap == 0 ? l10n.readerStripGapNone : l10n.readerStripGapPoints(gap);
}

/// Auto-scroll speed levels and the paged auto turn interval (iOS `AutoScrollSpeed`).
abstract final class AutoScrollSpeed {
  static const minLevel = 1;
  static const maxLevel = 10;
  static const defaultLevel = 4;
  static const minInterval = 2;
  static const maxInterval = 30;
  static const defaultInterval = 8;
  static const slowest = 20.0;
  static const factor = 1.35;

  static int clampedLevel(int level) => level.clamp(minLevel, maxLevel);
  static int clampedInterval(int seconds) => seconds.clamp(minInterval, maxInterval);

  static double pointsPerSecond(int level) {
    var speed = slowest;
    for (var i = 1; i < clampedLevel(level); i++) {
      speed *= factor;
    }
    return speed;
  }

  static String title(L10n l10n, int level) => l10n.readerAutoScrollSpeedValue(pointsPerSecond(level).round());
}

/// The reader's filter settings of one series or the global default (iOS `ReaderFilterConfig`).
class ReaderFilterConfig {
  const ReaderFilterConfig({
    this.customBrightness = false,
    this.brightness = 0,
    this.colorFilter = false,
    this.colorFilterValue = 0,
    this.colorFilterMode = ColorFilterMode.normal,
    this.grayscale = false,
    this.invertedColors = false,
  });

  final bool customBrightness;

  /// J2K's range: -75..-1 dims the pages with a black layer, 1..100 sets the screen's brightness.
  final int brightness;
  final bool colorFilter;

  /// ARGB, as J2K stores it.
  final int colorFilterValue;
  final ColorFilterMode colorFilterMode;
  final bool grayscale;
  final bool invertedColors;

  /// The black layer's opacity for a negative brightness (iOS `ReaderSettings.dimming`).
  double get dimming => customBrightness && brightness < 0 ? (-brightness * 2.56).clamp(0, 255) / 255 : 0;

  /// The screen brightness (0..1) a positive custom brightness sets; null leaves the system's.
  double? get screenBrightness =>
      customBrightness && brightness != 0 ? (brightness > 0 ? brightness / 100 : 0.01) : null;

  bool get changesPages => grayscale || invertedColors || colorFilter;

  ReaderFilterConfig copyWith({
    bool? customBrightness,
    int? brightness,
    bool? colorFilter,
    int? colorFilterValue,
    ColorFilterMode? colorFilterMode,
    bool? grayscale,
    bool? invertedColors,
  }) =>
      ReaderFilterConfig(
        customBrightness: customBrightness ?? this.customBrightness,
        brightness: brightness ?? this.brightness,
        colorFilter: colorFilter ?? this.colorFilter,
        colorFilterValue: colorFilterValue ?? this.colorFilterValue,
        colorFilterMode: colorFilterMode ?? this.colorFilterMode,
        grayscale: grayscale ?? this.grayscale,
        invertedColors: invertedColors ?? this.invertedColors,
      );

  Map<String, Object?> toJson() => {
        'customBrightness': customBrightness,
        'brightness': brightness,
        'colorFilter': colorFilter,
        'colorFilterValue': colorFilterValue,
        'colorFilterMode': colorFilterMode.code,
        'grayscale': grayscale,
        'invertedColors': invertedColors,
      };

  factory ReaderFilterConfig.fromJson(Map<String, Object?> json) => ReaderFilterConfig(
        customBrightness: json['customBrightness'] as bool? ?? false,
        brightness: (json['brightness'] as num?)?.toInt() ?? 0,
        colorFilter: json['colorFilter'] as bool? ?? false,
        colorFilterValue: (json['colorFilterValue'] as num?)?.toInt() ?? 0,
        colorFilterMode: ColorFilterMode.fromCode((json['colorFilterMode'] as num?)?.toInt()),
        grayscale: json['grayscale'] as bool? ?? false,
        invertedColors: json['invertedColors'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is ReaderFilterConfig &&
      other.customBrightness == customBrightness &&
      other.brightness == brightness &&
      other.colorFilter == colorFilter &&
      other.colorFilterValue == colorFilterValue &&
      other.colorFilterMode == colorFilterMode &&
      other.grayscale == grayscale &&
      other.invertedColors == invertedColors;
  @override
  int get hashCode => Object.hash(
      customBrightness, brightness, colorFilter, colorFilterValue, colorFilterMode, grayscale, invertedColors);
}

/// The reader's own keys (J2K's names), beside the shared ones in [SettingKeys]. Only [synced] travels in backups
/// and sync, as iOS `SyncedSettings` lists them.
abstract final class ReaderKeys {
  /// The reader keys iOS `SyncedSettings.kinds` carries.
  static const synced = <SettingKey<Object>>[
    longTapActions, cropBorders, cropBordersWebtoon, navigateToPan, doubleTapZoom, invertDoublePages,
    shiftDoublePages, sidePanel, enhancePages, scaleType, zoomStart, doubleTapSpeed, webtoonPageGap, webtoonWideSidePadding, pageWidth,
  ];

  static const scaleType = IntKey('pref_image_scale_type_key', SettingKind.int, 1);
  static const zoomStart = IntKey('pref_zoom_start_key', SettingKind.int, 1);
  static const cropBorders = BoolKey('crop_borders', SettingKind.bool, false);
  static const cropBordersWebtoon = BoolKey('crop_borders_webtoon', SettingKind.bool, false);
  static const navigateToPan = BoolKey('navigate_pan', SettingKind.bool, true);
  static const doubleTapZoom = BoolKey('reader_double_tap_zoom', SettingKind.bool, true);
  static const doubleTapSpeed = IntKey('pref_double_tap_anim_speed', SettingKind.int, 500);
  static const pageLayout = IntKey('page_layout', SettingKind.int, 0);
  static const invertDoublePages = BoolKey('invert_double_pages', SettingKind.bool, false);
  static const shiftDoublePages = BoolKey('shift_double_pages', SettingKind.bool, false);
  static const customBrightness = BoolKey('pref_custom_brightness_key', SettingKind.bool, false);
  static const brightness = IntKey('custom_brightness_value', SettingKind.int, 0);
  static const colorFilter = BoolKey('pref_color_filter_key', SettingKind.bool, false);
  static const colorFilterValue = IntKey('color_filter_value', SettingKind.int, 0);
  static const colorFilterMode = IntKey('color_filter_mode', SettingKind.int, 0);
  static const grayscale = BoolKey('pref_grayscale', SettingKind.bool, false);
  static const invertedColors = BoolKey('pref_inverted_colors', SettingKind.bool, false);
  static const orientation = IntKey('pref_rotation_type_key', SettingKind.int, 1);
  static const autoScrollSpeed = IntKey('reader_auto_scroll_speed', SettingKind.int, AutoScrollSpeed.defaultLevel);
  static const autoPageInterval = IntKey('reader_auto_page_interval', SettingKind.int, AutoScrollSpeed.defaultInterval);
  static const webtoonPageGap = IntKey('reader_webtoon_page_gap', SettingKind.int, 0);
  static const webtoonWideSidePadding = IntKey('reader_webtoon_wide_side_padding', SettingKind.int, -1);
  /// Page width on wide screens, percent of the screen (see [PageWidth]); replaces the wide side padding, which is
  /// read once to migrate.
  static const pageWidth = IntKey('reader_page_width', SettingKind.int, PageWidth.full);
  static const enhancePages = BoolKey('reader_enhance_pages', SettingKind.bool, false);

  /// iPad: the reader can keep its controls and chapter list in a panel beside the pages (synced); whether it is
  /// open and its width in points, as last dragged, are this device's own.
  static const sidePanel = BoolKey('reader_side_panel', SettingKind.bool, false);
  static const sidePanelOpen = BoolKey('reader_side_panel_open', SettingKind.bool, true, synced: false);
  static const sidePanelWidth = DoubleKey('reader_side_panel_width', SettingKind.double, ReaderPanelLayout.defaultWidth, synced: false);
  static const showPageSlider = BoolKey('reader_show_page_slider', SettingKind.bool, true);
  static const showChapterButtons = BoolKey('reader_show_chapter_buttons', SettingKind.bool, true);
  static const hideControlsWhenScrolling = BoolKey('reader_hide_controls_when_scrolling', SettingKind.bool, true);
  /// iOS `ReaderCapture.longTapKey` (J2K's long tap dialog), synced.
  static const longTapActions = BoolKey('reader_long_tap', SettingKind.bool, true);

  /// iOS `ReaderOverlayStyle`: `regular` (the bars) or `minimal` (small glass controls at the edges).
  static const overlayStyle = StringKey('reader_overlay_style', SettingKind.string, 'regular');
  static const minimalSliderSide = StringKey('reader_minimal_slider_side', SettingKind.string, 'left');
  static const minimalSliderPlacement = StringKey('reader_minimal_slider_placement', SettingKind.string, 'low');

  /// Empty until the reader picks a side; the buttons then sit opposite the slider.
  static const minimalButtonsSide = StringKey('reader_minimal_buttons_side', SettingKind.string, '');
  static const minimalButtons = StringsKey('reader_minimal_buttons', SettingKind.strings, ['rotationLock']);

  /// The Regular bottom bar's buttons in order (iOS `reader_bar_buttons`); Settings always stays last. Translate
  /// also shows under Minimal's gear only while it is in this list. This device's own, not synced.
  static const barButtons = StringsKey('reader_bar_buttons', SettingKind.strings, ['readingMode', 'translate', 'autoScroll', 'quickSettings'], synced: false);

  /// Whether the one-time "translate pages here" tip was dismissed (iOS `reader_bar_tip_seen`).
  static const barTipSeen = BoolKey('reader_bar_tip_seen', SettingKind.bool, false, synced: false);

  /// The old "Show on screen" toggles, read once to make the Minimal buttons of a reader who never chose any.
  static const showRotationLock = BoolKey('reader_show_rotation_lock', SettingKind.bool, true, synced: false);
  static const showCropButton = BoolKey('reader_show_crop_button', SettingKind.bool, false, synced: false);

  /// `gesture=action` pairs of the Minimal shortcuts button (iOS keeps a dictionary under the same name).
  static const shortcuts = StringsKey('reader_shortcuts', SettingKind.strings, [], synced: false);

  /// JSON `{mangaId: config}` of series with filters of their own.
  static const seriesFilters = StringKey('reader_series_filters', SettingKind.string, '', synced: false);

  /// JSON `{mangaId: level}` of series with an auto-scroll speed of their own.
  static const seriesAutoScrollSpeeds = StringKey('reader_series_auto_scroll_speeds', SettingKind.string, '', synced: false);
}

/// The reader's settings as one value.
class ReaderSettings {
  const ReaderSettings({
    this.defaultReadingMode = 2,
    this.scaleType = PageScaleType.fitScreen,
    this.zoomStart = ZoomStart.automatic,
    this.cropBorders = false,
    this.cropBordersWebtoon = false,
    this.navigateToPan = true,
    this.doubleTapZoom = true,
    this.doubleTapSpeed = DoubleTapSpeed.normal,
    this.pageLayout = PageLayout.single,
    this.invertDoublePages = false,
    this.shiftDoublePages = false,
    this.filters = const ReaderFilterConfig(),
    this.seriesFilters = const {},
    this.orientation = ReaderOrientation.free,
    this.autoScrollSpeed = AutoScrollSpeed.defaultLevel,
    this.seriesAutoScrollSpeeds = const {},
    this.autoPageInterval = AutoScrollSpeed.defaultInterval,
    this.webtoonPageGap = 0,
    this.webtoonSidePadding = 0,
    this.pageWidth = PageWidth.full,
    this.enhancePages = false,
    this.sidePanel = false,
    this.sidePanelOpen = true,
    this.sidePanelWidth = ReaderPanelLayout.defaultWidth,
    this.showPageSlider = true,
    this.showChapterButtons = true,
    this.showPageNumber = true,
    this.keepScreenOn = true,
    this.preloadSize = 6,
    this.hideControlsWhenScrolling = true,
    this.longTapActions = true,
    this.pagerNavigation = 0,
    this.webtoonNavigation = 0,
    this.invertTapping = 'NONE',
    this.background = 2,
    this.sliderPlacement = ReaderSliderPlacement.bottom,
    this.showWebButton = false,
    this.showTapZonesOnOpen = false,
    this.overlayNewUser = true,
    this.overlayNewUserWebtoon = true,
    this.overlayStyle = ReaderOverlayStyle.regular,
    this.minimalSliderSide = MinimalSliderSide.left,
    this.minimalSliderPlacement = MinimalSliderPlacement.low,
    this.minimalButtonsSideChoice,
    this.minimalButtons = const [MinimalButtonKind.rotationLock],
    this.barButtons = ReaderBarButton.standard,
    this.barTipSeen = false,
    this.shortcuts = const {},
  });

  final int defaultReadingMode;
  final PageScaleType scaleType;
  final ZoomStart zoomStart;
  final bool cropBorders;
  final bool cropBordersWebtoon;
  final bool navigateToPan;
  final bool doubleTapZoom;
  final DoubleTapSpeed doubleTapSpeed;
  final PageLayout pageLayout;
  final bool invertDoublePages;
  final bool shiftDoublePages;

  /// The global filters; a series in [seriesFilters] has its own.
  final ReaderFilterConfig filters;
  final Map<int, ReaderFilterConfig> seriesFilters;
  final ReaderOrientation orientation;
  final int autoScrollSpeed;
  final Map<int, int> seriesAutoScrollSpeeds;
  final int autoPageInterval;
  final int webtoonPageGap;
  final int webtoonSidePadding;
  final int pageWidth;
  final bool enhancePages;

  /// iPad side panel: on, open, and its width in points.
  final bool sidePanel;
  final bool sidePanelOpen;
  final double sidePanelWidth;
  final bool showPageSlider;
  final bool showChapterButtons;
  final bool showPageNumber;
  final bool keepScreenOn;
  final int preloadSize;
  final bool hideControlsWhenScrolling;

  /// A long press on a page offers its actions (bookmark, share).
  final bool longTapActions;

  /// J2K's `TappingInvertMode` name and navigation mode codes: 0 default, 1 L shaped, 2 kindlish, 3 edge, 4 right
  /// and left, 5 disabled.
  final int pagerNavigation;
  final int webtoonNavigation;
  final String invertTapping;

  /// J2K's reader background: 0 white, 1 black, 2 smart by page, 3 gray.
  final int background;

  /// Where the Regular menu's page slider sits (`reader_slider_placement`).
  final ReaderSliderPlacement sliderPlacement;

  /// The globe button that opens the chapter's web page (`reader_show_web_button`).
  final bool showWebButton;
  final bool showTapZonesOnOpen;

  /// J2K shows the tap zones once to a new reader, per viewer kind.
  final bool overlayNewUser;
  final bool overlayNewUserWebtoon;
  final ReaderOverlayStyle overlayStyle;
  final MinimalSliderSide minimalSliderSide;
  final MinimalSliderPlacement minimalSliderPlacement;

  /// The stored side, null until the reader picks one.
  final MinimalButtonsSide? minimalButtonsSideChoice;
  final List<MinimalButtonKind> minimalButtons;

  /// The Regular bottom bar's chosen buttons, in order (Settings always follows).
  final List<ReaderBarButton> barButtons;

  /// The one-time Translate tip was dismissed.
  final bool barTipSeen;

  /// The action of each shortcuts button gesture; missing ones use their defaults.
  final Map<ShortcutGesture, ShortcutAction> shortcuts;

  MinimalButtonsSide get minimalButtonsSide =>
      minimalButtonsSideChoice ?? (minimalSliderSide == MinimalSliderSide.right ? MinimalButtonsSide.left : MinimalButtonsSide.right);

  ShortcutAction shortcut(ShortcutGesture gesture) => shortcuts[gesture] ?? gesture.defaultAction;

  ReaderFilterConfig filtersFor(int? mangaId) => (mangaId == null ? null : seriesFilters[mangaId]) ?? filters;
  bool hasOwnFilters(int? mangaId) => mangaId != null && seriesFilters.containsKey(mangaId);
  int autoScrollSpeedFor(int? mangaId) => (mangaId == null ? null : seriesAutoScrollSpeeds[mangaId]) ?? autoScrollSpeed;

  ReaderDisplay displayFor(SeriesReaderFlags series, ReadingMode mode) => ReaderDisplay(
        scaleType: series.scaleType ?? scaleType,
        zoomStart: (series.zoomStart ?? zoomStart).resolved(mode),
        cropBorders: series.cropBorders ?? (mode.isWebtoon ? cropBordersWebtoon : cropBorders),
      );

  ReaderOrientation orientationFor(SeriesReaderFlags series) =>
      series.orientation == ReaderOrientation.defaultOrientation ? orientation : series.orientation;

  /// The gap between strip pages for [mode].
  double stripGap(ReadingMode mode) => mode == ReadingMode.continuousVertical
      ? ReadingMode.continuousGap
      : webtoonPageGap.toDouble();

  ReaderSettings copyWith({
    int? defaultReadingMode,
    PageScaleType? scaleType,
    ZoomStart? zoomStart,
    bool? cropBorders,
    bool? cropBordersWebtoon,
    bool? navigateToPan,
    bool? doubleTapZoom,
    DoubleTapSpeed? doubleTapSpeed,
    PageLayout? pageLayout,
    bool? invertDoublePages,
    bool? shiftDoublePages,
    ReaderFilterConfig? filters,
    Map<int, ReaderFilterConfig>? seriesFilters,
    ReaderOrientation? orientation,
    int? autoScrollSpeed,
    Map<int, int>? seriesAutoScrollSpeeds,
    int? autoPageInterval,
    int? webtoonPageGap,
    int? webtoonSidePadding,
    int? pageWidth,
    bool? enhancePages,
    bool? sidePanel,
    bool? sidePanelOpen,
    double? sidePanelWidth,
    bool? showPageSlider,
    bool? showChapterButtons,
    bool? showPageNumber,
    bool? keepScreenOn,
    int? preloadSize,
    bool? hideControlsWhenScrolling,
    bool? longTapActions,
    int? pagerNavigation,
    int? webtoonNavigation,
    String? invertTapping,
    int? background,
    ReaderSliderPlacement? sliderPlacement,
    bool? showWebButton,
    bool? showTapZonesOnOpen,
    bool? overlayNewUser,
    bool? overlayNewUserWebtoon,
    ReaderOverlayStyle? overlayStyle,
    MinimalSliderSide? minimalSliderSide,
    MinimalSliderPlacement? minimalSliderPlacement,
    MinimalButtonsSide? minimalButtonsSide,
    List<MinimalButtonKind>? minimalButtons,
    List<ReaderBarButton>? barButtons,
    bool? barTipSeen,
    Map<ShortcutGesture, ShortcutAction>? shortcuts,
  }) =>
      ReaderSettings(
        defaultReadingMode: defaultReadingMode ?? this.defaultReadingMode,
        scaleType: scaleType ?? this.scaleType,
        zoomStart: zoomStart ?? this.zoomStart,
        cropBorders: cropBorders ?? this.cropBorders,
        cropBordersWebtoon: cropBordersWebtoon ?? this.cropBordersWebtoon,
        navigateToPan: navigateToPan ?? this.navigateToPan,
        doubleTapZoom: doubleTapZoom ?? this.doubleTapZoom,
        doubleTapSpeed: doubleTapSpeed ?? this.doubleTapSpeed,
        pageLayout: pageLayout ?? this.pageLayout,
        invertDoublePages: invertDoublePages ?? this.invertDoublePages,
        shiftDoublePages: shiftDoublePages ?? this.shiftDoublePages,
        filters: filters ?? this.filters,
        seriesFilters: seriesFilters ?? this.seriesFilters,
        orientation: orientation ?? this.orientation,
        autoScrollSpeed: autoScrollSpeed ?? this.autoScrollSpeed,
        seriesAutoScrollSpeeds: seriesAutoScrollSpeeds ?? this.seriesAutoScrollSpeeds,
        autoPageInterval: autoPageInterval ?? this.autoPageInterval,
        webtoonPageGap: webtoonPageGap ?? this.webtoonPageGap,
        webtoonSidePadding: webtoonSidePadding ?? this.webtoonSidePadding,
        pageWidth: pageWidth ?? this.pageWidth,
        enhancePages: enhancePages ?? this.enhancePages,
        sidePanel: sidePanel ?? this.sidePanel,
        sidePanelOpen: sidePanelOpen ?? this.sidePanelOpen,
        sidePanelWidth: sidePanelWidth ?? this.sidePanelWidth,
        showPageSlider: showPageSlider ?? this.showPageSlider,
        showChapterButtons: showChapterButtons ?? this.showChapterButtons,
        showPageNumber: showPageNumber ?? this.showPageNumber,
        keepScreenOn: keepScreenOn ?? this.keepScreenOn,
        preloadSize: preloadSize ?? this.preloadSize,
        hideControlsWhenScrolling: hideControlsWhenScrolling ?? this.hideControlsWhenScrolling,
        longTapActions: longTapActions ?? this.longTapActions,
        pagerNavigation: pagerNavigation ?? this.pagerNavigation,
        webtoonNavigation: webtoonNavigation ?? this.webtoonNavigation,
        invertTapping: invertTapping ?? this.invertTapping,
        background: background ?? this.background,
        sliderPlacement: sliderPlacement ?? this.sliderPlacement,
        showWebButton: showWebButton ?? this.showWebButton,
        showTapZonesOnOpen: showTapZonesOnOpen ?? this.showTapZonesOnOpen,
        overlayNewUser: overlayNewUser ?? this.overlayNewUser,
        overlayNewUserWebtoon: overlayNewUserWebtoon ?? this.overlayNewUserWebtoon,
        overlayStyle: overlayStyle ?? this.overlayStyle,
        minimalSliderSide: minimalSliderSide ?? this.minimalSliderSide,
        minimalSliderPlacement: minimalSliderPlacement ?? this.minimalSliderPlacement,
        minimalButtonsSideChoice: minimalButtonsSide ?? minimalButtonsSideChoice,
        minimalButtons: minimalButtons ?? this.minimalButtons,
        barButtons: barButtons ?? this.barButtons,
        barTipSeen: barTipSeen ?? this.barTipSeen,
        shortcuts: shortcuts ?? this.shortcuts,
      );

  /// Reads every setting from [store]; its defaults while the store is not open.
  /// The stored Minimal buttons; a reader that never chose any gets what the old "Show on screen" toggles showed
  /// (iOS `ReaderSettings.minimalButtons(in:)`); [ReaderSettingsNotifier] stores that list once.
  static List<MinimalButtonKind> minimalButtonsIn(SettingsStore store, {bool? rotationLockSupported}) {
    if (store.isSet(ReaderKeys.minimalButtons)) return MinimalButtonKind.list(store.get(ReaderKeys.minimalButtons));
    return MinimalButtonKind.migrated(
      showRotationLock: store.get(ReaderKeys.showRotationLock),
      showCropBorders: store.get(ReaderKeys.showCropButton),
      rotationLockSupported: rotationLockSupported ?? rotationLockSupportedOnDevice(),
    );
  }

  factory ReaderSettings.load(SettingsStore? store, {bool? rotationLockSupported}) {
    if (store == null) return const ReaderSettings();
    return ReaderSettings(
      defaultReadingMode: store.get(SettingKeys.defaultReadingMode),
      scaleType: PageScaleType.fromCode(store.get(ReaderKeys.scaleType)) ?? PageScaleType.fitScreen,
      zoomStart: ZoomStart.fromCode(store.get(ReaderKeys.zoomStart)) ?? ZoomStart.automatic,
      cropBorders: store.get(ReaderKeys.cropBorders),
      cropBordersWebtoon: store.get(ReaderKeys.cropBordersWebtoon),
      navigateToPan: store.get(ReaderKeys.navigateToPan),
      doubleTapZoom: store.get(ReaderKeys.doubleTapZoom),
      doubleTapSpeed: DoubleTapSpeed.fromCode(store.get(ReaderKeys.doubleTapSpeed)),
      // Automatic on iPad, where landscape has room for two pages; phones keep one page (iOS `ReaderSettings.init`).
      pageLayout: store.isSet(ReaderKeys.pageLayout)
          ? PageLayout.fromCode(store.get(ReaderKeys.pageLayout))
          : (isPadDevice() ? PageLayout.automatic : PageLayout.single),
      invertDoublePages: store.get(ReaderKeys.invertDoublePages),
      shiftDoublePages: store.get(ReaderKeys.shiftDoublePages),
      filters: ReaderFilterConfig(
        customBrightness: store.get(ReaderKeys.customBrightness),
        brightness: store.get(ReaderKeys.brightness),
        colorFilter: store.get(ReaderKeys.colorFilter),
        colorFilterValue: store.get(ReaderKeys.colorFilterValue),
        colorFilterMode: ColorFilterMode.fromCode(store.get(ReaderKeys.colorFilterMode)),
        grayscale: store.get(ReaderKeys.grayscale),
        invertedColors: store.get(ReaderKeys.invertedColors),
      ),
      seriesFilters: decodeSeriesFilters(store.get(ReaderKeys.seriesFilters)),
      orientation: ReaderOrientation.fromCode(store.get(ReaderKeys.orientation)),
      autoScrollSpeed: AutoScrollSpeed.clampedLevel(store.get(ReaderKeys.autoScrollSpeed)),
      seriesAutoScrollSpeeds: decodeSeriesSpeeds(store.get(ReaderKeys.seriesAutoScrollSpeeds)),
      autoPageInterval: AutoScrollSpeed.clampedInterval(store.get(ReaderKeys.autoPageInterval)),
      webtoonPageGap: StripWidth.clampedGap(store.get(ReaderKeys.webtoonPageGap)),
      webtoonSidePadding: store.get(SettingKeys.webtoonSidePadding),
      pageWidth: PageWidth.resolve(
        stored: store.isSet(ReaderKeys.pageWidth) ? store.get(ReaderKeys.pageWidth) : null,
        legacyWidePadding: store.isSet(ReaderKeys.webtoonWideSidePadding) ? store.get(ReaderKeys.webtoonWideSidePadding) : null,
      ),
      enhancePages: store.get(ReaderKeys.enhancePages),
      sidePanel: store.get(ReaderKeys.sidePanel),
      sidePanelOpen: store.get(ReaderKeys.sidePanelOpen),
      sidePanelWidth: store.get(ReaderKeys.sidePanelWidth),
      showPageSlider: store.get(ReaderKeys.showPageSlider),
      showChapterButtons: store.get(ReaderKeys.showChapterButtons),
      showPageNumber: store.get(SettingKeys.showPageNumber),
      keepScreenOn: store.get(SettingKeys.keepScreenOn),
      preloadSize: store.get(SettingKeys.readerPreloadSize),
      hideControlsWhenScrolling: store.get(ReaderKeys.hideControlsWhenScrolling),
      longTapActions: store.get(ReaderKeys.longTapActions),
      pagerNavigation: store.get(SettingKeys.pagerNavigation),
      webtoonNavigation: store.get(SettingKeys.webtoonNavigation),
      invertTapping: store.get(SettingKeys.invertTapping),
      background: store.get(SettingKeys.readerBackground),
      sliderPlacement: ReaderSliderPlacement.fromName(store.get(SettingKeys.sliderPlacement)),
      showWebButton: store.get(SettingKeys.readerShowWebButton),
      showTapZonesOnOpen: store.get(SettingKeys.readerShowTapZonesOnOpen),
      overlayNewUser: store.get(SettingKeys.showNavigationOverlayNewUser),
      overlayNewUserWebtoon: store.get(SettingKeys.overlayNewUserWebtoon),
      overlayStyle: ReaderOverlayStyle.fromName(store.get(ReaderKeys.overlayStyle)),
      minimalSliderSide: MinimalSliderSide.fromName(store.get(ReaderKeys.minimalSliderSide)),
      minimalSliderPlacement: MinimalSliderPlacement.fromName(store.get(ReaderKeys.minimalSliderPlacement)),
      minimalButtonsSideChoice: MinimalButtonsSide.fromName(store.get(ReaderKeys.minimalButtonsSide)),
      minimalButtons: minimalButtonsIn(store, rotationLockSupported: rotationLockSupported),
      barButtons: ReaderBarButton.list(store.get(ReaderKeys.barButtons)),
      barTipSeen: store.get(ReaderKeys.barTipSeen),
      shortcuts: decodeShortcuts(store.get(ReaderKeys.shortcuts)),
    );
  }

  /// Writes what differs from [old] to [store].
  Future<void> save(SettingsStore store, ReaderSettings old) async {
    Future<void> put<T extends Object>(SettingKey<T> key, T value, T before) async {
      if (value != before) await store.set(key, value);
    }

    await put(SettingKeys.defaultReadingMode, defaultReadingMode, old.defaultReadingMode);
    await put(ReaderKeys.scaleType, scaleType.code, old.scaleType.code);
    await put(ReaderKeys.zoomStart, zoomStart.code, old.zoomStart.code);
    await put(ReaderKeys.cropBorders, cropBorders, old.cropBorders);
    await put(ReaderKeys.cropBordersWebtoon, cropBordersWebtoon, old.cropBordersWebtoon);
    await put(ReaderKeys.navigateToPan, navigateToPan, old.navigateToPan);
    await put(ReaderKeys.doubleTapZoom, doubleTapZoom, old.doubleTapZoom);
    await put(ReaderKeys.doubleTapSpeed, doubleTapSpeed.code, old.doubleTapSpeed.code);
    await put(ReaderKeys.pageLayout, pageLayout.code, old.pageLayout.code);
    await put(ReaderKeys.invertDoublePages, invertDoublePages, old.invertDoublePages);
    await put(ReaderKeys.shiftDoublePages, shiftDoublePages, old.shiftDoublePages);
    await put(ReaderKeys.customBrightness, filters.customBrightness, old.filters.customBrightness);
    await put(ReaderKeys.brightness, filters.brightness, old.filters.brightness);
    await put(ReaderKeys.colorFilter, filters.colorFilter, old.filters.colorFilter);
    await put(ReaderKeys.colorFilterValue, filters.colorFilterValue, old.filters.colorFilterValue);
    await put(ReaderKeys.colorFilterMode, filters.colorFilterMode.code, old.filters.colorFilterMode.code);
    await put(ReaderKeys.grayscale, filters.grayscale, old.filters.grayscale);
    await put(ReaderKeys.invertedColors, filters.invertedColors, old.filters.invertedColors);
    await put(ReaderKeys.orientation, orientation.code, old.orientation.code);
    await put(ReaderKeys.autoScrollSpeed, autoScrollSpeed, old.autoScrollSpeed);
    await put(ReaderKeys.autoPageInterval, autoPageInterval, old.autoPageInterval);
    await put(ReaderKeys.webtoonPageGap, webtoonPageGap, old.webtoonPageGap);
    await put(SettingKeys.webtoonSidePadding, webtoonSidePadding, old.webtoonSidePadding);
    await put(ReaderKeys.pageWidth, pageWidth, old.pageWidth);
    await put(ReaderKeys.enhancePages, enhancePages, old.enhancePages);
    await put(ReaderKeys.sidePanel, sidePanel, old.sidePanel);
    await put(ReaderKeys.sidePanelOpen, sidePanelOpen, old.sidePanelOpen);
    await put(ReaderKeys.sidePanelWidth, sidePanelWidth, old.sidePanelWidth);
    await put(ReaderKeys.showPageSlider, showPageSlider, old.showPageSlider);
    await put(ReaderKeys.showChapterButtons, showChapterButtons, old.showChapterButtons);
    await put(SettingKeys.showPageNumber, showPageNumber, old.showPageNumber);
    await put(SettingKeys.keepScreenOn, keepScreenOn, old.keepScreenOn);
    await put(SettingKeys.readerPreloadSize, preloadSize, old.preloadSize);
    await put(ReaderKeys.hideControlsWhenScrolling, hideControlsWhenScrolling, old.hideControlsWhenScrolling);
    await put(ReaderKeys.longTapActions, longTapActions, old.longTapActions);
    await put(SettingKeys.pagerNavigation, pagerNavigation, old.pagerNavigation);
    await put(SettingKeys.webtoonNavigation, webtoonNavigation, old.webtoonNavigation);
    await put(SettingKeys.invertTapping, invertTapping, old.invertTapping);
    await put(SettingKeys.readerBackground, background, old.background);
    await put(SettingKeys.sliderPlacement, sliderPlacement.name, old.sliderPlacement.name);
    await put(SettingKeys.readerShowWebButton, showWebButton, old.showWebButton);
    await put(SettingKeys.readerShowTapZonesOnOpen, showTapZonesOnOpen, old.showTapZonesOnOpen);
    await put(SettingKeys.showNavigationOverlayNewUser, overlayNewUser, old.overlayNewUser);
    await put(SettingKeys.overlayNewUserWebtoon, overlayNewUserWebtoon, old.overlayNewUserWebtoon);
    await put(ReaderKeys.overlayStyle, overlayStyle.name, old.overlayStyle.name);
    await put(ReaderKeys.minimalSliderSide, minimalSliderSide.name, old.minimalSliderSide.name);
    await put(ReaderKeys.minimalSliderPlacement, minimalSliderPlacement.name, old.minimalSliderPlacement.name);
    await put(ReaderKeys.minimalButtonsSide, minimalButtonsSideChoice?.name ?? '', old.minimalButtonsSideChoice?.name ?? '');
    final buttons = [for (final b in minimalButtons) b.name];
    if (buttons.join(',') != [for (final b in old.minimalButtons) b.name].join(',')) {
      await store.set(ReaderKeys.minimalButtons, buttons);
    }
    final bar = [for (final b in barButtons) b.name];
    if (bar.join(',') != [for (final b in old.barButtons) b.name].join(',')) {
      await store.set(ReaderKeys.barButtons, bar);
    }
    await put(ReaderKeys.barTipSeen, barTipSeen, old.barTipSeen);
    if (encodeShortcuts(shortcuts).join(',') != encodeShortcuts(old.shortcuts).join(',')) {
      await store.set(ReaderKeys.shortcuts, encodeShortcuts(shortcuts));
    }
    if (!_sameMap(seriesFilters, old.seriesFilters)) {
      await store.set(ReaderKeys.seriesFilters, encodeSeriesFilters(seriesFilters));
    }
    if (!_sameMap(seriesAutoScrollSpeeds, old.seriesAutoScrollSpeeds)) {
      await store.set(ReaderKeys.seriesAutoScrollSpeeds, encodeSeriesSpeeds(seriesAutoScrollSpeeds));
    }
  }

  static bool _sameMap<V>(Map<int, V> a, Map<int, V> b) =>
      a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && b[e.key] == e.value);
}

/// Where the Regular menu's page slider sits (iOS `ReaderSliderPlacement`).
enum ReaderSliderPlacement {
  bottom,
  right,
  left;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        bottom => l10n.readerSliderPlacementBottom,
        right => l10n.readerSliderPlacementRight,
        left => l10n.readerSliderPlacementLeft,
      };
  bool get isVertical => this != bottom;
  static ReaderSliderPlacement fromName(String name) => values.firstWhere((v) => v.name == name, orElse: () => bottom);
}

/// iOS `ReaderOverlayStyle`.
enum ReaderOverlayStyle {
  regular,
  minimal;

  static ReaderOverlayStyle fromName(String name) => values.firstWhere((v) => v.name == name, orElse: () => regular);
}

/// Where Minimal's page slider (and the shortcuts and chapter column with it) sits.
enum MinimalSliderSide {
  left,
  right,
  bottom;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        left => l10n.readerMinimalSliderSideLeft,
        right => l10n.readerMinimalSliderSideRight,
        bottom => l10n.readerMinimalSliderSideBottom,
      };
  static MinimalSliderSide fromName(String name) => values.firstWhere((v) => v.name == name, orElse: () => left);
}

/// How high Minimal's side column sits: [fraction] 0 is the bottom, 1 the top.
enum MinimalSliderPlacement {
  low(0),
  lowerMiddle(0.25),
  middle(0.5),
  high(1);

  const MinimalSliderPlacement(this.fraction);

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        low => l10n.readerMinimalSliderPlacementLow,
        lowerMiddle => l10n.readerMinimalSliderPlacementLowerMiddle,
        middle => l10n.readerMinimalSliderPlacementMiddle,
        high => l10n.readerMinimalSliderPlacementHigh,
      };
  final double fraction;
  static MinimalSliderPlacement fromName(String name) => values.firstWhere((v) => v.name == name, orElse: () => low);
}

/// Which edge Minimal's settings gear and its buttons sit on.
enum MinimalButtonsSide {
  left,
  right;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        left => l10n.readerMinimalButtonsSideLeft,
        right => l10n.readerMinimalButtonsSideRight,
      };
  static MinimalButtonsSide? fromName(String name) => values.where((v) => v.name == name).firstOrNull;

  /// The buttons share an edge with the slider column (and so stack); a bottom slider keeps its column on the left.
  bool sharesEdge(MinimalSliderSide side) => this == (side == MinimalSliderSide.right ? right : left);
}

/// What a gesture on Minimal's shortcuts button does, or an entry of its menu (iOS `ReaderShortcutAction`).
enum ShortcutAction {
  none,
  stylisedScreenshot,
  longScreenshot,
  bookmarkPage,
  autoScroll,
  selectText,
  savePage,
  sharePage,
  chapters,
  readingMode,
  sleepTimer,
  nextChapter,
  previousChapter,
  cropBorders;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        none => l10n.readerShortcutNone,
        stylisedScreenshot => l10n.readerShortcutStylisedScreenshot,
        longScreenshot => l10n.readerShortcutLongScreenshot,
        bookmarkPage => l10n.readerShortcutBookmarkPage,
        autoScroll => l10n.readerShortcutAutoScroll,
        selectText => l10n.readerShortcutSelectText,
        savePage => l10n.readerShortcutSavePage,
        sharePage => l10n.readerShortcutSharePage,
        chapters => l10n.readerShortcutChapters,
        readingMode => l10n.readerShortcutReadingMode,
        sleepTimer => l10n.readerShortcutSleepTimer,
        nextChapter => l10n.readerShortcutNextChapter,
        previousChapter => l10n.readerShortcutPreviousChapter,
        cropBorders => l10n.readerShortcutCropBorders,
      };

  static const menuActions = [
    stylisedScreenshot, longScreenshot, bookmarkPage, autoScroll, selectText, savePage, sharePage, chapters,
    readingMode, sleepTimer,
  ];
  static const pickerOrder = [none, ...menuActions, nextChapter, previousChapter, cropBorders];

  static ShortcutAction? fromName(String name) => values.where((v) => v.name == name).firstOrNull;

  /// Whether it applies now (iOS `ReaderShortcutAction.isAvailable`): the long screenshot only in the long strip,
  /// the page actions only with a page on screen.
  bool isAvailable({required bool longStrip, required bool hasPage}) => switch (this) {
        longScreenshot => longStrip,
        bookmarkPage || selectText || savePage || sharePage => hasPage,
        _ => true,
      };
}

/// The gestures on the shortcuts button that run a configurable action (a tap opens its menu).
enum ShortcutGesture {
  longPress(ShortcutAction.stylisedScreenshot),
  doubleTap(ShortcutAction.bookmarkPage),
  swipeRight(ShortcutAction.nextChapter),
  swipeLeft(ShortcutAction.autoScroll);

  const ShortcutGesture(this.defaultAction);
  final ShortcutAction defaultAction;

  /// The gesture's name shown after a shortcut.
  String label(L10n l10n) => switch (this) {
        longPress => l10n.readerShortcutGestureLongPress,
        doubleTap => l10n.readerShortcutGestureDoubleTap,
        swipeRight => l10n.readerShortcutGestureSwipeRight,
        swipeLeft => l10n.readerShortcutGestureSwipeLeft,
      };

  static ShortcutGesture? fromName(String name) => values.where((v) => v.name == name).firstOrNull;

  /// The swipe a drag of [dx], [dy] is, or null when too short or more vertical than horizontal.
  static ShortcutGesture? swipe(double dx, double dy, {double minimum = 24}) {
    if (dx.abs() < minimum || dx.abs() <= dy.abs()) return null;
    return dx > 0 ? swipeRight : swipeLeft;
  }
}

/// A button Minimal can show under its settings gear (iOS `ReaderMinimalButton`).
enum MinimalButtonKind {
  rotationLock(null),
  cropBorders(ShortcutAction.cropBorders),
  bookmarkChapter(null),
  bookmarkPage(ShortcutAction.bookmarkPage),
  readingMode(ShortcutAction.readingMode),
  chapters(ShortcutAction.chapters),
  sleepTimer(ShortcutAction.sleepTimer),
  autoScroll(ShortcutAction.autoScroll),
  sharePage(ShortcutAction.sharePage),
  savePage(ShortcutAction.savePage),
  stylisedScreenshot(ShortcutAction.stylisedScreenshot),
  longScreenshot(ShortcutAction.longScreenshot);

  const MinimalButtonKind(this.action);
  final ShortcutAction? action;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        rotationLock => l10n.readerMinimalButtonRotationLock,
        cropBorders => l10n.readerMinimalButtonCropBorders,
        bookmarkChapter => l10n.readerMinimalButtonBookmarkChapter,
        bookmarkPage => l10n.readerMinimalButtonBookmarkPage,
        readingMode => l10n.readerMinimalButtonReadingMode,
        chapters => l10n.readerMinimalButtonChapters,
        sleepTimer => l10n.readerMinimalButtonSleepTimer,
        autoScroll => l10n.readerMinimalButtonAutoScroll,
        sharePage => l10n.readerMinimalButtonSharePage,
        savePage => l10n.readerMinimalButtonSavePage,
        stylisedScreenshot => l10n.readerMinimalButtonStylisedScreenshot,
        longScreenshot => l10n.readerMinimalButtonLongScreenshot,
      };

  static const maxCount = 3;

  /// The list from stored ids: unknown ids and repeats dropped, cut to [maxCount].
  static List<MinimalButtonKind> list(List<String> names) {
    final result = <MinimalButtonKind>[];
    for (final name in names) {
      final button = values.where((v) => v.name == name).firstOrNull;
      if (button == null || result.contains(button)) continue;
      result.add(button);
      if (result.length == maxCount) break;
    }
    return result;
  }

  /// The list of a reader that never chose one: what the old "Show on screen" toggles showed (iOS
  /// `ReaderMinimalButton.migrated`), with no rotation lock where rotation cannot be locked.
  static List<MinimalButtonKind> migrated({
    required bool showRotationLock,
    required bool showCropBorders,
    required bool rotationLockSupported,
  }) => [
        if (showRotationLock && rotationLockSupported) rotationLock,
        if (showCropBorders) cropBorders,
      ];
}

/// A button of the Regular style's bottom bar that can be chosen and ordered (iOS `ReaderBarButton`); the gear that
/// opens Settings always stays last.
enum ReaderBarButton {
  readingMode,
  translate,
  autoScroll,
  quickSettings;

  /// What a reader who never chose gets: every button, Translate included.
  static const standard = [readingMode, translate, autoScroll, quickSettings];

  /// The list from stored ids: unknown ids and repeats dropped. An empty list is a choice (only Settings shows).
  static List<ReaderBarButton> list(List<String> names) {
    final result = <ReaderBarButton>[];
    for (final name in names) {
      final button = values.where((v) => v.name == name).firstOrNull;
      if (button != null && !result.contains(button)) result.add(button);
    }
    return result;
  }

  /// The name in the settings list.
  String label(L10n l10n) => switch (this) {
        readingMode => l10n.readerShortcutReadingMode,
        translate => l10n.translationTranslate,
        autoScroll => l10n.readerQuickAutoScroll,
        quickSettings => l10n.readerBarButtonPageSettings,
      };
}

/// Whether this device honours a rotation lock without a [BuildContext] (iOS `OrientationLock.isSupported`): phones,
/// not iPads, not desktops.
bool rotationLockSupportedOnDevice() => Platform.isAndroid || (Platform.isIOS && !isPadDevice());

List<String> encodeShortcuts(Map<ShortcutGesture, ShortcutAction> map) =>
    [for (final g in ShortcutGesture.values) if (map[g] case final a?) '${g.name}=${a.name}'];

Map<ShortcutGesture, ShortcutAction> decodeShortcuts(List<String> stored) {
  final map = <ShortcutGesture, ShortcutAction>{};
  for (final entry in stored) {
    final parts = entry.split('=');
    if (parts.length != 2) continue;
    final gesture = ShortcutGesture.fromName(parts[0]);
    final action = ShortcutAction.fromName(parts[1]);
    if (gesture != null && action != null) map[gesture] = action;
  }
  return map;
}

String encodeSeriesFilters(Map<int, ReaderFilterConfig> filters) => filters.isEmpty
    ? ''
    : '{${filters.entries.map((e) => '"${e.key}":${_json(e.value.toJson())}').join(',')}}';

Map<int, ReaderFilterConfig> decodeSeriesFilters(String stored) {
  if (stored.isEmpty) return const {};
  try {
    final decoded = _parse(stored);
    return {
      for (final e in decoded.entries)
        if (int.tryParse(e.key) != null && e.value is Map<String, Object?>)
          int.parse(e.key): ReaderFilterConfig.fromJson(e.value as Map<String, Object?>),
    };
  } catch (_) {
    return const {};
  }
}

String encodeSeriesSpeeds(Map<int, int> speeds) =>
    speeds.isEmpty ? '' : '{${speeds.entries.map((e) => '"${e.key}":${e.value}').join(',')}}';

Map<int, int> decodeSeriesSpeeds(String stored) {
  if (stored.isEmpty) return const {};
  try {
    return {
      for (final e in _parse(stored).entries)
        if (int.tryParse(e.key) != null && e.value is num)
          int.parse(e.key): AutoScrollSpeed.clampedLevel((e.value as num).toInt()),
    };
  } catch (_) {
    return const {};
  }
}

Map<String, Object?> _parse(String text) => (jsonDecode(text) as Map).cast<String, Object?>();
String _json(Object? value) => jsonEncode(value);

/// The settings, live from the store (including restores and sync). Defaults until the store is open; changes made
/// before that are kept in memory only.
class ReaderSettingsNotifier extends Notifier<ReaderSettings> {
  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  ReaderSettings build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const ReaderSettings();
    final subscription = store.changes.listen((_) {
      final loaded = ReaderSettings.load(store);
      if (!_equal(loaded, state)) state = loaded;
    });
    ref.onDispose(subscription.cancel);
    final loaded = ReaderSettings.load(store);
    if (!store.isSet(ReaderKeys.minimalButtons)) {
      unawaited(store.set(ReaderKeys.minimalButtons, [for (final b in loaded.minimalButtons) b.name]));
    }
    return loaded;
  }

  static bool _equal(ReaderSettings a, ReaderSettings b) =>
      _signature(a) == _signature(b);

  /// Enough of the settings to notice an outside change without a field-by-field comparison.
  static String _signature(ReaderSettings s) => [
        s.defaultReadingMode, s.scaleType, s.zoomStart, s.cropBorders, s.cropBordersWebtoon, s.navigateToPan,
        s.doubleTapZoom, s.doubleTapSpeed, s.pageLayout, s.invertDoublePages, s.shiftDoublePages,
        s.filters.hashCode, s.orientation, s.autoScrollSpeed, s.autoPageInterval, s.webtoonPageGap,
        s.webtoonSidePadding, s.pageWidth, s.enhancePages, s.sidePanel, s.sidePanelOpen, s.sidePanelWidth, s.showPageSlider, s.showChapterButtons,
        s.showPageNumber, s.keepScreenOn, s.preloadSize, s.hideControlsWhenScrolling, s.longTapActions, s.pagerNavigation,
        s.webtoonNavigation, s.invertTapping, s.background, s.sliderPlacement, s.showWebButton, s.showTapZonesOnOpen,
        s.overlayNewUser, s.overlayNewUserWebtoon, s.overlayStyle, s.minimalSliderSide, s.minimalSliderPlacement,
        s.minimalButtonsSideChoice, s.minimalButtons.join(','), s.barButtons.join(','), s.barTipSeen, encodeShortcuts(s.shortcuts).join(','),
        encodeSeriesFilters(s.seriesFilters),
        encodeSeriesSpeeds(s.seriesAutoScrollSpeeds),
      ].join('|');

  /// Applies [change] at once and stores what differs.
  Future<void> update(ReaderSettings Function(ReaderSettings current) change) async {
    final old = state;
    final next = change(old);
    if (_equal(next, old)) return;
    state = next;
    final store = _store;
    if (store != null) await next.save(store, old);
  }

  /// A series' own filters (on, edited, or removed with null), as iOS `setOwnFilters` and `setFilters`.
  Future<void> setSeriesFilters(int mangaId, ReaderFilterConfig? config) => update((s) {
        final map = {...s.seriesFilters};
        if (config == null) {
          map.remove(mangaId);
        } else {
          map[mangaId] = config;
        }
        return s.copyWith(seriesFilters: map);
      });

  Future<void> setAutoScrollSpeed(int level, {int? mangaId, bool series = false}) => update((s) {
        final clamped = AutoScrollSpeed.clampedLevel(level);
        if (series && mangaId != null) return s.copyWith(seriesAutoScrollSpeeds: {...s.seriesAutoScrollSpeeds, mangaId: clamped});
        return s.copyWith(autoScrollSpeed: clamped);
      });

  Future<void> resetAutoScrollSpeed(int mangaId) =>
      update((s) => s.copyWith(seriesAutoScrollSpeeds: {...s.seriesAutoScrollSpeeds}..remove(mangaId)));
}

final readerSettingsProvider = NotifierProvider<ReaderSettingsNotifier, ReaderSettings>(ReaderSettingsNotifier.new);

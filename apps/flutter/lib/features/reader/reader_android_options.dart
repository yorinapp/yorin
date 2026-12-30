/// The Android app's reader options (`ReaderPreferences.kt`), under its own key names so a user who updates in place
/// keeps them: vertical navigator, page pill, e-ink flash, landscape zoom, skip read / filtered / duplicate chapters,
/// split wide pages, volume keys and a few more. The iOS reader has none of them, so their defaults leave the reader
/// as it is; the settings rows show on Android.
library;

import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import '../../domain/manga.dart';
import 'reader_page_image.dart' show StripFit;
import 'reading_mode.dart';

/// `ReaderHideThreshold`: how far a drag must go before it hides the controls, in dp.
enum HideThreshold {
  highest('HIGHEST', 5),
  high('HIGH', 13),
  low('LOW', 31),
  lowest('LOWEST', 47);

  const HideThreshold(this.stored, this.dp);
  final String stored;
  final int dp;

  static HideThreshold fromStored(String? raw) => values.firstWhere((t) => t.stored == raw, orElse: () => low);
}

/// `ReaderPreferences.FlashColor`.
enum FlashColor {
  black('BLACK'),
  white('WHITE'),
  whiteBlack('WHITE_BLACK');

  const FlashColor(this.stored);
  final String stored;

  static FlashColor fromStored(String? raw) => values.firstWhere((t) => t.stored == raw, orElse: () => black);
}

/// Where the vertical navigator shows, as the Android set of reading modes reduced to the two families it is offered
/// for (the set itself is kept as written, so a mode outside them survives a round trip).
enum NavigatorModes { off, paged, strip, all }

/// Whether the Android-only reader options apply. Tests switch it to run the Android behaviour on any host.
@visibleForTesting
bool? debugReaderOnAndroid;

bool get readerOnAndroid => debugReaderOnAndroid ?? Platform.isAndroid;

abstract final class ReaderAndroidKeys {
  static const landscapeZoom = BoolKey('landscape_zoom', SettingKind.bool, true);
  static const verticalNavigator = StringsKey('pref_vertical_navigator', SettingKind.strings, []);
  static const verticalNavigatorOnLeft = BoolKey('pref_vertical_navigator_on_left', SettingKind.bool, false);
  static const verticalNavigatorHeight = IntKey('pref_vertical_navigator_height', SettingKind.int, 65);
  static const showReadingMode = BoolKey('pref_show_reading_mode', SettingKind.bool, true);
  static const showPagePill = BoolKey('reader_show_page_pill', SettingKind.bool, false);
  static const hideThreshold = StringKey('reader_hide_threshold', SettingKind.string, 'LOW');
  static const flash = BoolKey('pref_reader_flash', SettingKind.bool, false);
  static const flashDuration = IntKey('pref_reader_flash_duration', SettingKind.int, 100);
  static const flashInterval = IntKey('pref_reader_flash_interval', SettingKind.int, 1);
  static const flashColor = StringKey('pref_reader_flash_mode', SettingKind.string, 'BLACK');
  static const drawUnderCutout = BoolKey('cutout_short', SettingKind.bool, true);
  static const webtoonDoubleTapZoom = BoolKey('pref_enable_double_tap_zoom_webtoon', SettingKind.bool, true);
  static const skipRead = BoolKey('skip_read', SettingKind.bool, false);
  static const skipFiltered = BoolKey('skip_filtered', SettingKind.bool, true);
  static const skipDuplicate = BoolKey('skip_dupe', SettingKind.bool, false);
  static const dualPageSplit = BoolKey('pref_dual_page_split', SettingKind.bool, false);
  static const dualPageInvert = BoolKey('pref_dual_page_invert', SettingKind.bool, false);
  static const volumeKeys = BoolKey('reader_volume_keys', SettingKind.bool, false);
  static const volumeKeysInverted = BoolKey('reader_volume_keys_inverted', SettingKind.bool, false);
  static const pageTransitions = BoolKey('pref_enable_transitions_key', SettingKind.bool, true);
  static const folderPerManga = BoolKey('create_folder_per_manga', SettingKind.bool, false);
  static const disallowNonAscii = BoolKey('disallow_non_ascii_filenames', SettingKind.bool, false);
  static const fullscreen = BoolKey('fullscreen', SettingKind.bool, true);
  static const alwaysShowChapterTransition = BoolKey('always_show_chapter_transition', SettingKind.bool, true);
  static const loadAheadOnlyOverWifi = BoolKey('pref_reader_load_ahead_only_over_wifi', SettingKind.bool, true);
  static const dualPageRotate = BoolKey('pref_dual_page_rotate', SettingKind.bool, false);
  static const dualPageRotateInvert = BoolKey('pref_dual_page_rotate_invert', SettingKind.bool, false);
  static const dualPageSplitWebtoon = BoolKey('pref_dual_page_split_webtoon', SettingKind.bool, false);
  static const dualPageInvertWebtoon = BoolKey('pref_dual_page_invert_webtoon', SettingKind.bool, false);
  static const dualPageRotateWebtoon = BoolKey('pref_dual_page_rotate_webtoon', SettingKind.bool, false);
  static const dualPageRotateInvertWebtoon = BoolKey('pref_dual_page_rotate_invert_webtoon', SettingKind.bool, false);
  static const webtoonDisableZoomOut = BoolKey('webtoon_disable_zoom_out', SettingKind.bool, false);

  /// The tap zone inversion of the long strip (`TappingInvertMode` name); the paged reader's is the shared
  /// `SettingKeys.invertTapping`.
  static const invertTappingWebtoon = StringKey('reader_tapping_inverted_webtoon', SettingKind.string, 'NONE');

  static const all = <SettingKey<Object>>[
    landscapeZoom, verticalNavigator, verticalNavigatorOnLeft, verticalNavigatorHeight, showReadingMode,
    showPagePill, hideThreshold, flash, flashDuration, flashInterval, flashColor, drawUnderCutout,
    webtoonDoubleTapZoom, skipRead, skipFiltered,
    skipDuplicate, dualPageSplit, dualPageInvert, volumeKeys, volumeKeysInverted, pageTransitions,
    folderPerManga, disallowNonAscii, fullscreen, alwaysShowChapterTransition, loadAheadOnlyOverWifi,
    dualPageRotate, dualPageRotateInvert, dualPageSplitWebtoon, dualPageInvertWebtoon, dualPageRotateWebtoon,
    dualPageRotateInvertWebtoon, webtoonDisableZoomOut, invertTappingWebtoon,
  ];
}

/// The Android options as one value.
class ReaderAndroidOptions {
  const ReaderAndroidOptions({
    this.landscapeZoom = true,
    this.navigatorModes = const <String>[],
    this.navigatorOnLeft = false,
    this.navigatorHeight = 65,
    this.showReadingMode = true,
    this.showPagePill = false,
    this.hideThreshold = HideThreshold.low,
    this.flash = false,
    this.flashDuration = 100,
    this.flashInterval = 1,
    this.flashColor = FlashColor.black,
    this.drawUnderCutout = true,
    this.webtoonDoubleTapZoom = true,
    this.skipRead = false,
    this.skipFiltered = true,
    this.skipDuplicate = false,
    this.dualPageSplit = false,
    this.dualPageInvert = false,
    this.volumeKeys = false,
    this.volumeKeysInverted = false,
    this.pageTransitions = true,
    this.folderPerManga = false,
    this.disallowNonAscii = false,
    this.fullscreen = true,
    this.alwaysShowChapterTransition = true,
    this.loadAheadOnlyOverWifi = true,
    this.dualPageRotate = false,
    this.dualPageRotateInvert = false,
    this.dualPageSplitWebtoon = false,
    this.dualPageInvertWebtoon = false,
    this.dualPageRotateWebtoon = false,
    this.dualPageRotateInvertWebtoon = false,
    this.webtoonDisableZoomOut = false,
    this.invertTappingWebtoon = 'NONE',
  });

  final bool landscapeZoom;

  /// Android's enum names of the modes the navigator shows in (`RIGHT_TO_LEFT`, `WEBTOON`, ...).
  final List<String> navigatorModes;
  final bool navigatorOnLeft;

  /// Percent of the screen's height.
  final int navigatorHeight;
  final bool showReadingMode;
  final bool showPagePill;
  final HideThreshold hideThreshold;
  final bool flash;
  final int flashDuration;
  final int flashInterval;
  final FlashColor flashColor;
  final bool drawUnderCutout;
  final bool webtoonDoubleTapZoom;
  final bool skipRead;
  final bool skipFiltered;
  final bool skipDuplicate;
  final bool dualPageSplit;
  final bool dualPageInvert;
  final bool volumeKeys;
  final bool volumeKeysInverted;
  final bool pageTransitions;

  /// Saved pages go in a folder of the manga's name; file names keep only ASCII (other characters as their UTF-8 hex).
  final bool folderPerManga;
  final bool disallowNonAscii;

  /// Hide the status and navigation bars while the menu is hidden (`fullscreen`); "draw under the cutout" needs it.
  final bool fullscreen;

  /// Keep the chapter transition between two chapters even when the next one is already loaded and none is missing.
  final bool alwaysShowChapterTransition;

  /// Online pages load only near the page read, and the next chapter not at all, on a connection that is not Wi-Fi.
  final bool loadAheadOnlyOverWifi;

  /// Wide pages turned a quarter to fit the screen (paged); [dualPageRotateInvert] turns them the other way.
  final bool dualPageRotate;
  final bool dualPageRotateInvert;

  /// The long strip's own split, invert and rotate (the paged ones are [dualPageSplit] and the others above).
  final bool dualPageSplitWebtoon;
  final bool dualPageInvertWebtoon;
  final bool dualPageRotateWebtoon;
  final bool dualPageRotateInvertWebtoon;

  /// The long strip stays at its fitted size instead of zooming out to half of it.
  final bool webtoonDisableZoomOut;

  /// The long strip's tap zone inversion: `NONE`, `HORIZONTAL`, `VERTICAL` or `BOTH`.
  final String invertTappingWebtoon;

  static const _pagedNames = ['LEFT_TO_RIGHT', 'RIGHT_TO_LEFT', 'VERTICAL'];
  static const _stripNames = ['WEBTOON', 'CONTINUOUS_VERTICAL'];

  static String nameOf(ReadingMode mode) => switch (mode) {
        ReadingMode.leftToRight => 'LEFT_TO_RIGHT',
        ReadingMode.rightToLeft => 'RIGHT_TO_LEFT',
        ReadingMode.vertical => 'VERTICAL',
        ReadingMode.webtoon => 'WEBTOON',
        ReadingMode.continuousVertical => 'CONTINUOUS_VERTICAL',
      };

  /// Whether the vertical navigator shows in [mode].
  bool navigatorShows(ReadingMode mode) => navigatorModes.contains(nameOf(mode));

  NavigatorModes get navigatorChoice {
    final paged = _pagedNames.any(navigatorModes.contains);
    final strip = _stripNames.any(navigatorModes.contains);
    return paged && strip ? NavigatorModes.all : paged ? NavigatorModes.paged : strip ? NavigatorModes.strip : NavigatorModes.off;
  }

  static List<String> namesFor(NavigatorModes choice) => switch (choice) {
        NavigatorModes.off => const [],
        NavigatorModes.paged => _pagedNames,
        NavigatorModes.strip => _stripNames,
        NavigatorModes.all => [..._pagedNames, ..._stripNames],
      };

  /// Android's `DiskUtil.buildValidFilename`: dots and spaces trimmed, reserved characters `_`, and with
  /// [disallowNonAscii] every other character as the hex of its UTF-8 bytes; at most 240 bytes.
  static String validFilename(String original, {bool disallowNonAscii = false, int maxBytes = 240}) {
    final name = original.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (name.isEmpty) return '(invalid)';
    final out = StringBuffer();
    for (final rune in name.runes) {
      final char = String.fromCharCode(rune);
      if (disallowNonAscii && rune >= 0x80) {
        for (final byte in utf8.encode(char)) {
          out.write(byte.toRadixString(16).padLeft(2, '0'));
        }
      } else if (rune < 0x20 || rune == 0x7f || '"*/:<>?\\|'.contains(char)) {
        out.write('_');
      } else {
        out.write(char);
      }
    }
    var text = out.toString();
    while (utf8.encode(text).length > maxBytes && text.isNotEmpty) {
      text = String.fromCharCodes(text.runes.take(text.runes.length - 1));
    }
    return text;
  }

  /// Whether a page [size] is wide (wider than tall): the pages "rotate to fit" and "split" act on.
  static bool isWide(double width, double height) => width > height;

  /// Quarter turns a wide page is rotated by in the paged reader (0 when rotating is off): -90 degrees inverted.
  int get pagedRotation => dualPageRotate ? (dualPageRotateInvert ? 3 : 1) : 0;

  /// The same for the long strip.
  int get stripRotation => dualPageRotateWebtoon ? (dualPageRotateInvertWebtoon ? 3 : 1) : 0;

  /// What the long strip does to wide pages.
  StripFit get stripFit => StripFit(quarterTurns: stripRotation, split: stripSplits, splitInvert: dualPageInvertWebtoon);

  /// Whether the paged reader splits wide pages: rotating to fit takes precedence, as in the Android viewer.
  bool get pagedSplits => dualPageSplit && !dualPageRotate;

  /// Whether the long strip splits wide pages: rotating to fit takes precedence.
  bool get stripSplits => dualPageSplitWebtoon && !dualPageRotateWebtoon;

  /// The tap zone inversion that applies to [mode]: the strip's own in a long-strip mode, [shared] otherwise.
  String tapInversionFor(ReadingMode mode, String shared) => mode.isWebtoon ? invertTappingWebtoon : shared;

  /// How many pages after the one read are fetched: [configured], or at most 4 (Android's `LIMITED_PAGES_AHEAD`) when
  /// loading ahead is limited to Wi-Fi and the connection is not.
  int pagesAhead(int configured, {required bool onWifi}) =>
      loadAheadOnlyOverWifi && !onWifi ? math.min(configured, limitedPagesAhead) : configured;

  /// Whether the next chapter may be fetched before its transition is reached.
  bool mayLoadChapterAhead({required bool onWifi}) => !loadAheadOnlyOverWifi || onWifi;

  static const limitedPagesAhead = 4;

  /// The drag (dp) that hides the controls: Android's own steps on Android, iOS's 10 points elsewhere.
  double get hideDrag => Platform.isAndroid ? hideThreshold.dp.toDouble() : 10;

  /// Whether a page turn to [pageCountSinceStart] pages shown flashes (every [flashInterval]th).
  bool flashOn(int turns) => flash && flashInterval > 0 && turns % flashInterval == 0;

  /// Whether [chapter] is skipped when moving from [from]: read ones, same-number ones, or both per the options.
  bool skips({required bool read, required SourceChapter chapter, required SourceChapter from}) {
    if (skipRead && read) return true;
    if (skipDuplicate && from.chapterNumber >= 0 && chapter.chapterNumber == from.chapterNumber) return true;
    return false;
  }

  factory ReaderAndroidOptions.load(SettingsStore? store) {
    if (store == null) return const ReaderAndroidOptions();
    return ReaderAndroidOptions(
      landscapeZoom: store.get(ReaderAndroidKeys.landscapeZoom),
      navigatorModes: store.get(ReaderAndroidKeys.verticalNavigator),
      navigatorOnLeft: store.get(ReaderAndroidKeys.verticalNavigatorOnLeft),
      navigatorHeight: store.get(ReaderAndroidKeys.verticalNavigatorHeight).clamp(20, 100),
      showReadingMode: store.get(ReaderAndroidKeys.showReadingMode),
      showPagePill: store.get(ReaderAndroidKeys.showPagePill),
      hideThreshold: HideThreshold.fromStored(store.get(ReaderAndroidKeys.hideThreshold)),
      flash: store.get(ReaderAndroidKeys.flash),
      flashDuration: store.get(ReaderAndroidKeys.flashDuration).clamp(20, 2000),
      flashInterval: store.get(ReaderAndroidKeys.flashInterval).clamp(1, 20),
      flashColor: FlashColor.fromStored(store.get(ReaderAndroidKeys.flashColor)),
      drawUnderCutout: store.get(ReaderAndroidKeys.drawUnderCutout),
      webtoonDoubleTapZoom: store.get(ReaderAndroidKeys.webtoonDoubleTapZoom),
      skipRead: store.get(ReaderAndroidKeys.skipRead),
      skipFiltered: store.get(ReaderAndroidKeys.skipFiltered),
      skipDuplicate: store.get(ReaderAndroidKeys.skipDuplicate),
      dualPageSplit: store.get(ReaderAndroidKeys.dualPageSplit),
      dualPageInvert: store.get(ReaderAndroidKeys.dualPageInvert),
      volumeKeys: store.get(ReaderAndroidKeys.volumeKeys),
      volumeKeysInverted: store.get(ReaderAndroidKeys.volumeKeysInverted),
      pageTransitions: store.get(ReaderAndroidKeys.pageTransitions),
      folderPerManga: store.get(ReaderAndroidKeys.folderPerManga),
      disallowNonAscii: store.get(ReaderAndroidKeys.disallowNonAscii),
      fullscreen: store.get(ReaderAndroidKeys.fullscreen),
      alwaysShowChapterTransition: store.get(ReaderAndroidKeys.alwaysShowChapterTransition),
      loadAheadOnlyOverWifi: store.get(ReaderAndroidKeys.loadAheadOnlyOverWifi),
      dualPageRotate: store.get(ReaderAndroidKeys.dualPageRotate),
      dualPageRotateInvert: store.get(ReaderAndroidKeys.dualPageRotateInvert),
      dualPageSplitWebtoon: store.get(ReaderAndroidKeys.dualPageSplitWebtoon),
      dualPageInvertWebtoon: store.get(ReaderAndroidKeys.dualPageInvertWebtoon),
      dualPageRotateWebtoon: store.get(ReaderAndroidKeys.dualPageRotateWebtoon),
      dualPageRotateInvertWebtoon: store.get(ReaderAndroidKeys.dualPageRotateInvertWebtoon),
      webtoonDisableZoomOut: store.get(ReaderAndroidKeys.webtoonDisableZoomOut),
      invertTappingWebtoon: store.get(ReaderAndroidKeys.invertTappingWebtoon),
    );
  }

  Future<void> save(SettingsStore store, ReaderAndroidOptions old) async {
    Future<void> put<T extends Object>(SettingKey<T> key, T value, T before) async {
      if (value is List ? value.join(',') != (before as List).join(',') : value != before) await store.set(key, value);
    }

    await put(ReaderAndroidKeys.landscapeZoom, landscapeZoom, old.landscapeZoom);
    await put(ReaderAndroidKeys.verticalNavigator, navigatorModes, old.navigatorModes);
    await put(ReaderAndroidKeys.verticalNavigatorOnLeft, navigatorOnLeft, old.navigatorOnLeft);
    await put(ReaderAndroidKeys.verticalNavigatorHeight, navigatorHeight, old.navigatorHeight);
    await put(ReaderAndroidKeys.showReadingMode, showReadingMode, old.showReadingMode);
    await put(ReaderAndroidKeys.showPagePill, showPagePill, old.showPagePill);
    await put(ReaderAndroidKeys.hideThreshold, hideThreshold.stored, old.hideThreshold.stored);
    await put(ReaderAndroidKeys.flash, flash, old.flash);
    await put(ReaderAndroidKeys.flashDuration, flashDuration, old.flashDuration);
    await put(ReaderAndroidKeys.flashInterval, flashInterval, old.flashInterval);
    await put(ReaderAndroidKeys.flashColor, flashColor.stored, old.flashColor.stored);
    await put(ReaderAndroidKeys.drawUnderCutout, drawUnderCutout, old.drawUnderCutout);
    await put(ReaderAndroidKeys.webtoonDoubleTapZoom, webtoonDoubleTapZoom, old.webtoonDoubleTapZoom);
    await put(ReaderAndroidKeys.skipRead, skipRead, old.skipRead);
    await put(ReaderAndroidKeys.skipFiltered, skipFiltered, old.skipFiltered);
    await put(ReaderAndroidKeys.skipDuplicate, skipDuplicate, old.skipDuplicate);
    await put(ReaderAndroidKeys.dualPageSplit, dualPageSplit, old.dualPageSplit);
    await put(ReaderAndroidKeys.dualPageInvert, dualPageInvert, old.dualPageInvert);
    await put(ReaderAndroidKeys.volumeKeys, volumeKeys, old.volumeKeys);
    await put(ReaderAndroidKeys.volumeKeysInverted, volumeKeysInverted, old.volumeKeysInverted);
    await put(ReaderAndroidKeys.pageTransitions, pageTransitions, old.pageTransitions);
    await put(ReaderAndroidKeys.folderPerManga, folderPerManga, old.folderPerManga);
    await put(ReaderAndroidKeys.disallowNonAscii, disallowNonAscii, old.disallowNonAscii);
    await put(ReaderAndroidKeys.fullscreen, fullscreen, old.fullscreen);
    await put(ReaderAndroidKeys.alwaysShowChapterTransition, alwaysShowChapterTransition, old.alwaysShowChapterTransition);
    await put(ReaderAndroidKeys.loadAheadOnlyOverWifi, loadAheadOnlyOverWifi, old.loadAheadOnlyOverWifi);
    await put(ReaderAndroidKeys.dualPageRotate, dualPageRotate, old.dualPageRotate);
    await put(ReaderAndroidKeys.dualPageRotateInvert, dualPageRotateInvert, old.dualPageRotateInvert);
    await put(ReaderAndroidKeys.dualPageSplitWebtoon, dualPageSplitWebtoon, old.dualPageSplitWebtoon);
    await put(ReaderAndroidKeys.dualPageInvertWebtoon, dualPageInvertWebtoon, old.dualPageInvertWebtoon);
    await put(ReaderAndroidKeys.dualPageRotateWebtoon, dualPageRotateWebtoon, old.dualPageRotateWebtoon);
    await put(ReaderAndroidKeys.dualPageRotateInvertWebtoon, dualPageRotateInvertWebtoon, old.dualPageRotateInvertWebtoon);
    await put(ReaderAndroidKeys.webtoonDisableZoomOut, webtoonDisableZoomOut, old.webtoonDisableZoomOut);
    await put(ReaderAndroidKeys.invertTappingWebtoon, invertTappingWebtoon, old.invertTappingWebtoon);
  }

  ReaderAndroidOptions copyWith({
    bool? landscapeZoom,
    List<String>? navigatorModes,
    bool? navigatorOnLeft,
    int? navigatorHeight,
    bool? showReadingMode,
    bool? showPagePill,
    HideThreshold? hideThreshold,
    bool? flash,
    int? flashDuration,
    int? flashInterval,
    FlashColor? flashColor,
    bool? drawUnderCutout,
    bool? webtoonDoubleTapZoom,
    bool? skipRead,
    bool? skipFiltered,
    bool? skipDuplicate,
    bool? dualPageSplit,
    bool? dualPageInvert,
    bool? volumeKeys,
    bool? volumeKeysInverted,
    bool? pageTransitions,
    bool? folderPerManga,
    bool? disallowNonAscii,
    bool? fullscreen,
    bool? alwaysShowChapterTransition,
    bool? loadAheadOnlyOverWifi,
    bool? dualPageRotate,
    bool? dualPageRotateInvert,
    bool? dualPageSplitWebtoon,
    bool? dualPageInvertWebtoon,
    bool? dualPageRotateWebtoon,
    bool? dualPageRotateInvertWebtoon,
    bool? webtoonDisableZoomOut,
    String? invertTappingWebtoon,
  }) =>
      ReaderAndroidOptions(
        landscapeZoom: landscapeZoom ?? this.landscapeZoom,
        navigatorModes: navigatorModes ?? this.navigatorModes,
        navigatorOnLeft: navigatorOnLeft ?? this.navigatorOnLeft,
        navigatorHeight: navigatorHeight ?? this.navigatorHeight,
        showReadingMode: showReadingMode ?? this.showReadingMode,
        showPagePill: showPagePill ?? this.showPagePill,
        hideThreshold: hideThreshold ?? this.hideThreshold,
        flash: flash ?? this.flash,
        flashDuration: flashDuration ?? this.flashDuration,
        flashInterval: flashInterval ?? this.flashInterval,
        flashColor: flashColor ?? this.flashColor,
        drawUnderCutout: drawUnderCutout ?? this.drawUnderCutout,
        webtoonDoubleTapZoom: webtoonDoubleTapZoom ?? this.webtoonDoubleTapZoom,
        skipRead: skipRead ?? this.skipRead,
        skipFiltered: skipFiltered ?? this.skipFiltered,
        skipDuplicate: skipDuplicate ?? this.skipDuplicate,
        dualPageSplit: dualPageSplit ?? this.dualPageSplit,
        dualPageInvert: dualPageInvert ?? this.dualPageInvert,
        volumeKeys: volumeKeys ?? this.volumeKeys,
        volumeKeysInverted: volumeKeysInverted ?? this.volumeKeysInverted,
        pageTransitions: pageTransitions ?? this.pageTransitions,
        folderPerManga: folderPerManga ?? this.folderPerManga,
        disallowNonAscii: disallowNonAscii ?? this.disallowNonAscii,
        fullscreen: fullscreen ?? this.fullscreen,
        alwaysShowChapterTransition: alwaysShowChapterTransition ?? this.alwaysShowChapterTransition,
        loadAheadOnlyOverWifi: loadAheadOnlyOverWifi ?? this.loadAheadOnlyOverWifi,
        dualPageRotate: dualPageRotate ?? this.dualPageRotate,
        dualPageRotateInvert: dualPageRotateInvert ?? this.dualPageRotateInvert,
        dualPageSplitWebtoon: dualPageSplitWebtoon ?? this.dualPageSplitWebtoon,
        dualPageInvertWebtoon: dualPageInvertWebtoon ?? this.dualPageInvertWebtoon,
        dualPageRotateWebtoon: dualPageRotateWebtoon ?? this.dualPageRotateWebtoon,
        dualPageRotateInvertWebtoon: dualPageRotateInvertWebtoon ?? this.dualPageRotateInvertWebtoon,
        webtoonDisableZoomOut: webtoonDisableZoomOut ?? this.webtoonDisableZoomOut,
        invertTappingWebtoon: invertTappingWebtoon ?? this.invertTappingWebtoon,
      );
}

class ReaderAndroidOptionsNotifier extends Notifier<ReaderAndroidOptions> {
  @override
  ReaderAndroidOptions build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const ReaderAndroidOptions();
    final subscription = store.changes.listen((name) {
      if (ReaderAndroidKeys.all.any((k) => k.name == name)) state = ReaderAndroidOptions.load(store);
    });
    ref.onDispose(subscription.cancel);
    return ReaderAndroidOptions.load(store);
  }

  Future<void> update(ReaderAndroidOptions Function(ReaderAndroidOptions current) change) async {
    final old = state;
    state = change(old);
    final store = ref.read(settingsStoreProvider).value;
    if (store != null) await state.save(store, old);
  }
}

final readerAndroidOptionsProvider =
    NotifierProvider<ReaderAndroidOptionsNotifier, ReaderAndroidOptions>(ReaderAndroidOptionsNotifier.new);

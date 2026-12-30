import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import 'reader_android_options.dart';

/// The Android app's reader options as a settings group (Android only: iOS has none of these).
List<Widget> readerAndroidSections(BuildContext context, WidgetRef ref, {bool force = false}) {
  if (!Platform.isAndroid && !force) return const [];
  final o = ref.watch(readerAndroidOptionsProvider);
  final update = ref.read(readerAndroidOptionsProvider.notifier).update;
  final l10n = context.l10n;
  return [
    SettingsGroup(header: l10n.readerAndroidHeader, footer: l10n.readerAndroidFooter, hasLeading: false, children: [
      SettingsSwitchRow(title: l10n.readerFullscreen, value: o.fullscreen, onChanged: (v) => update((s) => s.copyWith(fullscreen: v))),
      if (o.fullscreen)
        SettingsSwitchRow(title: l10n.readerDrawUnderCutout, value: o.drawUnderCutout, onChanged: (v) => update((s) => s.copyWith(drawUnderCutout: v))),
      SettingsSwitchRow(title: l10n.readerLandscapeZoom, value: o.landscapeZoom, onChanged: (v) => update((s) => s.copyWith(landscapeZoom: v))),
      SettingsSwitchRow(title: l10n.readerPageTransitions, value: o.pageTransitions, onChanged: (v) => update((s) => s.copyWith(pageTransitions: v))),
      SettingsSwitchRow(title: l10n.readerShowReadingMode, value: o.showReadingMode, onChanged: (v) => update((s) => s.copyWith(showReadingMode: v))),
      SettingsSwitchRow(title: l10n.readerShowPagePill, value: o.showPagePill, onChanged: (v) => update((s) => s.copyWith(showPagePill: v))),
      SettingsPickerRow<HideThreshold>(
        title: l10n.readerHideThreshold,
        value: o.hideThreshold,
        options: [
          (HideThreshold.highest, l10n.readerHideThresholdHighest),
          (HideThreshold.high, l10n.readerHideThresholdHigh),
          (HideThreshold.low, l10n.readerHideThresholdLow),
          (HideThreshold.lowest, l10n.readerHideThresholdLowest),
        ],
        onChanged: (v) => update((s) => s.copyWith(hideThreshold: v)),
      ),
      SettingsSwitchRow(title: l10n.readerAlwaysShowChapterTransition, value: o.alwaysShowChapterTransition, onChanged: (v) => update((s) => s.copyWith(alwaysShowChapterTransition: v))),
      SettingsSwitchRow(title: l10n.readerLoadAheadOnlyOverWifi, subtitle: l10n.readerLoadAheadOnlyOverWifiSummary, value: o.loadAheadOnlyOverWifi, onChanged: (v) => update((s) => s.copyWith(loadAheadOnlyOverWifi: v))),
      SettingsSwitchRow(title: l10n.readerVolumeKeys, value: o.volumeKeys, onChanged: (v) => update((s) => s.copyWith(volumeKeys: v))),
      if (o.volumeKeys)
        SettingsSwitchRow(title: l10n.readerVolumeKeysInverted, value: o.volumeKeysInverted, onChanged: (v) => update((s) => s.copyWith(volumeKeysInverted: v))),
    ]),
    SettingsGroup(hasLeading: false, children: [
      SettingsPickerRow<NavigatorModes>(
        title: l10n.readerVerticalNavigator,
        value: o.navigatorChoice,
        options: [
          (NavigatorModes.off, l10n.readerVerticalNavigatorOff),
          (NavigatorModes.paged, l10n.readerVerticalNavigatorPaged),
          (NavigatorModes.strip, l10n.readerVerticalNavigatorStrip),
          (NavigatorModes.all, l10n.readerVerticalNavigatorAll),
        ],
        onChanged: (v) => update((s) => s.copyWith(navigatorModes: ReaderAndroidOptions.namesFor(v))),
      ),
      if (o.navigatorChoice != NavigatorModes.off) ...[
        SettingsSwitchRow(title: l10n.readerVerticalNavigatorOnLeft, value: o.navigatorOnLeft, onChanged: (v) => update((s) => s.copyWith(navigatorOnLeft: v))),
        SettingsStepperRow(
          title: l10n.readerVerticalNavigatorHeight(o.navigatorHeight),
          value: o.navigatorHeight,
          min: 20,
          max: 100,
          step: 5,
          onChanged: (v) => update((s) => s.copyWith(navigatorHeight: v)),
        ),
      ],
    ]),
    SettingsGroup(hasLeading: false, children: [
      SettingsSwitchRow(title: l10n.readerFlash, value: o.flash, onChanged: (v) => update((s) => s.copyWith(flash: v))),
      if (o.flash) ...[
        SettingsStepperRow(
          title: l10n.readerFlashDuration(o.flashDuration),
          value: o.flashDuration,
          min: 20,
          max: 2000,
          step: 20,
          onChanged: (v) => update((s) => s.copyWith(flashDuration: v)),
        ),
        SettingsStepperRow(
          title: l10n.readerFlashInterval(o.flashInterval),
          value: o.flashInterval,
          min: 1,
          max: 20,
          onChanged: (v) => update((s) => s.copyWith(flashInterval: v)),
        ),
        SettingsPickerRow<FlashColor>(
          title: l10n.readerFlashColor,
          value: o.flashColor,
          options: [
            (FlashColor.black, l10n.readerFlashBlack),
            (FlashColor.white, l10n.readerFlashWhite),
            (FlashColor.whiteBlack, l10n.readerFlashWhiteBlack),
          ],
          onChanged: (v) => update((s) => s.copyWith(flashColor: v)),
        ),
      ],
    ]),
    SettingsGroup(hasLeading: false, children: [
      SettingsSwitchRow(title: l10n.readerSkipRead, value: o.skipRead, onChanged: (v) => update((s) => s.copyWith(skipRead: v))),
      SettingsSwitchRow(title: l10n.readerSkipFiltered, value: o.skipFiltered, onChanged: (v) => update((s) => s.copyWith(skipFiltered: v))),
      SettingsSwitchRow(title: l10n.readerSkipDuplicate, value: o.skipDuplicate, onChanged: (v) => update((s) => s.copyWith(skipDuplicate: v))),
      SettingsSwitchRow(title: l10n.readerDualPageSplit, value: o.dualPageSplit, onChanged: (v) => update((s) => s.copyWith(dualPageSplit: v))),
      if (o.dualPageSplit)
        SettingsSwitchRow(title: l10n.readerDualPageInvert, value: o.dualPageInvert, onChanged: (v) => update((s) => s.copyWith(dualPageInvert: v))),
      SettingsSwitchRow(title: l10n.readerRotateWide, value: o.dualPageRotate, onChanged: (v) => update((s) => s.copyWith(dualPageRotate: v))),
      if (o.dualPageRotate)
        SettingsSwitchRow(title: l10n.readerRotateWideInvert, value: o.dualPageRotateInvert, onChanged: (v) => update((s) => s.copyWith(dualPageRotateInvert: v))),
      SettingsSwitchRow(title: l10n.readerFolderPerManga, value: o.folderPerManga, onChanged: (v) => update((s) => s.copyWith(folderPerManga: v))),
      SettingsSwitchRow(title: l10n.readerDisallowNonAscii, value: o.disallowNonAscii, onChanged: (v) => update((s) => s.copyWith(disallowNonAscii: v))),
    ]),
    SettingsGroup(header: l10n.readerLongStripHeader, hasLeading: false, children: [
      SettingsSwitchRow(title: l10n.readerDualPageSplit, value: o.dualPageSplitWebtoon, onChanged: (v) => update((s) => s.copyWith(dualPageSplitWebtoon: v))),
      if (o.dualPageSplitWebtoon)
        SettingsSwitchRow(title: l10n.readerDualPageInvert, value: o.dualPageInvertWebtoon, onChanged: (v) => update((s) => s.copyWith(dualPageInvertWebtoon: v))),
      SettingsSwitchRow(title: l10n.readerRotateWide, value: o.dualPageRotateWebtoon, onChanged: (v) => update((s) => s.copyWith(dualPageRotateWebtoon: v))),
      if (o.dualPageRotateWebtoon)
        SettingsSwitchRow(title: l10n.readerRotateWideInvert, value: o.dualPageRotateInvertWebtoon, onChanged: (v) => update((s) => s.copyWith(dualPageRotateInvertWebtoon: v))),
      SettingsSwitchRow(title: l10n.readerWebtoonDoubleTapZoom, value: o.webtoonDoubleTapZoom, onChanged: (v) => update((s) => s.copyWith(webtoonDoubleTapZoom: v))),
      SettingsSwitchRow(title: l10n.readerWebtoonDisableZoomOut, value: o.webtoonDisableZoomOut, onChanged: (v) => update((s) => s.copyWith(webtoonDisableZoomOut: v))),
    ]),
  ];
}

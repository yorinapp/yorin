import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../browse/browse_prefs.dart';
import '../habits/habit_settings.dart';
import 'settings_format.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// J2K's General settings, plus the tab bar's optional Search tab (iOS `GeneralSettingsView`).
class GeneralSettingsScreen extends ConsumerWidget {
  const GeneralSettingsScreen({super.key});

  /// `starting_tab`: 0 Library, 1 Recents, 2 Browse, 3 Search (iOS `RootView.Tab.startable`, filtered by the
  /// visible tabs: Search only while the Search tab shows).
  static List<PickerOption<int>> startingScreens({required bool showSearch, L10n? l10n}) {
    final s = l10n ?? currentL10n();
    return [
      (0, s.settingsTabLibrary),
      (1, s.settingsTabRecents),
      (2, s.settingsTabBrowse),
      if (showSearch) (3, s.settingsTabSearch),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeReady = ref.watch(settingsStoreProvider).hasValue;
    final startingTab = ref.watch(intSettingProvider(SettingKeys.startingTab));
    final showSearch = ref.watch(boolSettingProvider(AppSettingKeys.showSearchTab));
    final dateFormat = ref.watch(stringSettingProvider(SettingKeys.dateFormat));
    final haptics = ref.watch(boolSettingProvider(AppSettingKeys.haptics));
    final incognito = ref.watch(boolSettingProvider(SettingKeys.incognitoMode));
    final habits = ref.watch(habitSettingsProvider);
    final now = DateTime.now();
    final l10n = context.l10n;

    return SettingsPage(
      title: l10n.settingsSectionGeneral,
      children: [
        SettingsGroup(
          header: l10n.settingsGeneralNavigationHeader,
          hasLeading: false,
          children: [
            SettingsPickerRow<int>(
              title: l10n.settingsGeneralStartingScreen,
              value: startingTab,
              options: startingScreens(showSearch: showSearch, l10n: l10n),
              onChanged: (v) => ref.read(intSettingProvider(SettingKeys.startingTab).notifier).set(v),
            ),
            SettingsSwitchRow(
              title: l10n.settingsGeneralSearchTab,
              subtitle: l10n.settingsGeneralSearchTabSubtitle,
              toggleLabel: true,
              value: showSearch,
              onChanged: storeReady
                  ? (on) => ref.read(boolSettingProvider(AppSettingKeys.showSearchTab).notifier).set(on)
                  : null,
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsGeneralDatesHeader,
          hasLeading: false,
          children: [
            SettingsPickerRow<String>(
              title: l10n.settingsGeneralDateFormat,
              value: dateFormat,
              options: [for (final f in dateFormats) (f, f.isEmpty ? l10n.settingsDefault : formattedDate(now, f))],
              onChanged: (v) => ref.read(stringSettingProvider(SettingKeys.dateFormat).notifier).set(v),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsGeneralFeedbackHeader,
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsGeneralHaptics,
              subtitle: l10n.settingsGeneralHapticsSubtitle,
              toggleLabel: true,
              value: haptics,
              onChanged: storeReady ? (on) => ref.read(boolSettingProvider(AppSettingKeys.haptics).notifier).set(on) : null,
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsGeneralPickUpAgain,
              subtitle: l10n.settingsGeneralPickUpAgainSubtitle,
              toggleLabel: true,
              value: habits.pickUpAgain,
              onChanged: (on) => ref.read(habitSettingsProvider.notifier).setPickUpAgain(on),
            ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: l10n.settingsIncognitoMode,
              subtitle: l10n.settingsIncognitoSubtitle,
              toggleLabel: true,
              value: incognito,
              onChanged: storeReady
                  ? (on) => ref.read(boolSettingProvider(SettingKeys.incognitoMode).notifier).set(on)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

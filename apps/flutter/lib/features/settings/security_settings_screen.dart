import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

import '../../app/services/app_lock.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../browse/browse_prefs.dart';
import 'settings_providers.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

/// J2K's Security settings (iOS `SecuritySettingsView`): the app lock and the app switcher cover. The lock itself
/// is `app/services/app_lock.dart`.
class SecuritySettingsScreen extends ConsumerWidget {
  const SecuritySettingsScreen({super.key});

  static List<PickerOption<int>> lockAfterChoices(L10n l10n) => [
    (0, l10n.settingsSecurityAlways),
    for (final minutes in const [1, 2, 5, 10]) (minutes, l10n.settingsSecurityAfterMinutes(minutes)),
    (-1, l10n.settingsSecurityOnlyOnLaunch),
  ];

  static List<PickerOption<SecureScreenMode>> secureScreenChoices(L10n l10n) => [
    (SecureScreenMode.always, l10n.settingsSecurityAlways),
    (SecureScreenMode.incognito, l10n.settingsSecurityInIncognito),
    (SecureScreenMode.never, l10n.settingsSecurityNever),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(settingsStoreProvider).hasValue;
    final useBiometrics = ref.watch(boolSettingProvider(SettingKeys.useBiometrics));
    final lockAfter = ref.watch(intSettingProvider(SettingKeys.lockAfter));
    final secure = SecureScreenMode.parse(ref.watch(stringSettingProvider(SettingKeys.secureScreen)));
    final incognito = ref.watch(boolSettingProvider(SettingKeys.incognitoMode));
    final l10n = context.l10n;
    final apple = defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;

    // iOS: a plain `Toggle` bound to `preferences.useBiometrics`; turning it on asks for nothing.
    Future<void> setUseBiometrics(bool on) => ref.read(boolSettingProvider(SettingKeys.useBiometrics).notifier).set(on);

    return SettingsPage(
      title: l10n.settingsSectionSecurity,
      children: [
        SettingsGroup(
          hasLeading: false,
          footer: apple ? l10n.settingsSecurityFooterApple : l10n.settingsSecurityFooterOther,
          children: [
            SettingsSwitchRow(title: l10n.settingsSecurityRequireUnlock, value: useBiometrics, onChanged: ready ? setUseBiometrics : null),
            if (useBiometrics)
              SettingsPickerRow<int>(
                title: l10n.settingsSecurityLockWhenIdle,
                value: lockAfter,
                options: lockAfterChoices(l10n),
                onChanged: (v) => ref.read(intSettingProvider(SettingKeys.lockAfter).notifier).set(v),
              ),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          footer: l10n.settingsSecurityHideFooter,
          children: [
            SettingsPickerRow<SecureScreenMode>(
              title: l10n.settingsSecurityHideAppContents,
              value: secure,
              options: secureScreenChoices(l10n),
              onChanged: (v) => ref.read(stringSettingProvider(SettingKeys.secureScreen).notifier).set(v.rawValue),
            ),
          ],
        ),
        if (!apple)
          SettingsGroup(
            hasLeading: false,
            children: [
              SettingsSwitchRow(
                title: l10n.notifyHideContent,
                subtitle: l10n.notifyHideContentInfo,
                value: ref.watch(boolSettingProvider(SettingKeys.hideNotificationContent)),
                onChanged: ready ? (on) => ref.read(boolSettingProvider(SettingKeys.hideNotificationContent).notifier).set(on) : null,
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
              onChanged: ready ? (on) => ref.read(boolSettingProvider(SettingKeys.incognitoMode).notifier).set(on) : null,
            ),
          ],
        ),
      ],
    );
  }
}

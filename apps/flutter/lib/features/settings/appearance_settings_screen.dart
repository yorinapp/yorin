import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import 'app_icon.dart';
import 'platform_screens.dart';
import 'settings_providers.dart' show appInfoProvider, stringSettingProvider;
import 'settings_destinations.dart';
import 'tab_bar_style.dart';
import 'glass_effects.dart';
import 'settings_keys.dart';
import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import 'widgets/theme_grid.dart';
import '../../l10n/l10n.dart';

/// J2K's Appearance settings as iOS has them (`AppearanceSettingsView`): night mode, separate light and dark
/// themes, pure black dark mode, and the title pages.
class AppearanceSettingsScreen extends ConsumerWidget {
  const AppearanceSettingsScreen({super.key});

  /// The night mode titles of `AppPreferences.NightMode`.
  static Map<NightMode, String> nightModeTitles(L10n l10n) => {
    NightMode.system: l10n.settingsAppearanceFollowSystem,
    NightMode.light: l10n.settingsAppearanceLight,
    NightMode.dark: l10n.settingsAppearanceDark,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsProvider);
    final l10n = context.l10n;
    void update(ThemeSettings Function(ThemeSettings) change) =>
        ref.read(themeSettingsProvider.notifier).update(change);

    return SettingsPage(
      title: l10n.settingsSectionAppearance,
      children: [
        _NightModePicker(
          value: settings.nightMode,
          onChanged: (mode) => update((s) => s.copyWith(nightMode: mode)),
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsValueRow(
              title: l10n.settingsLanguageTitle,
              value: _languageName(l10n, ref.watch(stringSettingProvider(AppSettingKeys.appLanguage))),
              onTap: () => pushSettingsPage(context, l10n.settingsLanguageTitle, const AppLanguageScreen()),
            ),
          ],
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsGroup(
            hasLeading: false,
            children: [
              SettingsPickerRow<String>(
                title: l10n.settingsAppearanceTabletUi,
                value: ref.watch(stringSettingProvider(AppSettingKeys.tabletUiMode)),
                options: [
                  ('AUTOMATIC', l10n.settingsAppearanceTabletAutomatic),
                  ('ALWAYS', l10n.settingsAppearanceTabletAlways),
                  ('LANDSCAPE', l10n.settingsAppearanceTabletLandscape),
                  ('NEVER', l10n.settingsAppearanceTabletNever),
                ],
                onChanged: (value) => ref.read(stringSettingProvider(AppSettingKeys.tabletUiMode).notifier).set(value),
              ),
            ],
          ),
        SettingsGroup(
          header: l10n.settingsAppearanceLightTheme,
          hasLeading: false,
          children: [
            ThemeGrid(
              dark: false,
              selection: settings.theme,
              onSelect: (theme) => update((s) => s.copyWith(theme: theme)),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.settingsAppearanceDarkTheme,
          footer: l10n.settingsAppearanceDarkThemeFooter,
          hasLeading: false,
          children: [
            ThemeGrid(
              dark: true,
              selection: settings.darkTheme,
              onSelect: (theme) => update((s) => s.copyWith(darkTheme: theme)),
            ),
            SettingsSwitchRow(
              title: l10n.settingsAppearancePureBlack,
              value: settings.amoled,
              onChanged: (on) => update((s) => s.copyWith(amoled: on)),
            ),
          ],
        ),
        SettingsGroup(
          footer: l10n.settingsAppearanceTabBarFooter,
          hasLeading: false,
          children: [
            SettingsPickerRow<TabBarStyle>(
              title: l10n.settingsAppearanceTabBar,
              value: ref.watch(tabBarStyleProvider),
              options: [for (final style in TabBarStyle.values) (style, style.titleIn(l10n))],
              onChanged: (style) => setTabBarStyle(ref, style),
            ),
            SettingsPickerRow<TabBarIcons>(
              title: l10n.settingsAppearanceTabIcons,
              value: ref.watch(tabBarIconsProvider),
              options: [for (final icons in TabBarIcons.values) (icons, icons.titleIn(l10n))],
              onChanged: (icons) => setTabBarIcons(ref, icons),
            ),
          ],
        ),
        if (glassEffectsConfigurable)
          SettingsGroup(
            footer: l10n.settingsAppearanceGlassEffectsFooter,
            hasLeading: false,
            children: [
              SettingsSwitchRow(
                title: l10n.settingsAppearanceGlassEffects,
                value: ref.watch(glassEffectsProvider),
                onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.glassEffects).notifier).set(on),
              ),
              if (!ref.watch(glassEffectsProvider))
                SettingsPickerRow<String>(
                  title: l10n.settingsAppearanceGlassOff,
                  value: ref.watch(stringSettingProvider(AppSettingKeys.glassOffStyle)),
                  options: [('solid', l10n.settingsAppearanceGlassOffSolid), ('transparent', l10n.settingsAppearanceGlassOffTransparent)],
                  onChanged: (v) => ref.read(stringSettingProvider(AppSettingKeys.glassOffStyle).notifier).set(v),
                ),
            ],
          ),
        SettingsGroup(
          footer: l10n.settingsAppearanceTitlePagesFooter,
          hasLeading: false,
          children: [
            SettingsRow(
              title: l10n.settingsTitlePagesTitle,
              onTap: () => openSettingsDestination(context, ref, SettingsDestination.titlePages),
            ),
          ],
        ),
        // Yorin Nightly has its one icon, no alternates (`!Brand.isNightly`).
        if ((ref.watch(appIconSupportedProvider).value ?? false) && !ref.watch(appInfoProvider).isNightly)
          const SettingsGroup(hasLeading: false, children: [AppIconPicker()]),
      ],
    );
  }
}

/// The segmented night mode picker, on the background rather than in a card, edge to edge of the card's width
/// (`.listRowBackground(Color.clear)` and `.listRowInsets(EdgeInsets())`).
class _NightModePicker extends StatelessWidget {
  const _NightModePicker({required this.value, required this.onChanged});

  final NightMode value;
  final ValueChanged<NightMode> onChanged;

  @override
  Widget build(BuildContext context) => SettingsGroup(
    background: const Color(0x00000000),
    children: [
      SettingsSegmented<NightMode>(
        inset: 0,
        value: value,
        options: [for (final e in AppearanceSettingsScreen.nightModeTitles(context.l10n).entries) (e.key, e.value)],
        onChanged: onChanged,
      ),
    ],
  );
}

String _languageName(L10n l10n, String tag) {
  if (tag.isEmpty) return l10n.settingsLanguageSystem;
  return AppLanguageScreen.nameOf(Locale(tag.split('-').first));
}

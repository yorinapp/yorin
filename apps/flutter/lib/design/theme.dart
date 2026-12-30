import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/settings/settings_providers.dart';
import 'tokens.dart';

/// J2K's night mode setting, as on iOS (`AppPreferences.nightMode`).
enum NightMode { system, light, dark }

@immutable
class ThemeSettings {
  const ThemeSettings({
    this.theme = AppTheme.tachiyomi,
    this.darkTheme = AppTheme.tachiyomi,
    this.nightMode = NightMode.system,
    this.amoled = false,
  });

  final AppTheme theme;
  final AppTheme darkTheme;
  final NightMode nightMode;
  final bool amoled;

  ThemeSettings copyWith({AppTheme? theme, AppTheme? darkTheme, NightMode? nightMode, bool? amoled}) => ThemeSettings(
        theme: theme ?? this.theme,
        darkTheme: darkTheme ?? this.darkTheme,
        nightMode: nightMode ?? this.nightMode,
        amoled: amoled ?? this.amoled,
      );
}

/// Theme settings; persisted by the settings store once it lands (Phase 2).
class ThemeSettingsNotifier extends Notifier<ThemeSettings> {
  @override
  ThemeSettings build() {
    final repository = ref.watch(themeSettingsRepositoryProvider);
    if (repository == null) return const ThemeSettings();
    // A restore or sync that writes a theme key reloads the theme.
    final subscription = repository.changes.listen((_) {
      final loaded = repository.load();
      if (loaded.theme != state.theme ||
          loaded.darkTheme != state.darkTheme ||
          loaded.nightMode != state.nightMode ||
          loaded.amoled != state.amoled) {
        state = loaded;
      }
    });
    ref.onDispose(subscription.cancel);
    return repository.load();
  }

  void update(ThemeSettings Function(ThemeSettings) change) {
    state = change(state);
    ref.read(themeSettingsRepositoryProvider)?.save(state);
  }
}

final themeSettingsProvider = NotifierProvider<ThemeSettingsNotifier, ThemeSettings>(ThemeSettingsNotifier.new);

/// The active palette, available to every widget below [YorinTheme].
class YorinTheme extends InheritedWidget {
  const YorinTheme({super.key, required this.palette, required this.dark, required super.child});

  final Palette palette;
  final bool dark;

  static Palette paletteOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<YorinTheme>()?.palette ?? AppTheme.tachiyomi.palette(dark: false);

  static bool isDark(BuildContext context) => context.dependOnInheritedWidgetOfExactType<YorinTheme>()?.dark ?? false;

  @override
  bool updateShouldNotify(YorinTheme oldWidget) => palette != oldWidget.palette || dark != oldWidget.dark;
}

extension PaletteContext on BuildContext {
  Palette get palette => YorinTheme.paletteOf(this);
  bool get isDark => YorinTheme.isDark(this);
}

/// The Cupertino theme for a palette: the iOS look on every platform (docs/flutter-rewrite.md).
CupertinoThemeData cupertinoTheme(Palette palette, {required bool dark, TargetPlatform? platform}) => CupertinoThemeData(
      brightness: dark ? Brightness.dark : Brightness.light,
      primaryColor: palette.primary,
      primaryContrastingColor: palette.onPrimary,
      scaffoldBackgroundColor: palette.background,
      barBackgroundColor: palette.background.withValues(alpha: 0.92),
      textTheme: yorinTextTheme(palette.primary, platform ?? defaultTargetPlatform),
    );

/// The fonts off Apple platforms: today's iPhone app uses SF Pro (the system font), which may not ship elsewhere, so
/// Android and the rest use Inter (bundled, OFL) with Roboto behind it. Cupertino's iOS tracking stays, so text sets
/// as tightly as on the iPhone.
const uiFontFamily = 'Inter';
const uiFontFallback = ['Inter', 'Roboto'];

bool usesSystemSf(TargetPlatform platform) => platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;

CupertinoTextThemeData yorinTextTheme(Color primary, TargetPlatform platform) {
  final base = CupertinoTextThemeData(primaryColor: primary);
  if (usesSystemSf(platform)) return base;
  TextStyle inter(TextStyle style) => style.copyWith(fontFamily: uiFontFamily, fontFamilyFallback: uiFontFallback);
  return base.copyWith(
    textStyle: inter(base.textStyle),
    actionTextStyle: inter(base.actionTextStyle),
    actionSmallTextStyle: inter(base.actionSmallTextStyle),
    tabLabelTextStyle: inter(base.tabLabelTextStyle),
    navTitleTextStyle: inter(base.navTitleTextStyle),
    navLargeTitleTextStyle: inter(base.navLargeTitleTextStyle),
    navActionTextStyle: inter(base.navActionTextStyle),
    pickerTextStyle: inter(base.pickerTextStyle),
    dateTimePickerTextStyle: inter(base.dateTimePickerTextStyle),
  );
}

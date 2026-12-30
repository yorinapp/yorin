import 'package:flutter/widgets.dart';
import '../l10n/l10n.dart';

/// Yorin's design tokens, ported from the iOS app (the reference look, docs/flutter-rewrite.md):
/// `App/Theme/Brand.swift`, `App/Theme/AppTheme.swift`, `App/Theme/ThemedComponents.swift` and `App/TV/TVTheme.swift`.

/// Brand colours (`YorinColors`, brand/press-kit/colors.md).
abstract final class YorinColors {
  static const primary = Color(0xFF1E1F55);
  static const accent = Color(0xFFFFC27A);
  static const accentDeep = Color(0xFFF2A54E);
  static const night = Color(0xFF0F1030);
  static const light = Color(0xFFF6F1E6);
  static const moon = Color(0xFFF3EAD3);

  /// The Novels mode accent and its text colours (`Color.novelsAccent` and friends on iOS).
  static const novelsAccent = Color(0xFFFFC27A);
  static const novelsOnAccent = Color(0xFF1A1208);
  static const novelsAccentTextLight = Color(0xFF8A5200);
  static const novelsMutedLight = Color(0xFF5C5C63);
  static const novelsMutedDark = Color(0xFFA6A6AE);
  static const novelsErrorLight = Color(0xFFB3261E);
  static const novelsErrorDark = Color(0xFFFF8F87);
}

/// Spacing on the iOS 4-point grid; cards use 16 (`themedCard`).
abstract final class Spacing {
  static const xxs = 2.0;
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

abstract final class Radii {
  static const card = 16.0;
  static const cover = 8.0;
  static const chip = 10.0;
  static const button = 12.0;

  /// The app icon's corner radius as a fraction of its size (Brand.swift).
  static const iconFraction = 0.225;
}

/// Cover aspect ratio (2:3) as on every Yorin grid.
const coverAspectRatio = 2 / 3;

/// tvOS / Android TV 10-foot metrics (TVTheme.swift).
abstract final class TvMetrics {
  static const unit = 8.0;
  static const safeHorizontal = 80.0;
  static const safeVertical = 60.0;
  static const posterWidth = 300.0;
  static const posterHeight = 450.0;
  static const gridColumns = 5;
  static const background = Color(0xFF0C0C10);
  static const surface = Color(0xFF17171D);
  static const raised = Color(0xFF2A2A33);
  static const text = Color(0xFFF2F2F5);
  static const secondaryText = Color(0xFFB9B9C6);
}

/// The colours of one theme in one mode; names follow J2K's theme attributes, as on iOS.
@immutable
class Palette {
  const Palette({
    required this.primary,
    required this.secondary,
    required this.onPrimary,
    required this.background,
    required this.onSurface,
  });

  Palette.hex(int primary, int secondary, int onPrimary, int background, int onSurface)
      : primary = Color(0xFF000000 | primary),
        secondary = Color(0xFF000000 | secondary),
        onPrimary = Color(0xFF000000 | onPrimary),
        background = Color(0xFF000000 | background),
        onSurface = Color(0xFF000000 | onSurface);

  final Color primary;
  final Color secondary;
  final Color onPrimary;
  final Color background;
  final Color onSurface;

  /// A card or sheet surface: the background tinted 7.5% toward the primary colour, like J2K and iOS.
  Color get surface => Color.lerp(background, primary, 0.075)!;

  /// Secondary text: onSurface at 60%, the iOS secondary label's weight.
  Color get secondaryText => onSurface.withValues(alpha: 0.6);

  /// Hairline separators.
  Color get separator => onSurface.withValues(alpha: 0.12);

  Palette copyWith({Color? background}) => Palette(
        primary: primary,
        secondary: secondary,
        onPrimary: onPrimary,
        background: background ?? this.background,
        onSurface: onSurface,
      );

  @override
  bool operator ==(Object other) =>
      other is Palette &&
      other.primary == primary &&
      other.secondary == secondary &&
      other.onPrimary == onPrimary &&
      other.background == background &&
      other.onSurface == onSurface;

  @override
  int get hashCode => Object.hash(primary, secondary, onPrimary, background, onSurface);
}

/// TachiyomiJ2K's themes as the iOS app has them (`AppTheme.swift`); raw values match the iOS `appTheme` preference
/// and the backup's settings, so a restored backup picks the same theme.
enum AppTheme {
  tachiyomi('DEFAULT', 'White', 'Dark'),
  aidoku('AIDOKU', 'Aidoku', 'Aidoku'),
  springAndDusk('SPRING_AND_DUSK', 'Spring blossom', 'Midnight dusk'),
  strawberries('STRAWBERRIES', 'Strawberry daiquiri', 'Chocolate strawberries'),
  tealAndSapphire('TEAL_AND_SAPPHIRE', 'Teal & turquoise', 'Sapphire dusk'),
  lavender('LAVENDER', 'Lavender', 'Violet'),
  tokyoNight('TOKYO_NIGHT', 'Tokyo light', 'Tokyo night'),
  tako('TAKO', 'Tako', 'Tako'),
  blueTako('BLUE_TAKO', 'Blue Tako', 'Blue Tako'),
  yinAndYang('YIN_AND_YANG', 'Yang', 'Yin'),
  lime('LIME', 'Lime time', 'Flat lime'),
  yotsuba('YOTSUBA', 'Yotsuba', 'Yotsuba');

  const AppTheme(this.rawValue, this._lightName, this._darkName);

  final String rawValue;
  final String _lightName;
  final String _darkName;

  /// The light variant's name, in the device's language (Aidoku, Tako and Yotsuba are names and stay as they are).
  String get lightName => _themeName(_lightName);

  /// The dark variant's name, in the device's language.
  String get darkName => _themeName(_darkName);

  static String _themeName(String english) {
    final l10n = currentL10n();
    return switch (english) {
      'White' => l10n.coreThemeWhite,
      'Dark' => l10n.coreThemeDark,
      'Spring blossom' => l10n.coreThemeSpringBlossom,
      'Midnight dusk' => l10n.coreThemeMidnightDusk,
      'Strawberry daiquiri' => l10n.coreThemeStrawberryDaiquiri,
      'Chocolate strawberries' => l10n.coreThemeChocolateStrawberries,
      'Teal & turquoise' => l10n.coreThemeTealTurquoise,
      'Sapphire dusk' => l10n.coreThemeSapphireDusk,
      'Lavender' => l10n.coreThemeLavender,
      'Violet' => l10n.coreThemeViolet,
      'Tokyo light' => l10n.coreThemeTokyoLight,
      'Tokyo night' => l10n.coreThemeTokyoNight,
      'Yang' => l10n.coreThemeYang,
      'Yin' => l10n.coreThemeYin,
      'Lime time' => l10n.coreThemeLimeTime,
      'Flat lime' => l10n.coreThemeFlatLime,
      _ => english,
    };
  }

  static AppTheme fromRaw(String? raw) =>
      AppTheme.values.firstWhere((t) => t.rawValue == raw, orElse: () => AppTheme.tachiyomi);

  /// Yotsuba is light only in J2K.
  bool get hasDarkVariant => this != AppTheme.yotsuba;

  Palette palette({required bool dark, bool amoled = false}) {
    final palette = dark && hasDarkVariant ? _dark : _light;
    return dark && amoled ? palette.copyWith(background: const Color(0xFF000000)) : palette;
  }

  Palette get _light => switch (this) {
        AppTheme.tachiyomi => Palette.hex(0x1C67E9, 0x0D2F68, 0xFFFFFF, 0xF2F2F2, 0x000000),
        AppTheme.aidoku => Palette.hex(0xFF2D55, 0x8C1A30, 0xFFFFFF, 0xF2F2F7, 0x000000),
        AppTheme.springAndDusk => Palette.hex(0xC43C97, 0x4C163A, 0xFFFFFF, 0xF7F4F8, 0x000000),
        AppTheme.strawberries => Palette.hex(0xD52946, 0x68101F, 0xFFFFFF, 0xF2F2F2, 0x000000),
        AppTheme.tealAndSapphire => Palette.hex(0x05B1A4, 0x12524B, 0x000000, 0xE8F2F2, 0x000000),
        AppTheme.lavender => Palette.hex(0x7B46AF, 0x4D2078, 0xEDE2FF, 0xEDE2FF, 0x000000),
        AppTheme.tokyoNight => Palette.hex(0x007197, 0x006A83, 0xFFFFFF, 0xE1E2E7, 0x000000),
        AppTheme.tako => Palette.hex(0x66577E, 0x3F2B49, 0xF3B375, 0xF2EDF7, 0x000000),
        AppTheme.blueTako => Palette.hex(0x2F5FA8, 0x1B3A6B, 0xD6E8FF, 0xEBF0F8, 0x000000),
        AppTheme.yinAndYang => Palette.hex(0x000000, 0x000000, 0xFFFFFF, 0xF2F2F2, 0x000000),
        AppTheme.lime => Palette.hex(0x12803B, 0x065124, 0xFFFFFF, 0xE9EFEB, 0x000000),
        AppTheme.yotsuba => Palette.hex(0xAE3200, 0x4E1E0A, 0xFFFFFF, 0xF2F2F2, 0x000000),
      };

  Palette get _dark => switch (this) {
        AppTheme.tachiyomi => Palette.hex(0x3399FF, 0xCCE5FF, 0x071D39, 0x1C1C1D, 0xFFFFFF),
        AppTheme.aidoku => Palette.hex(0xFF375F, 0xFFB3C1, 0xFFFFFF, 0x000000, 0xFFFFFF),
        AppTheme.springAndDusk => Palette.hex(0xF02475, 0xFFC1DA, 0x370318, 0x16151D, 0xFFFFFF),
        AppTheme.strawberries => Palette.hex(0xCC4444, 0xF9BAB2, 0xFFFFFF, 0x1A1716, 0xFFFFFF),
        AppTheme.tealAndSapphire => Palette.hex(0x589AB8, 0xB5EBFF, 0x02212C, 0x14191B, 0xFFFFFF),
        AppTheme.lavender => Palette.hex(0xA177FF, 0xC3A8FD, 0x111129, 0x111129, 0xFFFFFF),
        AppTheme.tokyoNight => Palette.hex(0x82AAFF, 0xC8F3FF, 0x1B1D2B, 0x222436, 0xFFFFFF),
        AppTheme.tako => Palette.hex(0xF3B375, 0xF4D1AF, 0x242431, 0x21212E, 0xFFFFFF),
        AppTheme.blueTako => Palette.hex(0x6AA8FF, 0xBFDBFF, 0x0B1E3A, 0x1E2332, 0xFFFFFF),
        AppTheme.yinAndYang => Palette.hex(0xFFFFFF, 0xFFFFFF, 0x000000, 0x1C1C1D, 0xFFFFFF),
        AppTheme.lime => Palette.hex(0x7CF7A5, 0xCBFFE0, 0x043314, 0x202125, 0xFFFFFF),
        AppTheme.yotsuba => _light,
      };
}

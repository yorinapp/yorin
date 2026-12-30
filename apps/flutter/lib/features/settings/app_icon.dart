/// The home screen icon picker of Settings › Appearance (iOS `AppIconOption`, `AppIconPicker`). Changing the icon is
/// the platform's: [AppIconPort] is the interface, with `flutter_dynamic_icon_plus` as the plugin that implements it
/// on iOS and Android (alternate icons / activity aliases named as in [AppIconOption.alternateName]).
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import 'settings_keys.dart';
import 'settings_providers.dart';
import '../../l10n/l10n.dart';

enum AppIconOption {
  yorin('Yorin', null, Color(0xFF1E1F55)),
  shiori('Shiori', 'ShioriIcon', Color(0xFFF2A54E)),
  dark('Default', 'AppIcon', Color(0xFF212121)),
  light('Light', 'AppIconLight', Color(0xFFEEEEEE)),
  blue('Blue', 'AppIconBlue', Color(0xFF2979FF)),
  classic('Classic', 'AppIconClassic', Color(0xFF3F51B5));

  const AppIconOption(this.rawValue, this.alternateName, this.fallbackColor);

  final String rawValue;

  /// The icon's name under its preview (Yorin, Shiori and Tachiyomi are names).
  String titleIn(L10n l10n) => switch (this) {
    yorin => 'Yorin',
    shiori => 'Shiori',
    dark => 'Tachiyomi',
    light => l10n.settingsAppIconLight,
    blue => l10n.settingsAppIconBlue,
    classic => l10n.settingsAppIconClassic,
  };

  /// [titleIn] in the device's language.
  String get title => titleIn(currentL10n());

  /// The alternate icon set's name, null for the primary icon.
  final String? alternateName;

  /// Shown while the preview image is not bundled.
  final Color fallbackColor;

  /// `assets/icons/IconPreview<Name>.png`, copied from the iOS asset catalog's `IconPreviews`.
  String get previewAsset => 'assets/icons/IconPreview$rawValue.png';

  static const primary = yorin;

  static AppIconOption fromRaw(String? raw) => values.firstWhere((o) => o.rawValue == raw, orElse: () => primary);

  static AppIconOption fromAlternateName(String? name) =>
      values.firstWhere((o) => o.alternateName == name, orElse: () => primary);
}

/// What the platform does with the icon.
abstract interface class AppIconPort {
  /// Whether the platform lets the app change its icon.
  Future<bool> supportsAlternateIcons();

  /// The icon in use (the alternate name, null for the primary icon).
  Future<String?> currentAlternateName();

  /// Switches to [name] (null: the primary icon). Throws with a message the picker shows.
  Future<void> setAlternateName(String? name);
}

/// No alternate icons: desktop, TV and tests. The picker hides.
class UnsupportedAppIconPort implements AppIconPort {
  const UnsupportedAppIconPort();
  @override
  Future<bool> supportsAlternateIcons() async => false;
  @override
  Future<String?> currentAlternateName() async => null;
  @override
  Future<void> setAlternateName(String? name) async {}
}

final appIconPortProvider = Provider<AppIconPort>((ref) => const UnsupportedAppIconPort());

final appIconSupportedProvider = FutureProvider<bool>((ref) => ref.watch(appIconPortProvider).supportsAlternateIcons());

/// A grid of icon previews; tapping one switches the icon.
class AppIconPicker extends ConsumerStatefulWidget {
  const AppIconPicker({super.key});

  @override
  ConsumerState<AppIconPicker> createState() => _AppIconPickerState();
}

class _AppIconPickerState extends ConsumerState<AppIconPicker> {
  AppIconOption? _selection;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(appIconPortProvider).currentAlternateName().then((name) {
      if (mounted) setState(() => _selection = AppIconOption.fromAlternateName(name));
    });
  }

  Future<void> _select(AppIconOption option) async {
    final previous = _selection ?? AppIconOption.fromRaw(ref.read(stringSettingProvider(AppSettingKeys.appIcon)));
    if (option == previous) return;
    setState(() => _selection = option);
    try {
      await ref.read(appIconPortProvider).setAlternateName(option.alternateName);
      await ref.read(stringSettingProvider(AppSettingKeys.appIcon).notifier).set(option.rawValue);
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) {
        setState(() {
          _selection = previous;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected =
        _selection ?? AppIconOption.fromRaw(ref.watch(stringSettingProvider(AppSettingKeys.appIcon)));
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    // `Color.secondary.opacity(0.3)`.
    final secondaryHairline = secondary.withValues(alpha: secondary.a * 0.3);
    Widget cell(AppIconOption option) {
      final isSelected = option == selected;
      return Semantics(
        button: true,
        selected: isSelected,
        label: context.l10n.settingsAppIconLabel(option.titleIn(context.l10n)),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _select(option),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The 60 pt icon with a 0.5 pt hairline, 3 pt of room, then the selection ring as an overlay.
              Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(13.5),
                      child: SizedBox(
                        width: 60,
                        height: 60,
                        child: Image.asset(
                          option.previewAsset,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: option.fallbackColor,
                            child: Center(
                              child: Text(
                                option.titleIn(context.l10n).substring(0, 1),
                                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Color(0xFFFFFFFF)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 3,
                    top: 3,
                    width: 60,
                    height: 60,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(13.5),
                            side: BorderSide(
                              color: secondaryHairline,
                              width: 0.5,
                              strokeAlign: BorderSide.strokeAlignInside,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: RoundedSuperellipseBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isSelected ? palette.primary : const Color(0x00000000),
                              width: 2.5,
                              strokeAlign: BorderSide.strokeAlignInside,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // `.font(.caption2)`.
              Text(
                option.titleIn(context.l10n),
                style: TextStyle(fontSize: 11, color: isSelected ? palette.primary : CupertinoColors.label.resolveFrom(context)),
              ),
            ],
          ),
        ),
      );
    }

    const options = AppIconOption.values;
    // `LazyVGrid`: three flexible columns 14 pt apart, rows 12 pt apart, each icon centred in its column.
    final rows = <Widget>[
      for (var start = 0; start < options.length; start += 3)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            for (var i = start; i < start + 3; i++)
              Expanded(child: i < options.length ? Center(child: cell(options[i])) : const SizedBox.shrink()),
          ],
        ),
    ];
    // A Form row: the row's insets around a `VStack(alignment: .leading, spacing: 8)`.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // `.font(.subheadline)`, secondary.
          Text(context.l10n.settingsAppIcon, style: TextStyle(fontSize: 15, letterSpacing: -0.23, color: secondary)),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(spacing: 12, children: rows),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: const TextStyle(fontSize: 12, color: CupertinoColors.systemRed)),
            ),
        ],
      ),
    );
  }
}

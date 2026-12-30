import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/db/providers.dart';
import '../../data/downloads/storage_location.dart';
import '../../data/settings/setting_keys.dart';
import '../../design/theme.dart';
import '../../design/widgets/palette_extras.dart';
import '../backup/backup_settings_screen.dart';
import '../browse/browse_prefs.dart';
import '../recents/library_update/update_notifications.dart';
import '../notifications/notification_backend.dart' show NotificationPermission;
import '../notifications/notification_providers.dart' show notificationBackendProvider;
import '../settings/advanced_actions.dart' show androidActionsProvider;
import '../settings/background_schedule.dart';
import '../account/account_settings_screen.dart' show AccountSettingsScreen;
import '../sources/sources_catalog.dart' show SourcesTab;
import '../sources/sources_settings_screen.dart' show SourcesSettingsScreen;
import '../../sources/runtime/aix/aix_sources.dart' show aidokuSourceListsKey;
import '../../design/widgets/ios_type.dart';
import '../settings/settings_format.dart';
import '../settings/app_icon.dart' show AppIconOption;
import '../settings/settings_keys.dart' show AppSettingKeys;
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_icon.dart';
import '../settings/widgets/theme_grid.dart';
import 'onboarding_components.dart';
import '../../design/widgets/page_sheet.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// The page of the sources guide the first-run Sources step can open.
final Uri repositoryHub = Uri.parse('https://github.com/harold0011/ext-index#repository-urls');

// Welcome.

/// The first step: the app's icon over a fan of covers, its name and tagline, and what it does.
class WelcomeStep extends ConsumerStatefulWidget {
  const WelcomeStep({super.key, required this.isCurrent});

  final bool isCurrent;

  @override
  ConsumerState<WelcomeStep> createState() => _WelcomeStepState();
}

class _WelcomeStepState extends ConsumerState<WelcomeStep> with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _appeared = false;

  static List<(IconData, Color, String, String)> _features(L10n l10n) => [
    (CupertinoIcons.compass_fill, CupertinoColors.systemBlue, l10n.coreOnboardingFeatureSourcesTitle, l10n.coreOnboardingFeatureSourcesDetail),
    (CupertinoIcons.collections_solid, CupertinoColors.systemRed, l10n.coreOnboardingFeatureLibraryTitle, l10n.coreOnboardingFeatureLibraryDetail),
    (CupertinoIcons.book_fill, CupertinoColors.systemGreen, l10n.coreOnboardingFeatureReaderTitle, l10n.coreOnboardingFeatureReaderDetail),
  ];

  @override
  void initState() {
    super.initState();
    // MediaQuery may not be read before initState returns: start after the first frame.
    if (widget.isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isCurrent) _start();
      });
    }
  }

  @override
  void didUpdateWidget(WelcomeStep old) {
    super.didUpdateWidget(old);
    if (widget.isCurrent && !old.isCurrent) _start();
    if (!widget.isCurrent) _float.stop();
  }

  void _start() {
    setState(() => _appeared = true);
    if (!MediaQuery.disableAnimationsOf(context)) _float.repeat(reverse: true);
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final info = ref.watch(appInfoProvider);
    final features = _features(context.l10n);
    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(
              children: [
                _WelcomeArt(
                  appeared: _appeared,
                  float: _float,
                  icon: AppIconOption.fromRaw(ref.watch(stringSettingProvider(AppSettingKeys.appIcon))),
                ),
                const SizedBox(height: 30),
                WelcomeReveal(
                  appeared: _appeared,
                  rise: 14,
                  delay: const Duration(milliseconds: 150),
                  child: Column(
                    children: [
                      Text(context.l10n.coreOnboardingWelcomeTo, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500, color: palette.secondaryText)),
                      const SizedBox(height: 6),
                      Semantics(
                        header: true,
                        child: Text(
                          info.name,
                          // `.system(.largeTitle, design: .rounded).weight(.heavy)`.
                          style: TextStyle(
                            fontFamily: roundedSystemFontFamily,
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            color: palette.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(info.tagline, style: TextStyle(fontSize: 20, color: palette.secondaryText)),
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                for (var i = 0; i < features.length; i++)
                  WelcomeReveal(
                    appeared: _appeared,
                    rise: 18,
                    delay: Duration(milliseconds: 350 + i * 120),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SettingsIcon(icon: features[i].$1, color: features[i].$2, size: 36),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(features[i].$3, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface)),
                                const SizedBox(height: 2),
                                Text(features[i].$4, style: TextStyle(fontSize: 15, color: palette.secondaryText)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The app icon in front of four covers that fan out and drift gently.
class _WelcomeArt extends StatelessWidget {
  const _WelcomeArt({required this.appeared, required this.float, required this.icon});

  final bool appeared;
  final Animation<double> float;

  /// The app icon in use (`AppIconOption(alternateName: UIApplication.shared.alternateIconName)`).
  final AppIconOption icon;

  static const _fan = [(-18.0, -96.0, 14.0), (-7.0, -48.0, -10.0), (7.0, 48.0, -10.0), (18.0, 96.0, 14.0)];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final tones = [palette.primary, palette.secondary, palette.primary.withValues(alpha: 0.75), palette.secondary];
    return ExcludeSemantics(
      child: SizedBox(
        height: 180,
        child: AnimatedBuilder(
          animation: float,
          builder: (context, _) => Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < _fan.length; i++)
                AnimatedPositioned(
                  duration: Duration(milliseconds: 800 + i * 60),
                  curve: Curves.elasticOut,
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Transform.translate(
                    offset: Offset(
                      appeared ? _fan[i].$2 : 0,
                      (appeared ? _fan[i].$3 : 0) + (float.value - 0.5) * 10 * (i.isEven ? -1 : 1),
                    ),
                    child: Transform.rotate(
                      angle: (appeared ? _fan[i].$1 : 0) * 3.14159265 / 180,
                      child: Opacity(
                        opacity: appeared ? 1 : 0,
                        child: Center(
                          child: Container(
                            width: 81,
                            height: 118,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [tones[i % 4], tones[(i + 1) % 4].withValues(alpha: 0.85)],
                              ),
                              border: Border.all(color: const Color(0x33FFFFFF), width: 0.5),
                              boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 8, offset: Offset(0, 4))],
                            ),
                            alignment: Alignment.bottomLeft,
                            padding: const EdgeInsets.all(9),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(width: 34, height: 5, decoration: BoxDecoration(color: const Color(0xD9FFFFFF), borderRadius: BorderRadius.circular(3))),
                                const SizedBox(height: 4),
                                Container(width: 24, height: 4, decoration: BoxDecoration(color: const Color(0x80FFFFFF), borderRadius: BorderRadius.circular(3))),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              AnimatedScale(
                scale: appeared ? 1 : 0.6,
                duration: const Duration(milliseconds: 600),
                curve: Curves.elasticOut,
                child: WelcomeIcon(option: icon),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// System, Light and Dark side by side, 10 apart, or stacked on accessibility text sizes (`AnyLayout`).
class _ModeTiles extends StatelessWidget {
  const _ModeTiles({required this.vertical, required this.children});
  final bool vertical;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (vertical) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
      ]);
    }
    return Row(children: [
      for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: children[i])],
    ]);
  }
}

abstract final class ModeTileFill {
  /// SwiftUI's `Color.gradient`: the colour, a little lighter at the top and darker at the bottom.
  static LinearGradient gradient(Color color) {
    final hsl = HSLColor.fromColor(color);
    HSLColor shift(double by) => hsl.withLightness((hsl.lightness + by).clamp(0.0, 1.0));
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [shift(0.06).toColor(), shift(-0.06).toColor()],
    );
  }

  /// `DynamicTypeSize.isAccessibilitySize`: AX1 and up, where body text is 28 points or more (17 at the default).
  static bool isAccessibilitySize(TextScaler scaler) => scaler.scale(17) >= 28;
}

/// The current app icon's preview (`AppIconOption.previewImage`): a continuous corner radius of 0.225 of its side, a
/// white 0.15 hairline and a shadow.
class WelcomeIcon extends StatelessWidget {
  const WelcomeIcon({super.key, required this.option, this.size = 112});
  final AppIconOption option;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(size * 0.225),
      side: const BorderSide(color: Color(0x26FFFFFF), width: 0.5, strokeAlign: BorderSide.strokeAlignInside),
    );
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        shape: shape,
        color: option.fallbackColor,
        shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 10))],
      ),
      foregroundDecoration: ShapeDecoration(shape: shape),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(size * 0.225),
        child: Image.asset(
          option.previewAsset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// The welcome step's entrance: fades in and rises [rise] points with spring timing (`.spring(duration: 0.7,
/// bounce: 0.3)`) after [delay]; with reduce motion only the fade, eased over 0.3 s.
class WelcomeReveal extends StatefulWidget {
  const WelcomeReveal({super.key, required this.appeared, required this.rise, required this.delay, required this.child});
  final bool appeared;
  final double rise;
  final Duration delay;
  final Widget child;

  @override
  State<WelcomeReveal> createState() => _WelcomeRevealState();
}

class _WelcomeRevealState extends State<WelcomeReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    if (widget.appeared) _controller.value = 1;
  }

  @override
  void didUpdateWidget(WelcomeReveal old) {
    super.didUpdateWidget(old);
    if (widget.appeared == old.appeared) return;
    _delay?.cancel();
    if (widget.appeared) {
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      _controller.duration = Duration(milliseconds: reduce ? 300 : 700);
      _delay = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    } else {
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        // A spring with a 0.3 bounce overshoots a little; the opacity stays clamped.
        final moved = reduce ? 1.0 : const _Spring().transform(t);
        return Opacity(
          opacity: (reduce ? Curves.easeOut.transform(t) : t).clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, reduce ? 0 : (1 - moved) * widget.rise), child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// `.spring(duration: 0.7, bounce: 0.3)` as a curve: an underdamped spring settled over the duration.
class _Spring extends Curve {
  const _Spring();

  @override
  double transformInternal(double t) {
    // Damping ratio 1 - bounce = 0.7; the natural frequency puts the settle at t = 1.
    const zeta = 0.7;
    const omega = 2 * math.pi / 0.7;
    final wd = omega * math.sqrt(1 - zeta * zeta);
    final envelope = math.exp(-zeta * omega * t);
    return 1 - envelope * (math.cos(wd * t) + zeta * omega / wd * math.sin(wd * t));
  }
}

// Theme.

/// Light, dark or follow the system, and the theme for the mode in use, applied as they are picked.
class ThemeStep extends ConsumerWidget {
  const ThemeStep({super.key});

  static List<(NightMode, String, IconData)> _modes(L10n l10n) => [
    (NightMode.system, l10n.coreOnboardingModeSystem, CupertinoIcons.circle_lefthalf_fill),
    (NightMode.light, l10n.coreOnboardingModeLight, CupertinoIcons.sun_max_fill),
    (NightMode.dark, l10n.coreOnboardingModeDark, CupertinoIcons.moon_fill),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final settings = ref.watch(themeSettingsProvider);
    final dark = YorinTheme.isDark(context);
    void update(ThemeSettings Function(ThemeSettings) change) => ref.read(themeSettingsProvider.notifier).update(change);
    final l10n = context.l10n;
    return OnboardingPage(
      icon: CupertinoIcons.paintbrush_fill,
      title: l10n.coreOnboardingThemeTitle,
      message: l10n.coreOnboardingThemeMessage,
      children: [
        _ModeTiles(
          // `dynamicTypeSize.isAccessibilitySize`: the tiles stack vertically.
          vertical: ModeTileFill.isAccessibilitySize(MediaQuery.textScalerOf(context)),
          children: [
            for (final (mode, title, icon) in _modes(l10n))
                  Semantics(
                    button: true,
                    selected: settings.nightMode == mode,
                    label: title,
                    child: GestureDetector(
                      onTap: () => update((s) => s.copyWith(nightMode: mode)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        constraints: const BoxConstraints(minHeight: 76),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          // `palette.primary.gradient`: the system's subtle top-to-bottom gradient of the colour.
                          gradient: settings.nightMode == mode ? ModeTileFill.gradient(palette.primary) : null,
                          color: settings.nightMode == mode ? null : palette.card(dark: dark),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 24, color: settings.nightMode == mode ? palette.onPrimary : palette.onSurface),
                            const SizedBox(height: 8),
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: settings.nightMode == mode ? palette.onPrimary : palette.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ],
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Row(
            children: [
              Icon(dark ? CupertinoIcons.moon_fill : CupertinoIcons.sun_max_fill, size: 15, color: palette.secondaryText),
              const SizedBox(width: 6),
              Text(
                dark ? l10n.coreOnboardingDarkTheme : l10n.coreOnboardingLightTheme,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.secondaryText),
              ),
            ],
          ),
        ),
        OnboardingCard(
          child: ThemeGrid(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            dark: dark,
            selection: dark ? settings.darkTheme : settings.theme,
            onSelect: (theme) => update((s) => dark ? s.copyWith(darkTheme: theme) : s.copyWith(theme: theme)),
          ),
        ),
      ],
    );
  }
}

// Sources.

/// No source list is built in: the user pastes the address of an extension repository or source list, on the same
/// Sources page as in Settings.
class SourcesStep extends ConsumerWidget {
  const SourcesStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // iOS: the Aidoku source lists plus the extension repositories.
    final listCount = ref.watch(stringsSettingProvider(aidokuSourceListsKey)).length +
        ref.watch(stringsSettingProvider(SettingKeys.extensionRepositories)).length;
    final info = ref.watch(appInfoProvider);
    final l10n = context.l10n;
    return OnboardingPage(
      icon: CupertinoIcons.compass_fill,
      title: l10n.coreOnboardingSourcesTitle,
      message: l10n.coreOnboardingSourcesMessage(info.name),
      children: [
        OnboardingChoice(
          title: listCount == 0 ? l10n.coreOnboardingAddRepository : l10n.coreOnboardingSourceLists,
          detail: listCount == 0 ? l10n.coreOnboardingNoRepositories : l10n.coreOnboardingListsAdded(listCount),
          icon: CupertinoIcons.plus_circle_fill,
          color: CupertinoColors.systemIndigo,
          // iOS `SettingsSourcesPage(jump: .manga)` in a sheet with Done.
          onTap: () => showOnboardingSheet(
            context,
            l10n.coreOnboardingSourcesSheet,
            (context) => SourcesSettingsScreen(
              jump: SourcesTab.manga,
              onOpenAccount: () => Navigator.of(context).push(
                YorinPageRoute<void>(title: context.l10n.coreYorinAccount, builder: (_) => const AccountSettingsScreen()),
              ),
            ),
          ),
        ),
        if (listCount == 0) ...[
          const SizedBox(height: 12),
          // iOS `FindRepositoriesButton`: a plain borderless subheadline button in the accent.
          Center(
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              onPressed: () => launchUrl(repositoryHub, mode: LaunchMode.externalApplication),
              child: Text(l10n.coreOnboardingFindRepositories, style: IosType.subheadline.copyWith(color: context.palette.primary)),
            ),
          ),
        ],
        // Native Onboarding > Sources: extensions install as apps, which Android needs the user's permission for.
        if (defaultTargetPlatform == TargetPlatform.android) ...[
          const SizedBox(height: 12),
          const _AndroidPermissionChoice(permission: AndroidPermission.installApps),
        ],
        OnboardingFootnote(l10n.coreOnboardingSourcesFootnote),
      ],
    );
  }
}

/// The two system permissions Android's onboarding asks about besides notifications.
enum AndroidPermission { installApps, batteryUsage }

/// A card for an Android permission: checked once granted, tapping opens the system page or prompt, and the state is
/// read again when the app comes back (native `OnboardingSteps`).
class _AndroidPermissionChoice extends ConsumerStatefulWidget {
  const _AndroidPermissionChoice({required this.permission});
  final AndroidPermission permission;

  @override
  ConsumerState<_AndroidPermissionChoice> createState() => _AndroidPermissionChoiceState();
}

class _AndroidPermissionChoiceState extends ConsumerState<_AndroidPermissionChoice> with WidgetsBindingObserver {
  bool _granted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final actions = ref.read(androidActionsProvider);
    final granted = switch (widget.permission) {
      AndroidPermission.installApps => await actions.canInstallPackages(),
      AndroidPermission.batteryUsage => await actions.ignoringBatteryOptimizations(),
    };
    if (mounted) setState(() => _granted = granted);
  }

  Future<void> _tap() async {
    if (_granted) return;
    final actions = ref.read(androidActionsProvider);
    switch (widget.permission) {
      case AndroidPermission.installApps:
        await actions.openInstallSettings();
      case AndroidPermission.batteryUsage:
        await actions.requestIgnoreBatteryOptimizations();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final install = widget.permission == AndroidPermission.installApps;
    return OnboardingChoice(
      title: install ? l10n.coreOnboardingInstallAppsPermission : l10n.coreOnboardingBatteryUsage,
      detail: install ? l10n.coreOnboardingInstallAppsPermissionDetail : l10n.coreOnboardingBatteryUsageDetail,
      icon: install ? CupertinoIcons.arrow_down_circle_fill : CupertinoIcons.battery_full,
      color: install ? CupertinoColors.systemIndigo : CupertinoColors.systemTeal,
      accessory: _granted ? ChoiceAccessory.checked : ChoiceAccessory.unchecked,
      onTap: _tap,
    );
  }
}

/// A page sheet with a Done button, over the flow (`.sheet`).
Future<void> showOnboardingSheet(BuildContext context, String title, WidgetBuilder page) =>
    Navigator.of(context, rootNavigator: true).push(
      pageSheetRoute<void>(
        settings: RouteSettings(name: title),
        (context) => Stack(
          children: [
            page(context),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 4,
              right: 8,
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.l10n.commonDone, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );

// Library.

/// Restore a `.tachibk` backup through the Backup and restore page, or start with an empty library.
class LibraryStep extends ConsumerWidget {
  const LibraryStep({super.key, required this.startFresh});

  final VoidCallback startFresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(libraryProvider).value?.length ?? 0;
    final l10n = context.l10n;
    return OnboardingPage(
      icon: CupertinoIcons.collections_solid,
      title: l10n.coreOnboardingLibraryTitle,
      message: l10n.coreOnboardingLibraryMessage,
      children: [
        OnboardingChoice(
          title: count > 0 ? l10n.coreOnboardingBackupRestored : l10n.coreOnboardingRestoreBackup,
          detail: count > 0 ? l10n.coreOnboardingMangaInLibrary(count) : l10n.coreOnboardingTachibkFile,
          icon: CupertinoIcons.time_solid,
          color: CupertinoColors.systemPurple,
          accessory: count > 0 ? ChoiceAccessory.checked : ChoiceAccessory.chevron,
          onTap: () => showOnboardingSheet(context, l10n.coreOnboardingBackupSheet, (_) => const BackupSettingsScreen()),
        ),
        const SizedBox(height: 12),
        // Android: the storage folder (native Onboarding > Library). Optional here: downloads work from the app's own
        // storage until a folder is chosen.
        if (defaultTargetPlatform == TargetPlatform.android) ...[
          Builder(
            builder: (context) {
              final tree = ref.watch(stringSettingProvider(SettingKeys.androidStorageDir));
              return OnboardingChoice(
                title: l10n.backupStorageLocation,
                detail: tree.isEmpty ? l10n.backupStorageLocationOnboarding : StorageLocation.displayName(tree),
                icon: CupertinoIcons.folder_fill,
                color: CupertinoColors.systemBlue,
                accessory: tree.isEmpty ? ChoiceAccessory.chevron : ChoiceAccessory.checked,
                onTap: () async {
                  try {
                    await chooseStorageLocation(ref);
                  } on PlatformException {
                    // No file picker on this device: the step carries on without a folder.
                  }
                },
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        OnboardingChoice(
          title: l10n.coreOnboardingStartFresh,
          detail: l10n.coreOnboardingStartFreshDetail,
          icon: CupertinoIcons.sparkles,
          color: CupertinoColors.systemPink,
          onTap: startFresh,
        ),
        OnboardingFootnote(l10n.coreOnboardingLibraryFootnote),
      ],
    );
  }
}

// Updates.

enum NotificationAnswer { unknown, granted, denied }

abstract final class NotificationStatusRules {
  /// The step's answer for the system [permission]: allowed and denied as the system says; "not asked" keeps an
  /// earlier denial (iOS' plugin reports a denial as not determined).
  static NotificationAnswer answer(NotificationPermission permission, {required NotificationAnswer previous}) =>
      switch (permission) {
        NotificationPermission.granted => NotificationAnswer.granted,
        NotificationPermission.denied => NotificationAnswer.denied,
        NotificationPermission.notDetermined =>
          previous == NotificationAnswer.denied ? NotificationAnswer.denied : NotificationAnswer.unknown,
      };

  /// `UIApplication.openNotificationSettingsURLString`: the app's notification settings in the Settings app.
  static Uri? settingsUrl(TargetPlatform platform) => switch (platform) {
        TargetPlatform.iOS => Uri.parse('app-settings:notifications'),
        _ => null,
      };
}

/// Notifications for new chapters and how often the library checks for them, both the existing settings.
class UpdatesStep extends ConsumerStatefulWidget {
  const UpdatesStep({super.key});

  @override
  ConsumerState<UpdatesStep> createState() => _UpdatesStepState();
}

class _UpdatesStepState extends ConsumerState<UpdatesStep> with WidgetsBindingObserver {
  NotificationAnswer _answer = NotificationAnswer.unknown;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // `.task { await refreshStatus() }`.
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// `.onChange(of: scenePhase)`: read the permission again whenever the app becomes active (back from Settings).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  /// The system's authorization status. Where the platform can't tell "denied" from "not asked yet", an answer the
  /// user already gave here stands.
  Future<void> _refresh() async {
    final permission = await ref.read(notificationBackendProvider).permission();
    if (!mounted) return;
    setState(() => _answer = NotificationStatusRules.answer(permission, previous: _answer));
  }

  /// Only an undecided permission asks; a denied one opens the app's notification settings.
  Future<void> _tap() async {
    switch (_answer) {
      case NotificationAnswer.unknown:
        setState(() => _asking = true);
        final ok = await ref.read(updateNotifierProvider).requestPermission();
        if (!mounted) return;
        setState(() {
          _answer = ok ? NotificationAnswer.granted : NotificationAnswer.denied;
          _asking = false;
        });
        await _refresh();
      case NotificationAnswer.denied:
        final url = NotificationStatusRules.settingsUrl(defaultTargetPlatform);
        if (url != null) {
          await launchUrl(url, mode: LaunchMode.externalApplication);
        } else if (defaultTargetPlatform == TargetPlatform.android) {
          // Native: a refused request opens the app's notification settings.
          await ref.read(androidActionsProvider).openNotificationSettings();
        }
      case NotificationAnswer.granted:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final info = ref.watch(appInfoProvider);
    final interval = ref.watch(intSettingProvider(SettingKeys.libraryUpdateInterval));
    final granted = _answer == NotificationAnswer.granted;
    final l10n = context.l10n;
    return OnboardingPage(
      icon: CupertinoIcons.bell_fill,
      title: l10n.coreOnboardingUpdatesTitle,
      message: l10n.coreOnboardingUpdatesMessage(info.name),
      children: [
        OnboardingChoice(
          title: switch (_answer) {
            NotificationAnswer.granted => l10n.coreOnboardingNotificationsOn,
            NotificationAnswer.denied => l10n.coreOnboardingNotificationsOff,
            NotificationAnswer.unknown => l10n.coreOnboardingAllowNotifications,
          },
          detail: switch (_answer) {
            NotificationAnswer.granted => l10n.coreOnboardingNotificationsOnDetail,
            NotificationAnswer.denied => l10n.coreOnboardingNotificationsOffDetail,
            NotificationAnswer.unknown => l10n.coreOnboardingAllowNotificationsDetail,
          },
          icon: CupertinoIcons.bell_fill,
          color: CupertinoColors.systemRed,
          accessory: _asking
              ? ChoiceAccessory.working
              : granted
              ? ChoiceAccessory.checked
              : (_answer == NotificationAnswer.denied ? ChoiceAccessory.chevron : ChoiceAccessory.unchecked),
          onTap: _tap,
        ),
        // Native Onboarding > Updates: long library updates and downloads survive battery optimisation.
        if (defaultTargetPlatform == TargetPlatform.android) ...[
          const SizedBox(height: 12),
          const _AndroidPermissionChoice(permission: AndroidPermission.batteryUsage),
        ],
        const SizedBox(height: 12),
        OnboardingCard(
          padding: 16,
          child: Row(
            children: [
              const SettingsIcon(icon: CupertinoIcons.arrow_2_circlepath, color: CupertinoColors.systemGreen, size: 40),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.coreOnboardingAutoUpdates, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: palette.onSurface)),
                    const SizedBox(height: 3),
                    Text(
                      // iOS: "when iOS allows"; the other systems are named generically.
                      defaultTargetPlatform == TargetPlatform.iOS
                          ? l10n.coreOnboardingAutoUpdatesIos
                          : l10n.coreOnboardingAutoUpdatesOther,
                      style: TextStyle(fontSize: 15, color: palette.secondaryText)),
                  ],
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.only(left: 8),
                minimumSize: const Size(44, 44),
                onPressed: () => showSettingsChoices<int>(
                  context,
                  title: l10n.coreOnboardingCheckForChapters,
                  options: [for (final h in libraryUpdateIntervals) (h, libraryIntervalTitle(h))],
                  value: interval,
                  onChanged: (hours) async {
                    await ref.read(intSettingProvider(SettingKeys.libraryUpdateInterval).notifier).set(hours);
                    await ref.read(backgroundScheduleProvider).reschedule(intervalHours: hours);
                  },
                ),
                child: Text(libraryIntervalTitle(interval), style: TextStyle(fontSize: 15, color: palette.readableAccent(palette.surface))),
              ),
            ],
          ),
        ),
        OnboardingFootnote(l10n.coreOnboardingUpdatesFootnote),
      ],
    );
  }
}

// Done.

/// The last step: what was set up, and the way into the app.
class DoneStep extends ConsumerWidget {
  const DoneStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final dark = YorinTheme.isDark(context);
    final info = ref.watch(appInfoProvider);
    final settings = ref.watch(themeSettingsProvider);
    final theme = dark ? settings.darkTheme : settings.theme;
    final themeName = dark ? theme.darkName : theme.lightName;
    // `lists.urls.count + preferences.extensionRepositories.count`, as the Sources step counts them.
    final lists = ref.watch(stringsSettingProvider(aidokuSourceListsKey)).length +
        ref.watch(stringsSettingProvider(SettingKeys.extensionRepositories)).length;
    final count = ref.watch(libraryProvider).value?.length ?? 0;
    final interval = ref.watch(intSettingProvider(SettingKeys.libraryUpdateInterval));

    Widget row(String title, String value, IconData icon, Color color) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          SettingsIcon(icon: icon, color: color, size: 28),
          const SizedBox(width: 14),
          Text(title, style: TextStyle(fontSize: 17, color: palette.onSurface)),
          const Spacer(),
          Flexible(child: Text(value, textAlign: TextAlign.end, style: TextStyle(fontSize: 17, color: palette.secondaryText))),
        ],
      ),
    );

    final l10n = context.l10n;
    return OnboardingPage(
      icon: CupertinoIcons.checkmark,
      title: l10n.coreOnboardingDoneTitle,
      message: l10n.coreOnboardingDoneMessage(info.brandName),
      children: [
        OnboardingCard(
          padding: 4,
          child: Column(
            children: [
              row(l10n.coreOnboardingRowTheme, themeName, CupertinoIcons.paintbrush_fill, CupertinoColors.systemBlue),
              Container(height: 0.5, margin: const EdgeInsets.only(left: 54), color: palette.separator),
              row(l10n.coreOnboardingSourceLists, '$lists', CupertinoIcons.compass_fill, CupertinoColors.systemCyan),
              Container(height: 0.5, margin: const EdgeInsets.only(left: 54), color: palette.separator),
              row(l10n.coreOnboardingRowLibrary, count > 0 ? l10n.coreOnboardingMangaCount(count) : l10n.coreOnboardingStartingFresh, CupertinoIcons.collections_solid, CupertinoColors.systemRed),
              Container(height: 0.5, margin: const EdgeInsets.only(left: 54), color: palette.separator),
              row(l10n.coreOnboardingRowUpdates, libraryIntervalTitle(interval), CupertinoIcons.bell_fill, CupertinoColors.systemOrange),
            ],
          ),
        ),
        OnboardingFootnote(l10n.coreOnboardingDoneFootnote),
      ],
    );
  }
}

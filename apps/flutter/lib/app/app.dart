import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../design/system_bars.dart';
import '../design/theme.dart';
import '../design/widgets/android_insets.dart';
import '../design/widgets/yorin_menu.dart' show ensureMenuAnchorTracking;
import '../features/account/qr/approve_sign_in_screen.dart' show AccountLinks;
import '../features/media_tracking/media_track_toasts.dart';
import '../features/media_tracking/media_tracking_providers.dart';
import '../features/onboarding/onboarding_host.dart';
import '../features/stremio/data/stremio_hub.dart' show stremioHubProvider;
import '../l10n/l10n.dart';
import '../data/settings/settings_providers.dart' show boolSettingProvider;
import '../features/settings/settings_keys.dart' show AppSettingKeys;
import '../features/settings/settings_providers.dart' show stringSettingProvider;
import 'app_startup.dart';
import 'fps_overlay.dart';
import 'content_back_swipe.dart';
import 'router.dart';
import 'routes.dart';
import 'shell_navigation.dart';
import 'services/app_lock.dart';
import 'services/launch_intro.dart';
import 'services/plugins/app_links_source.dart';
import '../features/settings/glass_effects.dart';
import 'services/quick_actions.dart';
import 'tv/is_television.dart';

class YorinApp extends ConsumerWidget {
  const YorinApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Menus opened from a page's context come out of the touched spot.
    ensureMenuAnchorTracking();
    ref.watch(glassEffectsProvider);
    final showFps = ref.watch(boolSettingProvider(AppSettingKeys.showFps));
    final showGraphs = ref.watch(boolSettingProvider(AppSettingKeys.showPerfGraphs));
    final settings = ref.watch(themeSettingsProvider);
    final router = ref.watch(routerProvider);
    final systemDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final dark = switch (settings.nightMode) {
      NightMode.system => systemDark,
      NightMode.light => false,
      NightMode.dark => true,
    };
    final television = ref.watch(isTelevisionProvider).value ?? false;
    final palette = (dark ? settings.darkTheme : settings.theme).palette(dark: dark, amoled: settings.amoled);
    return YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoApp.router(
        title: 'Yorin',
        debugShowCheckedModeBanner: false,
        showPerformanceOverlay: showGraphs,
        theme: cupertinoTheme(palette, dark: dark),
        // The device's language when Weblate has it (lib/l10n/README.md), English otherwise.
        locale: _appLocale(ref.watch(stringSettingProvider(AppSettingKeys.appLanguage))),
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        routerConfig: router,
        // The app lock and the launch animation cover the whole app; TV has no launch animation (iOS has no TV).
        // The launch animation draws over the lock screen, as iOS applies `.launchIntro()` outside `.securityGate()`.
        // UIKit's default status bar for the app's appearance (dark content in light mode). The readers and the
        // player declare their own region over it; when they close, this one applies again, as SwiftUI resets the
        // style per presented controller.
        // On Android the top inset gains the gap iOS's taller status bar has (see [AndroidSystemInsets]).
        builder: (context, child) => AndroidSystemInsets(
          child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: appStatusBarStyle(dark: dark),
          child: LaunchIntro(
          enabled: !television,
          child: SecurityGate(
            child: AppServicesHost(
              child: AppStartupHost(
                child: OnboardingHost(
                  navigatorKey: rootNavigatorKey,
                  child: AccountLinks(
                    navigatorKey: rootNavigatorKey,
                    child: Stack(
                      children: [
                        // The iOS 26 back swipe from anywhere in a page, and the status bar tap to the top.
                        StatusBarScrollToTop(
                          rootNavigator: rootNavigatorKey,
                          child: ContentBackSwipe(
                            rootNavigator: rootNavigatorKey,
                            blocked: () => _fullScreenFlow(router),
                            child: child ?? const SizedBox.shrink(),
                          ),
                        ),
                        // Tracking toasts over the tabs and the player (iOS `MediaTrackToastOverlay`).
                        const Positioned.fill(child: SafeArea(child: _MediaTrackToasts())),
                        if (showFps) const FpsOverlay(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ),
        ),
      ),
    );
  }
}

/// The system bar style of every light/dark page: dark icons in light mode, light icons in dark mode, over
/// transparent bars (Android draws edge to edge, see [systemBarStyle]).
SystemUiOverlayStyle appStatusBarStyle({required bool dark}) => systemBarStyle(lightIcons: dark);

/// The readers and the player: covers whose own drags fill the screen, closed with their buttons (iOS presents
/// them without the content back swipe).
bool _fullScreenFlow(GoRouter router) {
  bool fullScreen(String path) =>
      path.startsWith(Routes.reader) || path.startsWith(Routes.player) || path.startsWith('/novel-reader');
  final configuration = router.routerDelegate.currentConfiguration;
  if (fullScreen(configuration.uri.path)) return true;
  // A page opened with `push` is an imperative match whose location is not the configuration's uri: its own
  // matched location says it, so a reader opened with `push` keeps only the edge swipe.
  return configuration.isNotEmpty && fullScreen(configuration.last.matchedLocation);
}

class _MediaTrackToasts extends ConsumerWidget {
  const _MediaTrackToasts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.watch(mediaTrackingManagerProvider);
    return manager == null ? const SizedBox.shrink() : MediaTrackToastOverlay(center: manager.toasts);
  }
}

/// Starts the app-wide platform services once: opened URLs (app_links) into the external-link center, and the home
/// screen quick actions, refreshed whenever the app leaves the foreground (iOS `QuickActions`).
class AppServicesHost extends ConsumerStatefulWidget {
  const AppServicesHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppServicesHost> createState() => _AppServicesHostState();
}

class _AppServicesHostState extends ConsumerState<AppServicesHost> {
  StreamSubscription<Uri>? _links;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    final container = ProviderScope.containerOf(context, listen: false);
    listenForExternalLinks(container).then((subscription) {
      if (mounted) {
        _links = subscription;
      } else {
        subscription.cancel();
      }
    }).catchError((Object error) => debugPrint('app links unavailable: $error'));
    final quickActions = ref.read(quickActionsControllerProvider);
    quickActions.start();
    // The refresh reads the reading history from the database on this thread (a 60-90 ms stall in the launch frames
    // on a 450-series library): it waits until the first screens are up.
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted) unawaited(quickActions.refresh());
    });
    // The add-ons load at launch, as iOS `RootView` starts `app.media`: Browse, Search and Settings › Sources then
    // list them (and the seeded Cinemeta and OpenSubtitles) without waiting for a page that starts the hub.
    Future.microtask(() {
      if (mounted) ref.read(stremioHubProvider.notifier).start().ignore();
    });
    _lifecycle = AppLifecycleListener(onPause: () => ref.read(quickActionsControllerProvider).refresh());
  }

  @override
  void dispose() {
    _links?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The language picked in Settings > Appearance, or null to follow the device.
Locale? _appLocale(String tag) {
  if (tag.isEmpty) return null;
  final parts = tag.split('-');
  return Locale(parts.first, parts.length > 1 ? parts.last : null);
}

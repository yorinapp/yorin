import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_native_chrome/yorin_native_chrome.dart';

import '../../app/debug_seeds.dart' show debugSeedLaunch;
import '../settings/updater/app_update_view.dart';
import '../settings/updater/app_updater.dart';
import '../../design/theme.dart';
import 'onboarding_state.dart';
import 'onboarding_view.dart';
import 'whats_new/whats_new_state.dart';
import 'whats_new/whats_new_view.dart';

/// Wraps the app shell: the onboarding flow over it on first launch, then the What's new sheet once per release and
/// the update sheet, one at a time. Mount it around the router's child (`MaterialApp.builder` style) and call
/// `ref.read(onboardingProvider.notifier).evaluate(...)` once the sources are loaded (or leave it undecided).
class OnboardingHost extends ConsumerStatefulWidget {
  const OnboardingHost({super.key, required this.child, this.navigatorKey});

  final Widget child;

  /// The key of the navigator the sheets present on; defaults to the nearest navigator of the context.
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  ConsumerState<OnboardingHost> createState() => _OnboardingHostState();
}

class _OnboardingHostState extends ConsumerState<OnboardingHost> with WidgetsBindingObserver {
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(whatsNewProvider.notifier).onboardingChanged(ref.read(onboardingProvider));
      _checkForUpdate();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkForUpdate();
  }

  void _checkForUpdate() {
    if (ref.read(onboardingProvider) == OnboardingPhase.hidden && !ref.read(launchFlagsProvider).testing && !debugSeedLaunch) {
      _checkAndPresent();
    }
  }

  Future<void> _checkAndPresent() async {
    final updater = ref.read(appUpdaterProvider.notifier);
    if (!updater.isConfigured || !updater.automaticEnabled) return;
    await updater.check();
    if (!mounted) return;
    final update = updater.presentable;
    if (update != null && ref.read(whatsNewProvider) == null) updater.present(update);
  }

  BuildContext? get _sheetContext => widget.navigatorKey?.currentContext ?? context;

  Future<void> _present(Future<void> Function(BuildContext) show) async {
    final target = _sheetContext;
    if (_sheetOpen || target == null || !target.mounted) return;
    _sheetOpen = true;
    try {
      await show(target);
    } finally {
      _sheetOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(onboardingProvider, (_, phase) {
      ref.read(whatsNewProvider.notifier).onboardingChanged(phase);
      if (phase == OnboardingPhase.hidden) _checkForUpdate();
    });
    ref.listen(whatsNewProvider, (_, notes) {
      if (notes == null) return;
      _present((c) => WhatsNewSheet.show(c, notes)).whenComplete(() => ref.read(whatsNewProvider.notifier).dismiss());
    });
    ref.listen(appUpdaterProvider.select((s) => s.presented), (_, update) {
      if (update == null) return;
      // Onboarding and What's new go first; the update is offered again after them.
      if (ref.read(onboardingProvider) != OnboardingPhase.hidden || ref.read(whatsNewProvider) != null) return;
      _present((c) => AppUpdateSheet.show(c, ref, update));
    });
    final phase = ref.watch(onboardingProvider);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(
      children: [
        // `.accessibilityHidden(phase != .hidden)`: the app underneath is hidden from VoiceOver. The same widget in
        // every phase, so the app keeps its state.
        ExcludeSemantics(excluding: phase != OnboardingPhase.hidden, child: widget.child),
        Positioned.fill(
          child: AnimatedSwitcher(
            // `.animation(.easeInOut(duration: 0.3), value: phase)`; finishing uses `.smooth(duration: 0.45)`.
            duration: const Duration(milliseconds: 300),
            reverseDuration: Duration(milliseconds: reduceMotion ? 200 : 450),
            switchInCurve: Curves.easeInOut,
            switchOutCurve: Curves.easeInOut,
            transitionBuilder: (child, animation) => OnboardingOverlayTransition(
              animation: animation,
              reduceMotion: reduceMotion,
              child: child,
            ),
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: switch (phase) {
              // Before the first launch is decided, a plain background keeps the library from flashing up first.
              OnboardingPhase.undecided => NativeTabBarCover(
                  key: const ValueKey(OnboardingPhase.undecided),
                  child: ColoredBox(color: context.palette.background),
                ),
              // A full-screen cover, as on iOS: the UIKit tab bar (above all of Flutter) hides while it shows.
              OnboardingPhase.showing => const NativeTabBarCover(
                  key: ValueKey(OnboardingPhase.showing),
                  child: OnboardingView(),
                ),
              OnboardingPhase.hidden => const SizedBox.shrink(key: ValueKey(OnboardingPhase.hidden)),
            },
          ),
        ),
      ],
    );
  }
}

/// The flow's `.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))`.
class OnboardingOverlayTransition extends StatelessWidget {
  const OnboardingOverlayTransition({super.key, required this.animation, required this.reduceMotion, required this.child});
  final Animation<double> animation;
  final bool reduceMotion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final faded = FadeTransition(opacity: animation, child: child);
    if (reduceMotion) return faded;
    return ScaleTransition(scale: Tween<double>(begin: 1.04, end: 1).animate(animation), child: faded);
  }
}

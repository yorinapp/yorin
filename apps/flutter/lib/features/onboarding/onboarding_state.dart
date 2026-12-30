/// First-launch onboarding: whether the welcome screens show, and the flag that keeps them from showing twice
/// (iOS `Onboarding`). Also the "What's new" state, in `whats_new/whats_new_state.dart`.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/settings/settings_providers.dart';
import '../settings/settings_keys.dart';

enum OnboardingPhase {
  /// Not known yet: the library and installed sources are still loading.
  undecided,
  showing,
  hidden,
}

/// How the app was launched, for the parts of the decision that do not depend on the library.
@immutable
class LaunchFlags {
  const LaunchFlags({
    this.testing = false,
    this.forceOnboarding = false,
    this.forceMediaOnboarding = false,
    this.forceModeCoach = false,
  });

  /// UI and unit tests never see onboarding or What's new (`--dart-define=YORIN_TESTING=true`).
  final bool testing;

  /// `--dart-define=YORIN_SHOW_ONBOARDING=true` shows it regardless, for screenshots and tests of the flow.
  final bool forceOnboarding;

  /// `--dart-define=YORIN_SHOW_MEDIA_ONBOARDING=true` (iOS `-show-media-onboarding`): the media onboarding sheet once
  /// per launch, for screenshots.
  final bool forceMediaOnboarding;

  /// `--dart-define=YORIN_SHOW_MODE_COACH=true` (iOS `-show-mode-coach`): the mode chip's tip, for screenshots.
  final bool forceModeCoach;

  static const fromEnvironment = LaunchFlags(
    testing: bool.fromEnvironment('YORIN_TESTING'),
    forceOnboarding: bool.fromEnvironment('YORIN_SHOW_ONBOARDING'),
    forceMediaOnboarding: bool.fromEnvironment('YORIN_SHOW_MEDIA_ONBOARDING'),
    forceModeCoach: bool.fromEnvironment('YORIN_SHOW_MODE_COACH'),
  );
}

final launchFlagsProvider = Provider<LaunchFlags>((ref) => LaunchFlags.fromEnvironment);

/// What can be decided at launch, before the library has loaded.
OnboardingPhase initialOnboardingPhase({required bool completed, required LaunchFlags launch}) {
  if (launch.forceOnboarding) return OnboardingPhase.showing;
  if (completed || launch.testing) return OnboardingPhase.hidden;
  return OnboardingPhase.undecided;
}

/// People upgrading from a version without onboarding already have manga or sources: they skip it (they can still
/// open it from Settings › About).
bool shouldShowOnboarding({required int libraryCount, required int installedSourceCount}) =>
    libraryCount == 0 && installedSourceCount == 0;

class OnboardingNotifier extends Notifier<OnboardingPhase> {
  @override
  OnboardingPhase build() {
    final store = ref.watch(settingsStoreProvider).value;
    final launch = ref.watch(launchFlagsProvider);
    // Before the store opens nothing can be decided, and the plain background shows.
    if (store == null) return launch.testing ? OnboardingPhase.hidden : OnboardingPhase.undecided;
    return initialOnboardingPhase(completed: store.get(AppSettingKeys.onboardingCompleted), launch: launch);
  }

  bool get isCompleted => ref.read(settingsStoreProvider).value?.get(AppSettingKeys.onboardingCompleted) ?? false;

  /// Settles an undecided launch once the app has loaded its sources (`AppModel.start`). [startupFailed] keeps an
  /// existing user from being greeted when the library could not be opened.
  Future<void> evaluate({required int installedSourceCount, bool startupFailed = false}) async {
    if (state != OnboardingPhase.undecided) return;
    if (startupFailed) {
      state = OnboardingPhase.hidden;
      return;
    }
    var libraryCount = 0;
    try {
      libraryCount = ref.read(mangaRepositoryProvider).library().length;
    } catch (_) {
      state = OnboardingPhase.hidden;
      return;
    }
    if (shouldShowOnboarding(libraryCount: libraryCount, installedSourceCount: installedSourceCount)) {
      state = OnboardingPhase.showing;
    } else {
      await _markCompleted();
      state = OnboardingPhase.hidden;
    }
  }

  /// Opens the welcome screens again (Settings › About).
  void present() => state = OnboardingPhase.showing;

  Future<void> finish() async {
    await _markCompleted();
    state = OnboardingPhase.hidden;
  }

  Future<void> _markCompleted() async => ref.read(settingsStoreProvider).value?.set(AppSettingKeys.onboardingCompleted, true);
}

final onboardingProvider = NotifierProvider<OnboardingNotifier, OnboardingPhase>(OnboardingNotifier.new);

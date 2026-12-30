/// Whether the "What's new" sheet shows: once per release notes id, after onboarding has settled, never on a fresh
/// install (its welcome screens already introduce the app) and never under tests (iOS `WhatsNew`).
library;

import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/settings_providers.dart';
import '../../settings/settings_keys.dart';
import '../onboarding_state.dart';
import 'release_notes.dart';

enum WhatsNewDecision {
  /// Show the notes (and mark them seen).
  show,

  /// Do not show, but mark the notes seen so they never show later.
  markSeen,

  /// Do not show and leave the stored id alone.
  nothing,
}

/// The show-once rule; pure.
WhatsNewDecision decideWhatsNew({
  required String latestId,
  required String? lastSeenId,
  required bool onboardingShown,
  required bool testing,
}) {
  if (testing) return WhatsNewDecision.nothing;
  if (lastSeenId == latestId) return WhatsNewDecision.nothing;
  // A fresh install sees the welcome screens instead; someone upgrading (no id stored yet, or an older one) gets
  // the notes.
  return onboardingShown ? WhatsNewDecision.markSeen : WhatsNewDecision.show;
}

class WhatsNewNotifier extends Notifier<ReleaseNotes?> {
  bool _onboardingShown = false;
  bool _decided = false;

  ReleaseNotes get latest => Platform.isAndroid ? ReleaseNotes.latest.forAndroid : ReleaseNotes.latest;

  @override
  ReleaseNotes? build() => null;

  String? get lastSeenId {
    final id = ref.read(settingsStoreProvider).value?.get(AppSettingKeys.whatsNewLastSeen) ?? '';
    return id.isEmpty ? null : id;
  }

  /// Follows onboarding: called as its phase changes. Decides once, when it is hidden.
  void onboardingChanged(OnboardingPhase phase) {
    switch (phase) {
      case OnboardingPhase.showing:
        _onboardingShown = true;
      case OnboardingPhase.undecided:
        break;
      case OnboardingPhase.hidden:
        if (_decided || ref.read(settingsStoreProvider).value == null) return;
        _decided = true;
        switch (decideWhatsNew(
          latestId: latest.id,
          lastSeenId: lastSeenId,
          onboardingShown: _onboardingShown,
          testing: ref.read(launchFlagsProvider).testing,
        )) {
          case WhatsNewDecision.show:
            _markSeen();
            state = latest;
          case WhatsNewDecision.markSeen:
            _markSeen();
          case WhatsNewDecision.nothing:
            break;
        }
    }
  }

  /// Opens the latest notes again (Settings › About).
  void present() => state = latest;

  void dismiss() => state = null;

  /// The page shown after the update from the native app introduces this one, so these notes do not follow it.
  void updatedFromNative() => _markSeen();

  void _markSeen() => ref.read(settingsStoreProvider).value?.set(AppSettingKeys.whatsNewLastSeen, latest.id);
}

final whatsNewProvider = NotifierProvider<WhatsNewNotifier, ReleaseNotes?>(WhatsNewNotifier.new);

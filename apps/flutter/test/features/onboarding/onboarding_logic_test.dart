import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/onboarding/onboarding_state.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart';
import 'package:yorin/features/onboarding/whats_new/whats_new_state.dart';

void main() {
  test('onboarding shows only for an empty app', () {
    expect(shouldShowOnboarding(libraryCount: 0, installedSourceCount: 0), isTrue);
    expect(shouldShowOnboarding(libraryCount: 1, installedSourceCount: 0), isFalse);
    expect(shouldShowOnboarding(libraryCount: 0, installedSourceCount: 3), isFalse);
  });

  test('initial phase', () {
    const none = LaunchFlags();
    expect(initialOnboardingPhase(completed: false, launch: none), OnboardingPhase.undecided);
    expect(initialOnboardingPhase(completed: true, launch: none), OnboardingPhase.hidden);
    expect(initialOnboardingPhase(completed: false, launch: const LaunchFlags(testing: true)), OnboardingPhase.hidden);
    expect(initialOnboardingPhase(completed: true, launch: const LaunchFlags(forceOnboarding: true)), OnboardingPhase.showing);
  });

  test("What's new decision", () {
    WhatsNewDecision d({String? seen, bool onboarding = false, bool testing = false}) =>
        decideWhatsNew(latestId: 'x', lastSeenId: seen, onboardingShown: onboarding, testing: testing);
    expect(d(), WhatsNewDecision.show);
    expect(d(seen: 'old'), WhatsNewDecision.show);
    expect(d(seen: 'x'), WhatsNewDecision.nothing);
    expect(d(onboarding: true), WhatsNewDecision.markSeen);
    expect(d(testing: true), WhatsNewDecision.nothing);
  });

  test('release notes ids are unique and the latest is first', () {
    final ids = ReleaseNotes.all.map((n) => n.id).toList();
    expect(ids.toSet().length, ids.length);
    expect(ReleaseNotes.latest.id, ids.first);
    expect(ReleaseNotes.latest.dateText, 'December 2026');
  });
}

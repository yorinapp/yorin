// Parity captures of the welcome flow (no iOS reference shot exists; compared against `App/Onboarding/*.swift`):
// the welcome step and the theme step, which shows Back, the progress dots and Skip.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/onboarding/onboarding_view.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart';
import 'package:yorin/features/onboarding/whats_new/whats_new_view.dart';

import '../parity_harness.dart';

void main() {
  setUpAll(loadParityFonts);

  parityCapture('onboarding-welcome', (context) => const CupertinoPageScaffold(child: OnboardingView()));

  parityCapture(
    'onboarding-theme',
    (context) => const CupertinoPageScaffold(child: OnboardingView()),
    prepare: (tester) async {
      await tester.tap(find.text('Get started'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    },
  );

  // The list sheet of the newest release without a showcase.
  parityCapture(
    'whats-new',
    (context) => WhatsNewSheet(notes: ReleaseNotes.all.firstWhere((n) => n.showcase == null), onDone: () {}),
  );

  // The same sheet as presented on iOS (`design-reference/ios-sim/whatsnew-light.png`): the large-detent sheet
  // under the status bar with rounded bottom corners, showing "Remove a server".
  parityCapture(
    'whatsnew',
    (context) => CupertinoPageScaffold(
      child: Center(
        child: CupertinoButton(
          child: const Text('Show'),
          onPressed: () => WhatsNewSheet.show(context, ReleaseNotes.all.firstWhere((n) => n.showcase == null)),
        ),
      ),
    ),
    prepare: (tester) async {
      await tester.tap(find.text('Show'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
    },
  );
}

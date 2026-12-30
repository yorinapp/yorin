// Parity captures of the shared chrome on two plain pages: the Settings tab root (large title, tab bar) and
// Settings › Sources (a pushed page: glass back button, prominent plus, large title in the content), as
// `design-reference/ios/settings-*.png` and `settings-sources-*.png`.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/settings/settings_screen.dart';
import 'package:yorin/features/sources/sources_settings_screen.dart';

import 'parity_harness.dart';

void main() {
  setUpAll(loadParityFonts);

  parityCapture('settings', tab: ParityTab.settings, (context) => const SettingsScreen());

  parityCapture(
    'settings-scrolled',
    tab: ParityTab.settings,
    (context) => const SettingsScreen(),
    prepare: (tester) async {
      await tester.drag(find.byType(SettingsScreen), const Offset(0, -260));
      await tester.pump();
    },
  );

  parityCapture(
    'settings-sources',
    tab: ParityTab.settings,
    pushed: true,
    overridesFor: parityEmptyDatabase, // the page lists the stored novel repositories
    (context) => const SourcesSettingsScreen(),
  );
}

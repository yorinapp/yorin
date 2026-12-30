// Parity capture of Settings › Sources, as `design-reference/ios/settings-sources-*.png` (Manga, Anime and
// Movies & TV on), and of the Add sheet it opens. Writes to `design-reference/flutter-ios/` as
// `v-settings-sources-*` (the shared chrome capture keeps `settings-sources-*`).
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/sources_settings_screen.dart';

import '../parity_harness.dart';

void main() {
  setUpAll(loadParityFonts);

  parityCapture(
    'v-settings-sources',
    tab: ParityTab.settings,
    pushed: true,
    overridesFor: parityEmptyDatabase, // the page lists the stored novel repositories
    (context) => const SourcesSettingsScreen(),
  );

  parityCapture(
    'v-settings-sources-add',
    tab: ParityTab.settings,
    pushed: true,
    overridesFor: parityEmptyDatabase, // the page lists the stored novel repositories
    (context) => const SourcesSettingsScreen(),
    prepare: (tester) async {
      // iOS `SettingsSourcesPage`: the plus is labelled "Add".
      await tester.tap(find.bySemanticsLabel('Add').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    },
  );
}

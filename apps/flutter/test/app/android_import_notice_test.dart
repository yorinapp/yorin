import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/android_import_notice.dart';
import 'package:yorin/app/router.dart' show rootNavigatorKey;
import 'package:yorin/data/importer/android_import_bootstrap.dart';
import 'package:yorin/data/importer/import_models.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/onboarding/onboarding_state.dart';
import 'package:yorin/features/onboarding/welcome_new_yorin.dart';
import 'package:yorin/features/onboarding/whats_new/release_notes.dart';
import 'package:yorin/features/onboarding/whats_new/whats_new_state.dart';
import 'package:yorin/l10n/l10n.dart';

void main() {
  testWidgets('the welcome page waits for the app to be built, and What is new does not cover it', (tester) async {
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWith((ref) async => SettingsStore(MemorySettingsBackend())),
        androidImportOutcomeProvider.overrideWith(
          () => AndroidImportOutcomeNotifier(ImportOutcome(ImportStatus.imported, counts: const ImportCounts(manga: 3))),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(settingsStoreProvider.future);

    // The launch step runs before the router has a navigator.
    var done = false;
    unawaited(showAndroidImportNotice(container).then((_) => done = true));
    await tester.pump(const Duration(milliseconds: 200));
    expect(done, isFalse);

    final palette = AppTheme.tachiyomi.palette(dark: true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: YorinTheme(
          palette: palette,
          dark: true,
          child: CupertinoApp(
            navigatorKey: rootNavigatorKey,
            theme: cupertinoTheme(palette, dark: true),
            localizationsDelegates: l10nDelegates,
            supportedLocales: l10nLocales,
            home: const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeNewYorinPage), findsOneWidget);
    expect(done, isFalse, reason: 'onboarding waits for the user');

    container.read(whatsNewProvider.notifier).onboardingChanged(OnboardingPhase.hidden);
    expect(container.read(whatsNewProvider), isNull);
  });

  test('Android notes leave out what only the iPhone has', () {
    for (final notes in ReleaseNotes.all.map((n) => n.forAndroid)) {
      expect(notes.title, isNot(contains('iPhone')));
      expect(notes.highlights.where((h) => '${h.title} ${h.detail}'.contains('this iPhone')), isEmpty, reason: notes.id);
      expect(notes.highlights.isNotEmpty || notes.showcase != null || notes.switches.isNotEmpty, isTrue, reason: notes.id);
    }
  });
}

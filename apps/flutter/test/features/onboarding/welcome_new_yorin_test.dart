import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/importer/import_models.dart';
import 'package:yorin/data/importer/migration_issue.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/onboarding/welcome_new_yorin.dart';
import 'package:yorin/features/settings/about_screen.dart' show AppLinks, linkOpenerProvider;
import 'package:yorin/l10n/l10n.dart';

Widget _host(WelcomeSummary summary, {VoidCallback? onContinue, List<Uri>? opened, bool reduceMotion = false}) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [
      linkOpenerProvider.overrideWithValue((url) async {
        opened?.add(url);
        return true;
      }),
    ],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: WelcomeNewYorinPage(summary: summary, onContinue: onContinue),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the counts, hides zero rows, no attention section when clean', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(const WelcomeSummary(manga: 12, novels: 3, categories: 2, extensions: 5)));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to the new Yorin'), findsOneWidget);
    expect(find.textContaining('no longer built on top of Mihon'), findsOneWidget);
    expect(find.text('Everything came with you'), findsOneWidget);
    expect(find.text('12 manga'), findsOneWidget);
    expect(find.text('3 novels'), findsOneWidget);
    expect(find.text('2 categories'), findsOneWidget);
    expect(find.text('5 extensions'), findsOneWidget);
    expect(find.textContaining('shows and movies'), findsNothing);
    expect(find.textContaining('tracker links'), findsNothing);
    expect(find.text('Needs your attention'), findsNothing);
    expect(find.text('Your old data was kept untouched.'), findsOneWidget);
  });

  testWidgets('the iPhone wording does not mention Mihon', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host(const WelcomeSummary(ios: true, manga: 1)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mihon'), findsNothing);
    expect(find.textContaining('same app on iPhone and Android'), findsOneWidget);
  });

  testWidgets('warnings and entries that did not move show under "Needs your attention"', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final summary = WelcomeSummary.fromAndroid(
      ImportOutcome(
        ImportStatus.importedWithErrors,
        counts: const ImportCounts(manga: 6, libraryManga: 4),
        errors: const ['A: x', 'B: y'],
        failedTitles: const ['A', 'B'],
        warnings: const [MigrationIssue('Sign in to AniList again.', area: MigrationArea.trackers)],
      ),
    );
    await tester.pumpWidget(_host(summary));
    await tester.pumpAndSettle();
    expect(find.text('Needs your attention'), findsOneWidget);
    expect(find.text('What came with you'), findsOneWidget);
    expect(find.textContaining('2 titles could not be moved'), findsOneWidget);
    expect(find.text('A\nB'), findsOneWidget, reason: 'every title by name');
    expect(find.text('Sign in to AniList again.'), findsOneWidget);
  });

  testWidgets('the report button opens the Discord invite, with the backup note when one was made', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final opened = <Uri>[];
    await tester.pumpWidget(_host(const WelcomeSummary(manga: 1, backupMade: true), opened: opened));
    await tester.pumpAndSettle();
    expect(find.text('Something missing?'), findsOneWidget);
    expect(find.textContaining('a backup was made'), findsOneWidget);
    await tester.tap(find.text('Tell us on Discord'));
    await tester.pump();
    expect(opened, [AppLinks.discord]);
  });

  testWidgets('Start reading continues, also with reduced motion', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    var continued = 0;
    await tester.pumpWidget(_host(const WelcomeSummary(manga: 1), onContinue: () => continued++, reduceMotion: true));
    await tester.pump();
    expect(find.text('Welcome to the new Yorin'), findsOneWidget);
    await tester.tap(find.text('Start reading'));
    await tester.pump();
    expect(continued, 1);
  });
}

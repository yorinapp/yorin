import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/importer/migration_issue.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/onboarding/finish_update.dart';
import 'package:yorin/features/onboarding/welcome_new_yorin.dart';
import 'package:yorin/features/servers/server_store.dart';
import 'package:yorin/features/settings/settings_destinations.dart';
import 'package:yorin/features/settings/settings_screen.dart';
import 'package:yorin/l10n/l10n.dart';

const _titles = MigrationIssue('2 titles could not be moved', area: MigrationArea.titles, items: ['Series A', 'Series B']);
const _server = MigrationIssue('1 server could not be moved', area: MigrationArea.servers, items: ['Home share']);
const _font = MigrationIssue('The reader font could not be moved', area: MigrationArea.settings);

void main() {
  late SettingsStore settings;
  setUp(() => settings = SettingsStore(MemorySettingsBackend()));

  Widget host(Widget home, {Future<List<String>> Function(List<String>)? retry, MemoryServerPrefs? servers}) {
    final palette = AppTheme.tachiyomi.palette(dark: true);
    return ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWith((ref) async => settings),
        serverPrefsProvider.overrideWithValue(servers ?? MemoryServerPrefs()),
        serverSecretStoreProvider.overrideWithValue(MemoryServerSecretStore()),
        retryTitlesProvider.overrideWithValue(retry),
        settingsPagesProvider.overrideWithValue({
          for (final d in SettingsDestination.values) d: (_) => CupertinoPageScaffold(child: Text('page ${d.name}')),
        }),
      ],
      child: YorinTheme(
        palette: palette,
        dark: true,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: true),
          localizationsDelegates: l10nDelegates,
          supportedLocales: l10nLocales,
          home: home,
        ),
      ),
    );
  }

  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(390 * 2, 1600 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('names everything; a row leaves when done and stays gone', (tester) async {
    tall(tester);
    await saveMigrationIssues(settings, [_titles, _server, _font]);
    await tester.pumpWidget(host(const FinishUpdateScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Series A\nSeries B'), findsOneWidget);
    expect(find.text('Home share'), findsOneWidget);
    expect(find.text('Mark as done'), findsNWidgets(3));
    await tester.tap(find.text('Mark as done').last);
    await tester.pumpAndSettle();
    expect(find.text(_font.message), findsNothing);
    expect(loadMigrationIssues(settings).map((i) => i.message), [_titles.message, _server.message]);
  });

  testWidgets('Try again keeps only what is still missing', (tester) async {
    tall(tester);
    await saveMigrationIssues(settings, [_titles]);
    await tester.pumpWidget(host(const FinishUpdateScreen(), retry: (names) async => ['Series B']));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 title still could not be moved'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Series B'), findsOneWidget);
    expect(loadMigrationIssues(settings).single.items, ['Series B']);
  });

  testWidgets('a retry that fixes all leaves an empty, finished page', (tester) async {
    tall(tester);
    await saveMigrationIssues(settings, [_titles]);
    await tester.pumpWidget(host(const FinishUpdateScreen(), retry: (_) async => const []));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('All done. Nothing is left from the update.'), findsOneWidget);
    expect(loadMigrationIssues(settings), isEmpty);
  });

  testWidgets('Add server opens Sources; a server added again takes its row away', (tester) async {
    tall(tester);
    await saveMigrationIssues(settings, [_server, _font]);
    await tester.pumpWidget(host(const FinishUpdateScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add server'));
    await tester.pumpAndSettle();
    expect(find.text('page sources'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final servers = MemoryServerPrefs();
    await servers.write(
      ServerKeys.shares,
      '[{"sourceID":42,"kind":"webdav","name":"Home share","url":"http://127.0.0.1/dav","userName":"","addedAt":1}]',
    );
    await tester.pumpWidget(host(const FinishUpdateScreen(), servers: servers));
    await tester.pumpAndSettle();
    expect(find.text('Home share'), findsNothing);
    expect(find.text(_font.message), findsOneWidget);
    expect(loadMigrationIssues(settings).single.message, _font.message);
  });

  testWidgets('the Settings row shows only while something is left', (tester) async {
    tall(tester);
    await tester.pumpWidget(host(const SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Finish the update'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await saveMigrationIssues(settings, [_titles, _font]);
    await tester.pumpWidget(host(const SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('2 things did not come over'), findsOneWidget);
    await tester.tap(find.text('Finish the update'));
    await tester.pumpAndSettle();
    expect(find.text('Series A\nSeries B'), findsOneWidget);
  });

  testWidgets('Fix these now on the welcome page opens it; a clean update has no such button', (tester) async {
    tall(tester);
    await saveMigrationIssues(settings, [_titles]);
    Widget start(WelcomeSummary s) => host(
      Builder(builder: (c) => CupertinoButton(onPressed: () => showWelcomeNewYorin(c, s), child: const Text('start'))),
    );
    await tester.pumpWidget(start(const WelcomeSummary(manga: 1)));
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
    expect(find.text('Fix these now'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(start(const WelcomeSummary(manga: 1, issues: [_titles])));
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix these now'));
    await tester.pumpAndSettle();
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('Welcome to the new Yorin'), findsNothing);
  });
}

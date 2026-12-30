import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/backup/backup_parts.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/backup/backup_parts_screen.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';
import 'package:yorin/l10n/l10n.dart';

Widget _host(Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        localizationsDelegates: l10nDelegates,
        supportedLocales: l10nLocales,
        home: home,
      ),
    ),
  );
}

Finder _switchOf(String title) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(SettingsSwitchRow)),
  matching: find.byType(SettingsSwitch),
);

void main() {
  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  testWidgets('the create page returns the parts that stay switched on', (tester) async {
    bigScreen(tester);
    BackupParts? picked;
    await tester.pumpWidget(_host(Builder(
      builder: (context) => CupertinoButton(
        onPressed: () async => picked = await askBackupParts(context),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Library entries'), findsOneWidget);
    expect(find.text('All read entries'), findsOneWidget);
    // Sensitive settings do not exist here: tokens never go in a backup.
    expect(find.textContaining('sensitive'), findsNothing);
    await tester.tap(_switchOf('Tracking'));
    await tester.pump();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked!.tracking, isFalse);
    expect(picked!.history, isTrue);
    expect(picked!.readEntries, isTrue);
  });

  testWidgets('Create is off when nothing would be made', (tester) async {
    bigScreen(tester);
    BackupParts? picked;
    var asked = false;
    await tester.pumpWidget(_host(Builder(
      builder: (context) => CupertinoButton(
        onPressed: () async {
          asked = true;
          picked = await askBackupParts(
            context,
            initial: const BackupParts(libraryEntries: false, novels: false, categories: false, appSettings: false, extensionStores: false, sourceSettings: false),
          );
        },
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(asked, isTrue);
    expect(picked, isNull);
    expect(find.text('Library entries'), findsOneWidget);
  });

  testWidgets('the restore page returns the chosen parts', (tester) async {
    bigScreen(tester);
    RestoreParts? picked;
    await tester.pumpWidget(_host(Builder(
      builder: (context) => CupertinoButton(
        onPressed: () async => picked = await askRestoreParts(context),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(_switchOf('App settings'));
    await tester.pump();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked!.appSettings, isFalse);
    expect(picked!.libraryEntries, isTrue);
  });
}

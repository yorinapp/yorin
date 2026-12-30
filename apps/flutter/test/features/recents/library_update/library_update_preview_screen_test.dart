import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/recents/library_update/library_update_views.dart';
import 'package:yorin/features/recents/library_update/update_rules.dart';
import 'package:yorin/features/recents/recents_hooks.dart';
import 'package:yorin/sources/manga_source.dart';

Widget _app(YorinDatabase db) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), sourceFamiliesProvider.overrideWithValue(const [])],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: const LibraryUpdatePreviewScreen()),
    ),
  );
}

void main() {
  late YorinDatabase db;

  setUp(() => db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir)));
  tearDown(() => db.close());

  void insert(MangaRecord manga) => db.write({'mangas'}, (raw) {
        raw.execute(
          'INSERT INTO mangas (${MangaRecord.columns.skip(1).join(', ')}) VALUES (${List.filled(MangaRecord.columns.length - 1, '?').join(', ')})',
          manga.values,
        );
      });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Will update and Skipped, with chips, the reason first and the update button', (tester) async {
    insert(MangaRecord(source: 1, url: '/a', title: 'Alpha', favorite: true, status: 1));
    insert(MangaRecord(source: 1, url: '/b', title: 'Beta', favorite: true, updateStrategy: 1, initialized: true));
    await tester.pumpWidget(_app(db));
    await settle(tester);

    expect(find.text('What gets updated'), findsOneWidget);
    expect(find.text('Search series'), findsOneWidget);
    expect(find.text('1 will be checked · 1 skipped'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Ongoing'), findsOneWidget);
    expect(find.text('Beta'), findsNothing);
    expect(find.text('Update these now'), findsOneWidget);

    await tester.tap(find.text('Skipped'));
    await settle(tester);
    expect(find.text('NEVER UPDATED · 1'), findsOneWidget);
    expect(find.text(LibraryUpdateSkipReason.onlyFetchOnce.explanation), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Never updates'), findsOneWidget);
    // Never updated has no setting behind it.
    expect(find.text('Library update settings'), findsNothing);

    // The trailing swipe sets it to always update, and the page reloads.
    await tester.drag(find.text('Beta'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Always update'));
    await settle(tester);
    expect(find.text('2 will be checked · 0 skipped'), findsOneWidget);
    expect(find.text('Nothing is skipped.'), findsOneWidget);
  });

  testWidgets('an empty library checks nothing and the button is off', (tester) async {
    await tester.pumpWidget(_app(db));
    await settle(tester);
    expect(find.text('A library update would check nothing.'), findsOneWidget);
    final button = tester.widget<CupertinoButton>(find.widgetWithText(CupertinoButton, 'Update these now'));
    expect(button.onPressed, isNull);
  });

  test('each skip reason names the setting behind it', () {
    expect(LibraryUpdateSkipReason.notIncluded.settingsLink?.title, 'Categories to update');
    expect(LibraryUpdateSkipReason.hasUnread.settingsLink?.title, 'Library update settings');
    expect(LibraryUpdateSkipReason.onlyFetchOnce.settingsLink, isNull);
    expect(LibraryUpdateSkipReason.outsideCategory.settingsLink, isNull);
  });

  test('a Recents row speaks its download state (iOS DownloadIndicator.spoken)', () {
    expect(const DownloadNone().spoken, isNull);
    expect(const DownloadDone().spoken, 'downloaded');
    expect(const DownloadRunning(0.42).spoken, 'downloading, 42 percent');
    expect(const DownloadQueued().actionTitle, 'Cancel download');
  });
}

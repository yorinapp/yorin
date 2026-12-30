import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_options.dart';
import 'package:yorin/features/recents/recents_screen.dart';
import 'package:yorin/sources/manga_source.dart';

Widget _app(List<Override> overrides) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: overrides,
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: const RecentsScreen()),
    ),
  );
}

void main() {
  late YorinDatabase db;

  setUp(() => db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir)));
  tearDown(() => db.close());

  List<Override> overrides() => [
        databaseProvider.overrideWithValue(db),
        sourceFamiliesProvider.overrideWithValue(const []),
      ];

  testWidgets('shows the view picker and new additions of the library', (tester) async {
    final manga = MangaRecord(source: 1, url: '/a', title: 'The Potion Contest', favorite: true, dateAdded: nowMillis() - 27000);
    db.write({'mangas'}, (raw) {
      raw.execute(
        'INSERT INTO mangas (${MangaRecord.columns.skip(1).join(', ')}) VALUES (${List.filled(MangaRecord.columns.length - 1, '?').join(', ')})',
        manga.values,
      );
    });
    await tester.pumpWidget(_app(overrides()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Recents'), findsOneWidget);
    for (final title in ['Grouped', 'All', 'History', 'Updates']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('New additions'), findsOneWidget);
    expect(find.text('The Potion Contest'), findsOneWidget);
    expect(find.textContaining('Added '), findsOneWidget);
  });

  testWidgets('an empty library says nothing was read recently', (tester) async {
    await tester.pumpWidget(_app(overrides()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Nothing read recently'), findsOneWidget);
  });

  test('options keep their own collapse default per view', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(recentsOptionsProvider.notifier);
    expect(container.read(recentsOptionsProvider).collapsedByDefault, isTrue);
    await notifier.update((o) => o.copyWith(viewType: RecentsViewType.history, collapseHistory: false));
    expect(container.read(recentsOptionsProvider).collapsedByDefault, isFalse);
    await notifier.update((o) => o.copyWith(viewType: RecentsViewType.updates));
    expect(container.read(recentsOptionsProvider).collapsedByDefault, isTrue);
    expect(container.read(recentsOptionsProvider).logic.historyGrouping, RecentsHistoryGrouping.byDay);
  });
}

// The "Select sources" page every migration starts with (iOS PreMigrationView) and the saved order behind it.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/sources/migration_logic.dart';
import 'package:yorin/features/sources/migration_pre_screen.dart';
import 'package:yorin/features/sources/sheet_frame.dart' show SwitchRow;
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/sources/manga_source.dart';

import '../harness.dart';

class _Src implements MangaSource {
  _Src(this.id, this.name, [this.lang = 'en']);
  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  @override
  SourceKind get kind => SourceKind.js;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(List<MangaSource> sources, SettingsStore store, Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return ProviderScope(
    overrides: [...sourceOverrides(sources), settingsStoreProvider.overrideWithValue(AsyncData(store)), deviceLanguageProvider.overrideWithValue('en')],
    child: YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), localizationsDelegates: l10nDelegates, supportedLocales: l10nLocales, home: home),
    ),
  );
}

void main() {
  final sources = <MangaSource>[_Src(1, 'Alpha'), _Src(2, 'Bravo'), _Src(3, 'Charlie'), _Src(4, 'Delta', 'fr')];

  group('MigrationSourceOrder', () {
    List<int> ids(List<MigrationSourceEntry> e) => [for (final x in e) x.source.id];

    test('with nothing saved every visible source is enabled, by language then name; own source and other languages left out', () {
      final entries = MigrationSourceOrder.entries(sources: sources, saved: '', hidden: {'3'}, languages: {'en'}, excluding: 1);
      expect(ids(entries), [2, 3]);
      expect([for (final e in entries) e.enabled], [true, false]);
    });

    test('the saved list gives the enabled sources in order, the rest follow disabled', () {
      final entries = MigrationSourceOrder.entries(sources: sources, saved: '3/1', hidden: const {}, languages: {'en', 'fr'});
      expect(ids(entries), [3, 1, 2, 4]);
      expect([for (final e in entries) e.enabled], [true, true, false, false]);
      expect(MigrationSourceOrder.encode(entries), '3/1');
    });
  });

  testWidgets('lists the other sources, switches them, and starts with the enabled ones in order', (tester) async {
    final store = SettingsStore(MemorySettingsBackend());
    List<MangaSource>? started;
    await tester.pumpWidget(_app(sources, store, PreMigrationScreen(excluding: 1, onStart: (s) => started = s)));
    await settle(tester);

    expect(find.text('Select sources'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing, reason: 'the series\' own source is left out');
    expect(find.text('Bravo'), findsOneWidget);
    expect(find.text('Charlie'), findsOneWidget);
    expect(find.text('Delta'), findsNothing, reason: 'French is not an enabled language');
    expect(find.text('Search 2 sources'), findsOneWidget);

    await tester.tap(find.byType(CupertinoSwitch).first);
    await settle(tester);
    expect(find.text('Search 1 source'), findsOneWidget);

    await tester.tap(find.text('Search 1 source'));
    await settle(tester);
    expect([for (final s in started!) s.id], [3]);
    expect(store.get(BrowseKeys.migrationSources), '3');
  });

  testWidgets('a saved choice is preselected next time', (tester) async {
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(BrowseKeys.migrationSources, '3');
    await tester.pumpWidget(_app(sources, store, PreMigrationScreen(onStart: (_) {})));
    await settle(tester);
    expect(find.text('Search 1 source'), findsOneWidget);
  });

  testWidgets('a batch shows its carry-over options and "Find N series on M sources"', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = SettingsStore(MemorySettingsBackend());
    await tester.pumpWidget(_app(sources, store, PreMigrationScreen(batchCount: 5, onStart: (_) {})));
    await settle(tester);
    expect(find.text('Find 5 series on 3 sources'), findsOneWidget);
    expect(find.text('Carry over'.toUpperCase()), findsOneWidget);
    expect(find.text('Migrate'), findsOneWidget);
    expect(find.text('Copy'), findsOneWidget);

    await tester.tap(find.text('Copy'));
    await settle(tester);
    expect(store.get(BrowseKeys.migrateReplace), isFalse);
    expect(find.text('Copy keeps the old entries in your library next to the new ones.'), findsOneWidget);
  });

  testWidgets('a batch with Migrate offers "Delete downloads of the old entries" (off), and Copy hides it', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = SettingsStore(MemorySettingsBackend());
    await tester.pumpWidget(_app(sources, store, PreMigrationScreen(batchCount: 5, onStart: (_) {})));
    await settle(tester);
    expect(BrowseKeys.migrateDeleteDownloads.name, 'migrate_delete_downloads');
    expect(find.text('Delete downloads of the old entries'), findsOneWidget);
    expect(store.get(BrowseKeys.migrateDeleteDownloads), isFalse);

    final row = find.ancestor(of: find.text('Delete downloads of the old entries'), matching: find.byType(SwitchRow));
    await tester.tap(find.descendant(of: row.first, matching: find.byType(CupertinoSwitch)));
    await settle(tester);
    expect(store.get(BrowseKeys.migrateDeleteDownloads), isTrue);

    await tester.tap(find.text('Copy'));
    await settle(tester);
    expect(find.text('Delete downloads of the old entries'), findsNothing);
  });
}

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/downloads/download_providers.dart';
import 'package:yorin/data/downloads/download_settings.dart' show downloadSettingsProvider;
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart' show AppTheme;
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/features/downloads/download_settings_screen.dart';
import 'package:yorin/features/downloads/media_storage_settings_screen.dart';
import 'package:yorin/features/settings/contributors/contributors.dart';
import 'package:yorin/features/settings/discord/discord_settings.dart';
import 'package:yorin/features/settings/smart_categories.dart';
import 'package:yorin/features/settings/smart_categories_screen.dart';
import 'package:yorin/features/settings/watching_player_section.dart';
import 'package:yorin/features/settings/widgets/settings_controls.dart';
import 'package:yorin/features/settings/widgets/settings_edit_row.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';
import 'package:yorin/features/settings/widgets/theme_grid.dart';
import 'package:yorin/player/player_settings.dart';

class _Harness extends ConsumerWidget {
  const _Harness(this.home);
  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = ref.watch(themeSettingsProvider).theme.palette(dark: false, amoled: false);
    return YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: home),
    );
  }
}

/// No cache, no bundled list and no network: nobody to credit.
class _Source extends ContributorsSource {
  const _Source();

  @override
  Future<String?> cached() async => null;
  @override
  Future<String?> bundled() async => null;
  @override
  Future<String?> fetch() async => null;
  @override
  Future<void> save(String text) async {}
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget home, {
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = SettingsStore(MemorySettingsBackend());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        contributorsSourceProvider.overrideWithValue(const _Source()),
        ...overrides,
      ],
      child: _Harness(home),
    ),
  );
  settle ? await tester.pumpAndSettle() : await tester.pump(const Duration(milliseconds: 500));
  return ProviderScope.containerOf(tester.element(find.byType(_Harness)));
}

void main() {
  group('Subtitle style (iOS SubtitleStyleControls, inPlayer: false)', () {
    testWidgets('a plain stack in native order, with segmented controls and colour swatches, no cards', (tester) async {
      final c = await _pump(tester, const SubtitleStyleSettingsScreen());
      expect(find.byType(SettingsGroup), findsNothing);
      const labels = ['SIZE', 'WEIGHT', 'TEXT COLOUR', 'BACKGROUND 0%', 'EDGE', 'POSITION'];
      final ys = [for (final l in labels) tester.getTopLeft(find.text(l)).dy];
      for (var i = 1; i < ys.length; i++) {
        expect(ys[i], greaterThan(ys[i - 1]), reason: labels[i]);
      }
      expect(find.byKey(const ValueKey('settings.subtitleStyle.weight')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings.subtitleStyle.edge')), findsOneWidget);
      expect(find.byType(SettingsPickerRow<SubtitleColor>), findsNothing);

      await tester.tap(find.byKey(const ValueKey('settings.subtitleStyle.color.yellow')));
      await tester.pumpAndSettle();
      final settings = c.read(playerSettingsProvider);
      expect(settings.subtitleColor, SubtitleColor.yellow);

      // Reset is plain accent text, not a destructive row.
      final reset = tester.widget<Text>(find.text('Reset to default'));
      expect(reset.style!.color, isNot(CupertinoColors.systemRed.color));
      await tester.tap(find.text('Reset to default'));
      await tester.pumpAndSettle();
      expect(settings.subtitleColor, SubtitleColor.white);
    });
  });

  group('Subtitle languages (iOS SubtitleLanguagesView)', () {
    testWidgets('sentence-case headers, drawer search, edit-mode rows with delete confirmation', (tester) async {
      final c = await _pump(tester, const SubtitleLanguagesScreen());
      final settings = c.read(playerSettingsProvider);
      settings.subtitleLanguages = ['en'];
      await tester.pumpAndSettle();

      expect(find.text('Your languages'), findsOneWidget);
      expect(find.text('All languages'), findsOneWidget);
      expect(find.text('YOUR LANGUAGES'), findsNothing);
      expect(find.byKey(const ValueKey('settings.subtitleLanguages.search')), findsOneWidget);
      expect(find.byType(SettingsEditRow), findsOneWidget);

      // Tapping the delete control reveals Delete; tapping that removes the language.
      await tester.tap(find.descendant(of: find.byType(SettingsEditRow), matching: find.byIcon(CupertinoIcons.minus_circle_fill)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(settings.subtitleLanguages, isEmpty);

      // Search filters the list.
      await tester.enterText(find.byType(EditableText).first, 'Japan');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('other-ja')), findsOneWidget);
      expect(find.byKey(const ValueKey('other-fr')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('other-ja')));
      await tester.pumpAndSettle();
      expect(settings.subtitleLanguages, ['ja']);
    });
  });

  testWidgets('Up next queue switches reschedule the overnight run at once', (tester) async {
    final calls = <(bool, bool)>[];
    final c = await _pump(
      tester,
      const DownloadSettingsScreen(),
      overrides: [
        categoriesProvider.overrideWith((ref) => Stream.value(const <CategoryRecord>[])),
        queueDownloadsSchedulerProvider.overrideWithValue(({required enabled, required onlyWhileCharging}) async {
          calls.add((enabled, onlyWhileCharging));
        }),
      ],
      settle: false,
    );
    Finder switchOf(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(SettingsSwitchRow)),
      matching: find.byType(SettingsSwitch),
    );
    await tester.tap(switchOf('Download ahead for Up next queue'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls.last.$1, isTrue);
    expect(c.read(downloadSettingsProvider).queueEnabled, isTrue);
    await tester.tap(switchOf('Only while charging'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls.last, (true, true));
  });

  testWidgets('Downloads and storage opens with a large title', (tester) async {
    await _pump(
      tester,
      const MediaStorageSettingsScreen(),
      overrides: [
        mediaDownloadCenterProvider.overrideWith((ref) => Completer<Never>().future),
        mediaDownloadItemsProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    expect(find.byType(YorinSliverNavigationBar), findsOneWidget);
  });

  testWidgets('the selected theme carries the drawn bold tick', (tester) async {
    await _pump(
      tester,
      Builder(
        builder: (context) => CupertinoPageScaffold(
          child: SingleChildScrollView(
            child: ThemeGrid(dark: false, selection: AppTheme.tachiyomi, onSelect: (_) {}),
          ),
        ),
      ),
    );
    final check = find.byKey(const ValueKey('themeGrid.check'));
    expect(check, findsOneWidget);
    final paint = tester.widget<CustomPaint>(find.descendant(of: check, matching: find.byType(CustomPaint)));
    expect(paint.painter, isA<ThemeCheckPainter>());
    expect(ThemeCheckPainter.strokeShare * 20, greaterThanOrEqualTo(2));
  });

  testWidgets('Discord: no credit means no gap under the Share footer', (tester) async {
    await _pump(
      tester,
      const DiscordSettingsScreen(),
      overrides: [discordLinkProvider.overrideWithValue(const DiscordSignedOut())],
    );
    final share = tester.widget<SettingsGroup>(find.byWidgetPredicate((w) => w is SettingsGroup && w.header == 'Share'));
    expect(share.footerBelow, isNull);
  });

  testWidgets('smart category rows carry the VoiceOver hint', (tester) async {
    final category = SmartCategory(id: 'S-1', name: 'Unread', rules: [SmartRule(SmartRuleKind.hasUnread)]);
    final handle = tester.ensureSemantics();
    final db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    addTearDown(db.close);
    final store = SettingsStore(MemorySettingsBackend());
    await store.set(SmartCategoryKeys.categories, SmartCategoryLogic.encode([category]));
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(AsyncData(store)),
          categoriesProvider.overrideWith((ref) => Stream.value(const <CategoryRecord>[])),
          libraryProvider.overrideWith((ref) => Stream.value(const [])),
          databaseProvider.overrideWithValue(db),
        ],
        child: const _Harness(SmartCategoriesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.byKey(const ValueKey('smartCategory.row.S-1')));
    expect(node.hint, 'Edits the smart category');
    handle.dispose();
  });
}

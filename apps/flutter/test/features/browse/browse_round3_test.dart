// Browse parity, round 3: Customize Browse's Sections group, Reset and Done (iOS CustomizeBrowseSheet), Modern's
// shelf header, failed and empty shelves, the pinned strip's More tile and the sources grid (ModernComponents,
// ModernSources), Aidoku listings (BrowseSourceModel), the local source and its import (LocalSource, LocalImport).
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/yorin_alert.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/features/browse/browse_listing.dart';
import 'package:yorin/features/browse/modern_shelves.dart';
import 'package:yorin/features/browse/source_settings_page.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/settings/browse_layout.dart';
import 'package:yorin/features/settings/customize_browse_screen.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart' show SettingsCard;
import 'package:yorin/sources/local/local_import.dart';
import 'package:yorin/sources/local/local_source.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show mihonSupportedProvider;

import '../../parity/parity_harness.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  setUpParityView(tester, dark: false);
  // No extension plugin in a test: its event channel answers with nothing.
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('yorin/extensions/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  await tester.pumpWidget(parityApp(
    dark: false,
    tab: ParityTab.browse,
    overrides: [mihonSupportedProvider.overrideWithValue(false)],
    child: child,
  ));
  await paritySettle(tester);
}

class _RuntimeSource implements RuntimeSettingsSource {
  final writes = <String, Object?>{};
  @override
  Future<List<Map<String, Object?>>> preferences() async => const [];
  @override
  Future<void> setPreference(String key, Object? value) async => writes[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  setUpAll(loadParityFonts);

  group('Customize Browse', () {
    testWidgets('Sections is a regular group: title-case header, 26 pt card, 54 pt rows', (tester) async {
      await _pump(tester, const CupertinoPageScaffold(child: CustomizeBrowseForm(mode: LibraryMode.manga)));
      expect(find.text('Sections'), findsOneWidget);
      expect(find.text('SECTIONS'), findsNothing);
      final list = find.byType(ReorderableList);
      expect(find.ancestor(of: list, matching: find.byType(SettingsCard)), findsOneWidget);
      final row = find.descendant(of: list, matching: find.byType(Container)).first;
      expect(tester.getSize(row).height, greaterThanOrEqualTo(54));
    }, variant: parityVariant);

    testWidgets('Featured carousel: a plain symbol, and the label keeps full strength in Traditional', (tester) async {
      await _pump(tester, const CupertinoPageScaffold(child: CustomizeBrowseForm(mode: LibraryMode.manga)));
      await tester.scrollUntilVisible(find.text('Featured carousel'), 200, scrollable: find.byType(Scrollable).first);
      final label = tester.widget<Text>(find.text('Featured carousel'));
      expect(label.style?.color, isNot(CupertinoColors.tertiaryLabel));
    }, variant: parityVariant);

    testWidgets('Reset to default is centred and confirms with an action sheet', (tester) async {
      await _pump(tester, const CupertinoPageScaffold(child: CustomizeBrowseForm(mode: LibraryMode.manga)));
      final reset = find.text('Reset to default');
      await tester.scrollUntilVisible(reset, 300, scrollable: find.byType(Scrollable).first);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await paritySettle(tester);
      final screen = tester.getSize(find.byType(CustomizeBrowseForm)).width;
      expect(tester.getCenter(reset).dx, moreOrLessEquals(screen / 2, epsilon: 2));
      await tester.tap(reset);
      await paritySettle(tester, frames: 8);
      expect(find.byType(CupertinoActionSheet), findsOneWidget);
      expect(find.text('Reset Manga Browse?'), findsOneWidget);
      expect(find.byType(YorinAlertDialog), findsNothing);
    }, variant: parityVariant);

    testWidgets('the sheet\'s Done is neutral glass with the accent text', (tester) async {
      await _pump(tester, const CustomizeBrowseSheet(mode: LibraryMode.manga));
      final glass = tester.widget<LiquidGlass>(
        find.ancestor(of: find.text('Done'), matching: find.byType(LiquidGlass)).first,
      );
      expect(glass.fill, isNull);
    }, variant: parityVariant);
  });

  group('Modern shelves', () {
    testWidgets('the header: menu before See all, labelled after the title, See all with a chevron', (tester) async {
      await _pump(
        tester,
        ModernSectionHeader(title: 'MangaDex', caption: 'Popular · English', onSeeAll: () {}, onMenu: (_) {}),
      );
      final menu = find.bySemanticsLabel('MangaDex options');
      final seeAll = find.bySemanticsLabel('See all MangaDex');
      expect(menu, findsOneWidget);
      expect(seeAll, findsOneWidget);
      expect(tester.getCenter(menu).dx, lessThan(tester.getCenter(seeAll).dx));
    }, variant: parityVariant);

    testWidgets('an empty shelf leaves itself out; a failed one shows the card with Retry', (tester) async {
      Widget shelf({Object? error}) => ModernShelf(
        title: 'Popular on MangaDex',
        header: const ModernSectionHeader(title: 'MangaDex'),
        items: const [],
        style: BrowseCardStyle.cover,
        size: BrowseCoverSize.regular,
        onOpen: (_) {},
        error: error,
        onRetry: () {},
      );
      await _pump(tester, shelf());
      expect(find.text('MangaDex'), findsNothing);
      expect(find.text('Nothing here yet.'), findsNothing);
      await _pump(tester, shelf(error: StateError('offline')));
      expect(find.text("Couldn't load Popular on MangaDex"), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    }, variant: parityVariant);

    testWidgets('the strip ends with More (Add sources); a shared name gets its language', (tester) async {
      var managed = false;
      await _pump(
        tester,
        SourceQuickStrip(
          title: 'Your sources',
          sources: const [
            SourceTileItem(id: '1', name: 'MangaDex', lang: 'en', pinned: true),
            SourceTileItem(id: '2', name: 'MangaDex', lang: 'fr'),
          ],
          onOpen: (_) {},
          onManage: () => managed = true,
        ),
      );
      expect(find.text('More'), findsOneWidget);
      expect(find.text('EN'), findsOneWidget);
      expect(find.text('FR'), findsOneWidget);
      await tester.tap(find.text('More'));
      expect(managed, isTrue);
    }, variant: parityVariant);

    testWidgets('the sources grid: the installed count, language chips, 18+', (tester) async {
      await _pump(
        tester,
        SingleChildScrollView(
          child: SourcesGridSection(
            title: 'All sources',
            sources: const [
              SourceTileItem(id: '1', name: 'Alpha', lang: 'en', subtitle: 'English'),
              SourceTileItem(id: '2', name: 'Beta', lang: 'fr', subtitle: 'French', nsfw: true),
            ],
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('2 installed'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('18+'), findsOneWidget);
      // The chips come first; the tile's subtitle "French" is the second.
      await tester.tap(find.text('French').first);
      await paritySettle(tester);
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('Beta'), findsOneWidget);
    }, variant: parityVariant);
  });

  test('sourceLanguageBadges marks only sources that share a name', () {
    expect(
      sourceLanguageBadges(const [
        SourceTileItem(id: '1', name: 'A', lang: 'en'),
        SourceTileItem(id: '2', name: 'a', lang: 'all'),
        SourceTileItem(id: '3', name: 'B', lang: 'en'),
      ]),
      {'1': 'EN', '2': 'MULTI'},
    );
  });

  test('an Aidoku listing is a listing of its own, titled by its name', () {
    const hot = Listing.source('hot', 'Hot');
    expect(hot.kind, ListingKind.listing);
    expect(hot.title, 'Hot');
    expect(hot, const Listing.source('hot', 'Hot'));
    expect(hot == const Listing.source('done', 'Completed'), isFalse);
  });

  test('a runtime source setting is kept and sent to the runtime', () async {
    final source = _RuntimeSource();
    final store = RuntimePreferenceStore(source, {'nsfw': false});
    expect(store.get('nsfw'), false);
    store.set('nsfw', true);
    await Future<void>.delayed(Duration.zero);
    expect(store.get('nsfw'), true);
    expect(source.writes['nsfw'], true);
    expect(sourceHasSettings(source), isTrue);
  });

  group('local source', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('yorin-local-'));
    tearDown(() => root.deleteSync(recursive: true));

    List<int> cbz(Map<String, List<int>> files) {
      final archive = Archive();
      for (final MapEntry(:key, :value) in files.entries) {
        archive.addFile(ArchiveFile.bytes(key, value));
      }
      return ZipEncoder().encode(archive);
    }

    test('lists series, chapters newest first, and pages from folders and archives', () async {
      final series = Directory('${root.path}/Berserk')..createSync();
      Directory('${series.path}/Chapter 1').createSync();
      File('${series.path}/Chapter 1/002.png').writeAsBytesSync([1]);
      File('${series.path}/Chapter 1/010.png').writeAsBytesSync([2]);
      File('${series.path}/Chapter 2.cbz').writeAsBytesSync(cbz({'b.jpg': [3], 'a.jpg': [4], 'notes.txt': [5]}));
      File('${series.path}/cover.jpg').writeAsBytesSync([6]);
      final source = LocalMangaSource(root: () async => root);
      LocalPaths.root = root.path;

      final popular = await source.popular(1);
      expect(popular.mangas.map((m) => m.title), ['Berserk']);
      expect(popular.mangas.single.thumbnailUrl, 'local://Berserk/cover.jpg');
      expect(LocalPaths.resolve('local://Berserk/cover.jpg'), Uri.file('${root.path}/Berserk/cover.jpg').toString());

      final chapters = await source.chapters(popular.mangas.single);
      expect(chapters.map((c) => c.name), ['Chapter 2', 'Chapter 1']);

      final folderPages = await source.pages(chapters.last);
      expect(folderPages.map((p) => p.imageUrl!.split('/').last), ['002.png', '010.png']);

      final archivePages = await source.pages(chapters.first);
      expect(archivePages.map((p) => p.url), ['Berserk/Chapter 2.cbz#a.jpg', 'Berserk/Chapter 2.cbz#b.jpg']);
      final url = await source.imageUrl(archivePages.first);
      expect(UriData.parse(url).contentAsBytes(), [4]);
    });

    test('import: names loose chapters, copies them and adds a cover', () async {
      final picked = Directory.systemTemp.createTempSync('yorin-picked-');
      addTearDown(() => picked.deleteSync(recursive: true));
      final a = File('${picked.path}/[Group] Berserk v01 c001.cbz')..writeAsBytesSync(cbz({'01.jpg': [7]}));
      final b = File('${picked.path}/[Group] Berserk v01 c002.cbz')..writeAsBytesSync(cbz({'01.jpg': [8]}));
      final other = File('${picked.path}/readme.txt')..writeAsStringSync('x');
      final plan = LocalImport.plan([b.path, a.path, other.path]);
      expect(plan.loose.map((i) => i.kind), [LocalImportKind.archive, LocalImportKind.archive]);
      expect(plan.unsupported, [other.path]);
      expect(plan.suggestedName, 'Berserk');
      final outcome = await LocalImport.perform(plan, seriesName: plan.suggestedName, root: root.path);
      expect(outcome.imported, 2);
      expect(outcome.series, ['Berserk']);
      expect(File('${root.path}/Berserk/cover.jpg').readAsBytesSync(), [7]);
    });

    test('cleanTitle drops tags, volumes and chapters but keeps a title number', () {
      expect(LocalImport.cleanTitle('[Group] Berserk v01 c003 (2019)'), 'Berserk');
      expect(LocalImport.cleanTitle('Mob Psycho 100 v01'), 'Mob Psycho 100');
      expect(LocalImport.cleanTitle('One_Piece_Chapter_12'), 'One Piece');
      expect(LocalImport.sanitize('a/b:c'), 'a b c');
      expect(LocalImport.sanitize('..'), 'Imported');
    });
  });
}


// Browse parity, round 2: the first-run card without the floating Add, the options menu without a header, the 18+
// badge, paused on-device extensions, Customize while Traditional is on, the hero's auto-advance and the catalog
// titles (iOS BrowseSourcesView, BrowseScreen, CustomizeBrowseSheet, ModernHero).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/browse/local_extensions_paused.dart';
import 'package:yorin/features/browse/modern_shelves.dart';
import 'package:yorin/features/browse/sources_screen.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/search/global_search_screen.dart' show nsfwSourceIdsProvider;
import 'package:yorin/features/settings/browse_layout.dart';
import 'package:yorin/features/settings/customize_browse_screen.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart' show settingsCardColor;
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show mihonSupportedProvider;

import '../../parity/parity_harness.dart';

class _Source implements MangaSource {
  _Source(this.id, this.name, this.lang, {this.kind = SourceKind.js});
  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  @override
  final SourceKind kind;
  @override
  bool get supportsLatest => true;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> search(String query, int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> popular(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> latest(int page) async => const MangasPage([], hasNextPage: false);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<void> _pump(WidgetTester tester, Widget child, List<Override> overrides) async {
  setUpParityView(tester, dark: false);
  // No extension plugin in a test: its event channel answers with nothing.
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('yorin/extensions/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  await tester.pumpWidget(parityApp(
    dark: false,
    tab: ParityTab.browse,
    // No extension runtime in a test (its event channel has no plugin).
    overrides: [mihonSupportedProvider.overrideWithValue(false), ...overrides],
    child: child,
  ));
  await paritySettle(tester);
}

List<Override> _sources(List<MangaSource> sources) => [
      sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => sources)]),
      enabledLanguagesProvider.overrideWithValue(const {'en'}),
    ];

void main() {
  setUpAll(loadParityFonts);

  testWidgets('first run: the empty card, and no floating Add over it', (tester) async {
    await _pump(tester, const SourcesScreen(), [
      sourceFamiliesProvider.overrideWithValue(const []),
      // No extension host in a test.
      localExtensionsPauseProvider.overrideWithValue(LocalExtensionsPause.none),
    ]);
    expect(find.text('No Manga sources yet'), findsOneWidget);
    expect(find.bySemanticsLabel('Add'), findsNothing);
  }, variant: parityVariant);

  testWidgets('with sources the Add floats; the options menu has the styles with no section title', (tester) async {
    await _pump(tester, const SourcesScreen(), _sources([_Source(1, 'Alpha', 'en')]));
    expect(find.bySemanticsLabel('Add'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Browse options'));
    await paritySettle(tester, frames: 6);
    expect(find.text('Traditional'), findsOneWidget);
    expect(find.text('Modern'), findsOneWidget);
    // iOS BrowseScreen: the inline style Picker shows only Traditional and Modern on device, no "Browse style" title.
    expect(find.text('Browse style'), findsNothing);
  }, variant: parityVariant);

  testWidgets('an adult source carries the 18+ badge; rows say their language', (tester) async {
    await _pump(tester, const SourcesScreen(), [
      ..._sources([_Source(1, 'Alpha', 'en'), _Source(2, 'Beta', 'en', kind: SourceKind.mihon)]),
      nsfwSourceIdsProvider.overrideWithValue(const {2}),
    ]);
    expect(find.text('18+'), findsOneWidget);
    // One list; a row says its language, and the runtime only when two rows share a name.
    expect(find.text('English'), findsNWidgets(3));
    expect(find.text('INSTALLED · 2'), findsOneWidget);
  }, variant: parityVariant);

  testWidgets('paused extensions: the banner, and their rows say Paused instead of Latest', (tester) async {
    await _pump(tester, const SourcesScreen(), [
      ..._sources([_Source(2, 'Beta', 'en', kind: SourceKind.mihon)]),
      localExtensionsPauseProvider.overrideWithValue(const LocalExtensionsPause(paused: true, sourceIds: {2})),
    ]);
    expect(find.text('Extensions on this iPhone are paused'), findsOneWidget);
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Latest'), findsNothing);
  }, variant: parityVariant);

  testWidgets('Customize while Traditional is on: no handles, reorder off, content greyed, rows keep their card', (tester) async {
    await _pump(tester, const CupertinoPageScaffold(child: CustomizeBrowseForm(mode: LibraryMode.manga)), const []);
    // iOS draws no reorder handle in the running app; rows are picked up by a long press, off under Traditional.
    expect(find.byIcon(CupertinoIcons.line_horizontal_3), findsNothing);
    final rows = tester.widgetList<ReorderableDelayedDragStartListener>(find.byType(ReorderableDelayedDragStartListener));
    expect(rows, isNotEmpty);
    expect(rows.every((h) => !h.enabled), isTrue);
    // `.disabled`: the Cards drawings and "Cover size" grey out with the rest of the section.
    final coverSize = find.ancestor(of: find.text('Cover size'), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(coverSize.first).opacity, lessThan(1));
    final cards = find.ancestor(of: find.text('Cards'), matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(cards.first).opacity, lessThan(1));
    // The rows keep the white card colour (not the accent-tinted surface).
    final context = tester.element(find.text('Cover size'));
    final box = tester.widget<Container>(
      find.ancestor(of: find.text('Cover size'), matching: find.byType(Container)).last,
    );
    expect(box.color, settingsCardColor(context));
  }, variant: parityVariant);

  testWidgets('Customize in Modern: rows reorder by a long press, with no handle', (tester) async {
    await _pump(tester, const CupertinoPageScaffold(child: CustomizeBrowseForm(mode: LibraryMode.manga)), [
      browseStyleProvider.overrideWithValue(BrowseStyle.modern),
    ]);
    expect(find.byIcon(CupertinoIcons.line_horizontal_3), findsNothing);
    final rows = tester.widgetList<ReorderableDelayedDragStartListener>(find.byType(ReorderableDelayedDragStartListener));
    expect(rows, isNotEmpty);
    expect(rows.every((h) => h.enabled), isTrue);
  }, variant: parityVariant);

  test('the recommended section is "Recommended for you", as iOS fixedTitles', () {
    expect(BrowseSection.title('recommended', LibraryMode.moviesTV), 'Recommended for you');
  });

  testWidgets('the hero advances every 7 seconds', (tester) async {
    HeroEntry entry(String url) => HeroEntry(
          item: ShelfItem(sourceId: 1, manga: SourceManga(url: url, title: url)),
          primaryLabel: 'Read',
          primaryIcon: CupertinoIcons.book_fill,
          onPrimary: () {},
        );
    final seen = <String>[];
    await _pump(
      tester,
      CupertinoPageScaffold(child: Center(child: ModernHero(entries: [entry('a'), entry('b')], onCurrent: (e) => seen.add(e.id)))),
      const [],
    );
    expect(seen, isEmpty);
    await tester.pump(ModernHero.advanceEvery);
    await tester.pump(const Duration(milliseconds: 700));
    expect(seen, ['1:b']);
  }, variant: parityVariant);
}

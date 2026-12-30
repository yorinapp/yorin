// Browse parity, round 5: the local source is never a Browse row nor a shelf (iOS `app.sources` leaves it out), so
// a first run shows the empty card; each source's icon comes from the source or its extension item; Open in
// WebView opens `app.referer` (the site with a trailing slash).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/browse/local_extensions_paused.dart';
import 'package:yorin/features/browse/sources_screen.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/settings/browse_layout.dart';
import 'package:yorin/features/sources/source_widgets.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/sources/local/local_source.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show mihonSupportedProvider;

import '../../parity/parity_harness.dart';

class _Source implements MangaSource, WebsiteSource {
  _Source(this.id, this.name, this.lang, {this.baseUrl});
  @override
  final int id;
  @override
  final String name;
  @override
  final String lang;
  @override
  final String? baseUrl;
  @override
  SourceKind get kind => SourceKind.js;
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

List<Override> _sources(List<MangaSource> sources, {Set<String> languages = const {'en', 'other'}}) => [
  sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => sources)]),
  enabledLanguagesProvider.overrideWithValue(languages),
  localExtensionsPauseProvider.overrideWithValue(LocalExtensionsPause.none),
];

Future<void> _pump(WidgetTester tester, Widget child, List<Override> overrides) async {
  setUpParityView(tester, dark: false);
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('yorin/extensions/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  await tester.pumpWidget(parityApp(
    dark: false,
    tab: ParityTab.browse,
    overrides: [mihonSupportedProvider.overrideWithValue(false), ...overrides],
    child: child,
  ));
  await paritySettle(tester);
}

void main() {
  test('Browse lists leave the local source out; a title from it still finds it by id', () {
    final local = LocalMangaSource();
    final container = ProviderContainer(overrides: _sources([local, _Source(1, 'Alpha', 'en')]));
    addTearDown(container.dispose);
    expect([for (final s in container.read(browseSourcesProvider)) s.id], [1]);
    expect(container.read(sourceByIdProvider(LocalMangaSource.sourceId)), same(local));
  });

  test('a source with no catalog entry takes its extension item icon (iOS SourceItem.iconURL)', () {
    final container = ProviderContainer(overrides: [
      catalogProvider.overrideWithValue(const []),
      installedExtensionsProvider.overrideWithValue(const [
        InstalledExtensionItem(
          id: 'mihon:x',
          runtime: CatalogRuntime.mihon,
          pkg: 'x',
          name: 'MangaDex',
          lang: 'all',
          versionName: '1',
          sourceIds: [5],
          sourceNames: ['MangaDex'],
          tabs: {SourcesTab.manga},
          iconUrl: 'https://example.org/mangadex.png',
        ),
      ]),
      ..._sources(const []),
    ]);
    addTearDown(container.dispose);
    expect(container.read(sourceIconsProvider)[5]?.url, 'https://example.org/mangadex.png');
  });

  test('Open in WebView opens the site with a trailing slash (iOS app.referer)', () {
    expect(sourceReferer(_Source(1, 'A', 'en', baseUrl: 'https://mangadex.org')), Uri.parse('https://mangadex.org/'));
    expect(sourceReferer(_Source(1, 'A', 'en', baseUrl: 'https://a.org/')), Uri.parse('https://a.org/'));
    expect(sourceReferer(_Source(1, 'A', 'en')), isNull);
  });

  group('widgets', () {
    setUpAll(loadParityFonts);

    testWidgets("Customize's Source shelves never offer the local source, even with 'other' on", (tester) async {
      const child = SizedBox();
      await _pump(tester, child, _sources([LocalMangaSource(), _Source(1, 'Alpha', 'en')]));
      final container = ProviderScope.containerOf(tester.element(find.byWidget(child)));
      final entries = container.read(browseCatalogProvider(LibraryMode.manga)).entries;
      expect([for (final e in entries) if (e.isShelf) e.title], ['Alpha']);
    });

    testWidgets('first run with only the local source: the empty card and no floating Add', (tester) async {
      await _pump(tester, const SourcesScreen(), _sources([LocalMangaSource()]));
      expect(find.text('No Manga sources yet'), findsOneWidget);
      expect(find.bySemanticsLabel('Add'), findsNothing);
    });

    testWidgets('the local source is never a row, and its OTHER section never shows', (tester) async {
      await _pump(tester, const SourcesScreen(), _sources([LocalMangaSource(), _Source(1, 'Alpha', 'en')]));
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Local source'), findsNothing);
      expect(find.text('OTHER'), findsNothing);
    });
  });
}

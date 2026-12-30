// Browse parity, round 4: the Movies & TV content keeps Modern's hero and pull to refresh (iOS ModernTVBrowseView),
// Books' Sources is Browse's list (BrowseSourcesView for .novels: kind chips, swipe Pin/Hide, the global hidden
// list), on-device anime sources in Modern and Customize (MediaHub.installed), language names
// (SourceSections.languageName), and "No installed sources match" only when no add-on matches either.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show EventChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/source_group_rows.dart' show sourceOriginsProvider;
import 'package:yorin/features/browse/browse_listing.dart';
import 'package:yorin/features/browse/browse_mode_content.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/browse/media_browse_sources.dart';
import 'package:yorin/features/browse/modern_shelves.dart' show ModernHeroLoading;
import 'package:yorin/features/browse/source_sections.dart' show languageName;
import 'package:yorin/features/browse/sources_screen.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/novels/browse/novel_browse_tab.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart';
import 'package:yorin/features/settings/browse_layout.dart';
import 'package:yorin/sources/demo/demo_source.dart';
import 'package:yorin/sources/media/media_providers.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show mihonSupportedProvider;
import 'package:yorin/sources/novel/novel_repo.dart';

import '../../parity/parity_harness.dart';
import '../harness.dart';

const _plugin = InstalledNovelPlugin(pluginId: 'royalroad', name: 'Royal Road', lang: 'en', version: '1.0', sha256: '');

class _Query extends BrowseSourcesQuery {
  _Query(this.text);
  final String text;
  @override
  String build() => text;
}

Future<ProviderContainer> _pump(WidgetTester tester, Widget child, {List<Override> overrides = const []}) async {
  setUpParityView(tester, dark: false);
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(
    const EventChannel('yorin/extensions/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  await tester.pumpWidget(parityApp(
    dark: false,
    tab: ParityTab.browse,
    overrides: [mihonSupportedProvider.overrideWithValue(false), ...overrides],
    child: CupertinoPageScaffold(child: child),
  ));
  await paritySettle(tester);
  return ProviderScope.containerOf(tester.element(find.byWidget(child)));
}

void main() {
  setUpAll(loadParityFonts);

  test('withSources keeps the Modern hero, pull to refresh and wrapper (iOS ModernTVBrowseView)', () async {
    Widget wrap(Widget child) => child;
    Future<void> refresh(WidgetRef ref) async {}
    final content = BrowseModeContent(
      modernHero: (context, ref) => const ModernHeroLoading(),
      modernRefresh: refresh,
      modernWrap: wrap,
      modernSection: (context, id, entry) => null,
      openSource: (context, id) {},
      discover: (_) => const SizedBox(),
    ).withSources((_) => const Text('sources'));
    expect(content.modernHero, isNotNull);
    expect(content.modernWrap, same(wrap));
    expect(content.modernSection, isNotNull);
    expect(content.openSource, isNotNull);
    expect(content.discover, isNotNull);
    expect(content.sources, isNotNull);
    expect(content.modernRefresh, same(refresh));
  });

  test('every language code gets its full name, as Locale.localizedString does', () {
    expect(languageName('bn'), 'Bangla');
    expect(languageName('ta'), 'Tamil');
    expect(languageName('lt'), 'Lithuanian');
    expect(languageName('sr'), 'Serbian');
    expect(languageName('es-419'), 'Spanish (Latin America)');
    expect(languageName('zh-Hans'), 'Chinese (Simplified)');
    expect(languageName('zh_TW'), 'Chinese (Taiwan)');
    expect(languageName('sr-Latn'), 'Serbian (Latin)');
    expect(languageName('nb'), 'Norwegian Bokmål');
    expect(languageName('all'), 'Multi');
    expect(languageName(''), 'Other');
  });

  test('Modern Anime and Customize list the Aniyomi sources on this device', () async {
    final container = ProviderContainer(overrides: [
      installedMediaSourcesProvider.overrideWith((ref) => Stream.value(const [])),
      sourceOriginsProvider.overrideWithValue(const {}),
      onDeviceAnimeSourcesProvider.overrideWithValue(const [
        OnDeviceMediaSource(id: 77, name: 'Anime X', lang: 'en'),
      ]),
    ]);
    addTearDown(container.dispose);
    container.listen(installedMediaSourcesProvider, (_, _) {});
    await container.read(installedMediaSourcesProvider.future);
    final pins = container.read(browseMediaPinSourcesProvider(LibraryMode.anime));
    expect(pins.map((p) => p.id), ['77']);
    expect(pins.single.subtitle, 'English');
    final catalog = container.read(browseCatalogProvider(LibraryMode.anime));
    expect(catalog.entry(BrowseSection.sourceShelf(77))?.title, 'Latest on Anime X');
  });

  test('a missing source says its extension is not installed (iOS BrowseSourceModel)', () async {
    final container = ProviderContainer(overrides: sourceOverrides([DemoSource()]));
    addTearDown(container.dispose);
    final provider = browseListingProvider(-424242);
    container.listen(provider, (_, _) {});
    await container.read(provider.notifier).show(const Listing.popular());
    expect('${container.read(provider).error}', contains("This source's extension is not installed."));
  });

  group('Books › Sources is Browse\'s list', () {
    final overrides = [
      novelInstalledSortedProvider.overrideWithValue(const [_plugin]),
      novelPluginsStartedProvider.overrideWithValue(true),
      novelCorruptProvider.overrideWithValue(const []),
    ];

    testWidgets('the search field, the kind chips and a row with Pin and Hide', (tester) async {
      final container = await _pump(tester, const NovelBrowseSourcesList(), overrides: overrides);
      expect(find.byType(BrowseSourcesList), findsOneWidget);
      expect(find.byType(MediaSourceRow), findsOneWidget);
      expect(find.text('Royal Road'), findsOneWidget);
      // "Show every type as tabs": the chips stay on Books, so another kind can be picked.
      await container.read(boolPrefProvider(BrowseKeys.everyTypeAsTabs).notifier).set(true);
      await paritySettle(tester);
      expect(find.byType(BrowseKindChips), findsOneWidget);
      // Hide (swipe or VoiceOver) uses the global hidden list, which Books follows.
      await container.read(sourcePrefsProvider).setHidden(_plugin.id, true);
      await paritySettle(tester);
      expect(find.text('Royal Road'), findsNothing);
    }, variant: parityVariant);

    testWidgets('"No installed sources match" waits for no add-on to match either', (tester) async {
      await _pump(
        tester,
        const BrowseSourcesList(mode: LibraryMode.novels, items: [], loaded: true, hasExtras: true, extrasMatch: true, children: []),
        overrides: [browseSourcesQueryProvider.overrideWith(() => _Query('zzz'))],
      );
      expect(find.textContaining('No installed sources match'), findsNothing);
    }, variant: parityVariant);

    testWidgets('with nothing matching, the message shows', (tester) async {
      await _pump(
        tester,
        const BrowseSourcesList(mode: LibraryMode.novels, items: [], loaded: true, hasExtras: true, children: []),
        overrides: [browseSourcesQueryProvider.overrideWith(() => _Query('zzz'))],
      );
      expect(find.textContaining('No installed sources match'), findsOneWidget);
    }, variant: parityVariant);
  });
}

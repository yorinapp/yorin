import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/features/novels/browse/novel_hub.dart' show novelCorruptProvider;
import 'package:yorin/features/sources/install_queue.dart';
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/features/sources/source_sheet.dart';
import 'package:yorin/features/sources/source_widgets.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/sources/js/js_extension_manager.dart';
import 'package:yorin/sources/js/js_sources_provider.dart';
import 'package:yorin/sources/media/media_providers.dart';
import 'package:yorin/sources/media/media_source_manager.dart';
import 'package:yorin/sources/mihon/aniyomi_media_source.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin/sources/novel/novel_providers.dart';
import 'package:yorin/sources/runtime/aix/aix_runtime.dart';
import 'package:yorin/sources/runtime/aix/aix_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class _Host implements ExtensionHost {
  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async => {'result': null};

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

InstalledExtensionItem _item(CatalogRuntime runtime, {String lang = 'en', String version = '1.4.2', Set<SourcesTab>? tabs, bool nsfw = false}) =>
    InstalledExtensionItem(
      id: '${runtime.name}:x',
      runtime: runtime,
      pkg: 'x',
      name: 'X',
      lang: lang,
      versionName: version,
      sourceIds: const [1, 2],
      sourceNames: const ['X'],
      tabs: tabs ?? const {SourcesTab.manga},
      nsfw: nsfw,
    );

Widget _themed(Widget child) {
  final palette = AppTheme.tachiyomi.palette(dark: false);
  return YorinTheme(
    palette: palette,
    dark: false,
    child: CupertinoApp(theme: cupertinoTheme(palette, dark: false), home: CupertinoPageScaffold(child: Center(child: child))),
  );
}

void main() {
  group('installed rows read as iOS SourceListItem', () {
    test('detail is the language, 18+ for adult manga packages, On this … for extensions on the device', () {
      expect(_item(CatalogRuntime.js).detail, 'English');
      expect(_item(CatalogRuntime.aidoku, lang: 'ja', nsfw: true).detail, 'Japanese · 18+');
      expect(_item(CatalogRuntime.mihon).detail, startsWith('English · On this '));
      expect(_item(CatalogRuntime.media, nsfw: true).detail, 'English');
    });

    test('version keeps the JS index form and adds v for the others', () {
      expect(_item(CatalogRuntime.js).version, '1.4.2');
      expect(_item(CatalogRuntime.aidoku, version: '15').version, 'v15');
      expect(_item(CatalogRuntime.novel).version, 'v1.4.2');
      expect(_item(CatalogRuntime.js, version: '').version, '');
    });

    test('badges', () {
      expect(_item(CatalogRuntime.mihon, tabs: const {SourcesTab.anime}).badge, 'ANIME');
      expect(_item(CatalogRuntime.media, tabs: const {SourcesTab.moviesTV}).badge, 'MOVIES & TV');
      expect(_item(CatalogRuntime.novel).badge, 'NOVEL');
      expect(swiftCapitalized('MOVIES & TV'), 'Movies & Tv');
    });
  });

  test('Aidoku entries read "Multi · v15"', () {
    final entry = AixListEntry(
      info: const AixSourceInfo(id: 'all.x', name: 'X', lang: 'all', version: 15),
      packageUrl: Uri.parse('https://lists.example/x.aix'),
    );
    expect(aidokuCatalogEntry(entry, repository: 'r', runnable: true).detail, 'Multi · v15');
  });

  test('a repository row detail says signed or unverified', () {
    expect(const RepoItem(url: 'u', name: 'n', runtime: CatalogRuntime.js, offered: 3, signed: true).detail, 'Manga repo · 3 sources · signed');
    expect(const RepoItem(url: 'u', name: 'n', runtime: CatalogRuntime.media, signed: false).detail, 'Anime and movie repo · unverified');
    expect(const RepoItem(url: 'u', name: 'n', runtime: CatalogRuntime.provider, skyStream: true).detail, 'SkyStream repo');
  });

  test('the health line takes the worst status by severity, with Unverified repo last', () {
    final item = _item(CatalogRuntime.media);
    expect(installedHealthLine(const SourceHealthState(), item).text, '');
    final unverified = InstalledExtensionItem(
      id: 'media:x', runtime: CatalogRuntime.media, pkg: 'x', name: 'X', lang: 'en', versionName: '1',
      sourceIds: const [1], sourceNames: const ['X'], tabs: const {SourcesTab.anime}, unverified: true,
    );
    expect(installedHealthLine(const SourceHealthState(), unverified).text, 'Unverified repo');
    expect(installedHealthLine(const SourceHealthState(), unverified).tone, HealthTone.warn);
  });

  test('an Aniyomi extension on this device is listed once, as its extension', () async {
    const info = MihonSourceInfo(id: 77, name: 'Anime X', lang: 'en', pkgName: 'eu.kanade.anime.x', family: MihonFamily.anime);
    final aniyomi = InstalledMediaSource(entry: AniyomiRepoEntry(info), sha256: '', host: AniyomiMediaBackend(info, _Host()).mediaHost());
    final container = ProviderContainer(overrides: [
      jsExtensionsProvider.overrideWith((ref) => Stream.value(const JsExtensionsState(loaded: true))),
      catalogProvider.overrideWithValue(const []),
      mihonInstalledProvider.overrideWith((ref) async => const [
            MihonInstalledExtension(
              pkgName: 'eu.kanade.anime.x', name: 'Anime X', versionName: '1.0', versionCode: 1, libVersion: 14,
              lang: 'en', sources: [info], family: MihonFamily.anime,
            ),
          ]),
      installedMediaSourcesProvider.overrideWith((ref) => Stream.value([aniyomi])),
      installedMediaOffersProvider.overrideWith((ref) => Stream.value(const [])),
      installedNovelPluginsProvider.overrideWith((ref) => Stream.value(const [])),
      novelCorruptProvider.overrideWithValue(const []),
      aixInstalledProvider.overrideWith((ref) async => const AixInstalled()),
    ]);
    addTearDown(container.dispose);
    container.listen(installedExtensionsProvider, (_, _) {});
    await container.read(jsExtensionsProvider.future);
    await container.read(mihonInstalledProvider.future);
    await container.read(installedMediaSourcesProvider.future);
    await container.read(installedNovelPluginsProvider.future);
    await container.read(aixInstalledProvider.future);
    final items = container.read(installedExtensionsProvider);
    expect(items.map((e) => e.id), ['mihon:eu.kanade.anime.x']);
    expect(items.single.badge, 'ANIME');
    expect(items.single.isAnimeOnDevice, isTrue);
  });

  group('SourceGetControl as iOS', () {
    testWidgets('idle is a solid primary capsule named by its title; failed is Retry, "Retry install"', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_themed(SourceGetControl(state: const InstallIdle(), onPressed: () => taps++)));
      expect(find.text('Install'), findsOneWidget);
      expect(find.bySemanticsLabel('Install'), findsOneWidget);
      await tester.tap(find.text('Install'));
      expect(taps, 1);
      final palette = AppTheme.tachiyomi.palette(dark: false);
      final capsule = tester.widget<Container>(find.ancestor(of: find.text('Install'), matching: find.byType(Container)).first);
      expect((capsule.decoration! as ShapeDecoration).color, palette.primary);

      await tester.pumpWidget(_themed(SourceGetControl(state: const InstallFailed('x'), onPressed: () {})));
      expect(find.text('Retry'), findsOneWidget);
      expect(find.bySemanticsLabel('Retry install'), findsOneWidget);
    });

    testWidgets('queued waits, downloading rings, done is a green check', (tester) async {
      await tester.pumpWidget(_themed(SourceGetControl(state: const InstallQueued(), onPressed: () {})));
      expect(find.text('Waiting'), findsOneWidget);

      await tester.pumpWidget(_themed(SourceGetControl(state: const InstallDownloading(0.5), onPressed: () {})));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Downloading, 50 percent'), findsOneWidget);

      await tester.pumpWidget(_themed(SourceGetControl(state: const InstallDone(), onPressed: () {})));
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.color!.toARGB32(), CupertinoColors.systemGreen.color.toARGB32());
      expect(icon.semanticLabel, 'Installed');
      expect(const InstallDownloading(0.2).isActive, isTrue);
    });
  });
}

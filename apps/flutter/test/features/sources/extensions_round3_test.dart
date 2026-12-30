import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/ios_type.dart';
import 'package:yorin/design/widgets/sf_symbol.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/features/media_providers/nuvio_plugins.dart' show NuvioRepoState;
import 'package:yorin/features/media_providers/providers.dart' show nuvioPluginsProvider, nuvioReposProvider;
import 'package:yorin/features/sources/source_health.dart';
import 'package:yorin/features/sources/sources_settings_screen.dart';
import 'package:yorin/features/stremio/core/stremio_addons.dart';
import 'package:yorin/features/stremio/core/stremio_manifest.dart';
import 'package:yorin/features/stremio/data/local_aniyomi_bridge.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';

class _Hub extends StremioHubNotifier {
  _Hub(this.fixed);
  final StremioHubState fixed;

  @override
  StremioHubState build() => fixed;
}

StremioAddonRef _torrentio() => StremioAddonRef(
      manifestUrl: 'https://torrentio.example/manifest.json',
      manifest: StremioManifest.parseText(
        '{"id":"org.example.torrentio","version":"1.0.0","name":"Torrentio","resources":["stream"],"types":["movie","series"],"catalogs":[]}',
      )!,
      position: 0,
    );

final _failing = SourceHealthRecord(outcomes: [
  for (var i = 0; i < 2; i++)
    SourceOutcome(date: DateTime(2026, 12, 1, 10, i), operation: SourceOperation.browse, error: SourceErrorKind.http(503)),
], failingSince: DateTime.now());

void main() {
  test('IosType carries SwiftUI tracking and leading per size (Dynamic Type, Large)', () {
    expect(IosType.subheadline.letterSpacing, -0.23);
    expect(IosType.subheadline.fontSize! * IosType.subheadline.height!, closeTo(20, 0.001));
    expect(IosType.footnote.letterSpacing, -0.08);
    expect(IosType.footnote.fontSize! * IosType.footnote.height!, closeTo(18, 0.001));
    expect(IosType.caption.letterSpacing, 0);
    expect(IosType.caption.fontSize! * IosType.caption.height!, closeTo(16, 0.001));
    expect(IosType.body.fontSize! * IosType.body.height!, closeTo(22, 0.001));
  });

  test('Aniyomi extensions on this device are not listed again as add-ons (iOS addonItems)', () async {
    final local = localAniyomiAddonRefs([
      const MihonInstalledExtension(
        pkgName: 'eu.kanade.tachiyomi.animeextension.all.exampleanime',
        name: 'Aniyomi: Example Anime',
        versionName: '14.3',
        versionCode: 3,
        libVersion: 14,
        lang: 'en',
        family: 'anime',
        sources: [MihonSourceInfo(id: 45, name: 'Example Anime', lang: 'en', family: 'anime')],
      ),
    ]).single;
    final torrentio = _torrentio();
    final container = ProviderContainer(overrides: [
      stremioHubProvider.overrideWith(() => _Hub(StremioHubState(addons: [
            InstalledStremioAddon(key: torrentio.manifestUrl, ref: torrentio, addedAt: 0),
            InstalledStremioAddon(key: local.manifestUrl, ref: local, addedAt: 0),
          ]))),
      stremioLocalAddonsProvider.overrideWithValue([local]),
      nuvioPluginsProvider.overrideWith((ref) => Completer<Never>().future),
      nuvioReposProvider.overrideWith((ref) => Stream.value(const <NuvioRepoState>[])),
    ]);
    addTearDown(container.dispose);
    final items = container.read(sourcesAddonItemsProvider);
    expect(items.map((i) => i.name), ['Torrentio']);
  });

  test('an add-on failing its health check reads Not loading, one that needs its link is a warning', () {
    final torrentio = _torrentio();
    final addon = InstalledStremioAddon(key: torrentio.manifestUrl, ref: torrentio, addedAt: 0);
    final failing = SourceHealthState(records: {stremioHealthId(torrentio.manifest.id): _failing});
    final line = addonHealthLine(failing, addon);
    expect(line.tone, HealthTone.bad);
    expect(line.text, 'Not loading · HTTP 503 · Browsing');
    expect(addonHealthLine(const SourceHealthState(), addon), SourceHealthLine.none);
    final setup = StremioAddonRef(manifestUrl: torrentio.manifestUrl, manifest: torrentio.manifest, needsSetup: true, position: 0);
    expect(addonHealthLine(const SourceHealthState(), InstalledStremioAddon(key: setup.manifestUrl, ref: setup, addedAt: 0)).tone, HealthTone.warn);
  });

  test('a server row takes the worst health of its sources, and Signed out (iOS health(ids:facts:))', () {
    final state = SourceHealthState(records: {7: _failing});
    expect(sourcesHealthLine(state, [3, 7]).tone, HealthTone.bad);
    expect(sourcesHealthLine(state, [3]), SourceHealthLine.none);
    final signedOut = sourcesHealthLine(state, [3], signedOut: true);
    expect((signedOut.text, signedOut.tone), ('Signed out', HealthTone.warn));
  });

  testWidgets('GlassIconButton draws an SF Symbol when given one (the Add sheet xmark)', (tester) async {
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        home: Center(
          child: GlassIconButton(icon: CupertinoIcons.xmark, symbol: 'xmark', iconSize: 17, onPressed: () {}),
        ),
      ),
    ));
    final symbol = tester.widget<SfSymbol>(find.byType(SfSymbol));
    expect((symbol.name, symbol.size, symbol.weight, symbol.fallback), ('xmark', 17.0, FontWeight.w500, CupertinoIcons.xmark));
  });
}

// Parity captures of Browse › Sources in Anime and Movies & TV, as `design-reference/ios-sim/browse-anime-light.png`
// and `design-reference/ios/browse-moviestv-light.png`: the installed Shiori Demo anime source under ENGLISH, no
// servers, and the bundled add-ons (Cinemeta and OpenSubtitles v3), which take no anime ids, so only Movies & TV lists
// them. Writes to `design-reference/flutter-ios/`.
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/browse/browse_mode_content.dart';
import 'package:yorin/features/browse/media_browse_sources.dart';
import 'package:yorin/features/browse/sources_screen.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/servers/servers.dart';
import 'package:yorin/features/stremio/core/stremio_addons.dart';
import 'package:yorin/features/stremio/core/stremio_defaults.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';
import 'package:yorin/features/stremio/ui/addons_ui.dart';

import '../parity_harness.dart';
import '../v-library/library_fixtures.dart' show fixedMode;

/// The bundled add-ons, installed, without touching the database or the network.
class _Hub extends StremioHubNotifier {
  @override
  StremioHubState build() => StremioHubState(
        started: true,
        addons: [
          for (final s in StremioDefaults.snapshots)
            InstalledStremioAddon(
              key: s.manifestUrl,
              ref: StremioAddonRef(manifestUrl: s.manifestUrl, manifest: s.manifest!, position: s.position),
              addedAt: 0,
            ),
        ],
      );

  @override
  Future<void> start() async {}
}

Widget _sources(LibraryMode mode) => SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MediaBrowseSourcesSections(mode: mode),
          const MediaServersBrowseSection(),
          const MediaSharesBrowseSection(),
          StremioBrowseAddonsSection(animeOnly: mode == LibraryMode.anime),
        ],
      ),
    );

List<Override> _overrides(LibraryMode mode) => [
      fixedMode(mode),
      browseModeContentProvider.overrideWithValue({
        mode: BrowseModeContent(discover: (_) => const SizedBox.expand(), sources: (_) => _sources(mode)),
      }),
      browseMediaSourcesProvider(LibraryMode.anime)
          .overrideWithValue(const [MediaSourceItem(id: 42, name: 'Shiori Demo', lang: 'en')]),
      browseMediaSourcesProvider(LibraryMode.moviesTV).overrideWithValue(const []),
      stremioHubProvider.overrideWith(_Hub.new),
      jellyfinHubProvider.overrideWith(_NoJellyfin.new),
      shareHubProvider.overrideWith(_NoShares.new),
    ];

class _NoJellyfin extends JellyfinHub {
  @override
  ServerList<JellyfinServerRecord> build() => const ServerList([]);
}

class _NoShares extends ShareHub {
  @override
  ServerList<ShareRecord> build() => const ServerList([]);
}

Future<void> _openSources(WidgetTester tester) async {
  await tester.tap(find.text('Sources'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadParityFonts);
  // The add-on logos go through the image cache, which asks path_provider for its folder.
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('yorin_browse_media');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
  });

  parityCapture(
    'browse-anime',
    tab: ParityTab.browse,
    overrides: _overrides(LibraryMode.anime),
    (context) => const SourcesScreen(),
    prepare: _openSources,
  );

  parityCapture(
    'browse-moviestv',
    tab: ParityTab.browse,
    overrides: _overrides(LibraryMode.moviesTV),
    (context) => const SourcesScreen(),
    prepare: _openSources,
  );

  testWidgets('Anime lists its sources and no empty server sections or add-ons without anime ids', (tester) async {
    setUpParityView(tester, dark: false);
    await tester.pumpWidget(parityApp(dark: false, tab: ParityTab.browse, overrides: _overrides(LibraryMode.anime), child: const SourcesScreen()));
    await paritySettle(tester);
    await _openSources(tester);
    await paritySettle(tester);
    expect(find.textContaining('INSTALLED · '), findsOneWidget);
    expect(find.text('Shiori Demo'), findsOneWidget);
    for (final gone in ['ADD-ONS', 'Cinemeta', 'Add server', 'YOUR SERVERS', 'SHARED FOLDERS']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  }, variant: parityVariant);

  testWidgets('Movies & TV lists every add-on', (tester) async {
    setUpParityView(tester, dark: false);
    await tester.pumpWidget(parityApp(dark: false, tab: ParityTab.browse, overrides: _overrides(LibraryMode.moviesTV), child: const SourcesScreen()));
    await paritySettle(tester);
    await _openSources(tester);
    await paritySettle(tester);
    expect(find.text('ADD-ONS'), findsOneWidget);
    expect(find.text('Cinemeta'), findsOneWidget);
    expect(find.text('OpenSubtitles v3'), findsOneWidget);
    expect(find.text('Add server'), findsNothing);
  }, variant: parityVariant);
}

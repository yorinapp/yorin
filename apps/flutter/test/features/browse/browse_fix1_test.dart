// Browse parity fixes (round 1 of the browse area): Modern's pinned strip order and titles, the media tiles' subtitle
// and language, Customize's Books catalog, titles, symbols and Traditional's dimmed handles, the "Try the new Browse"
// hint answered by picking Modern, Suwayomi's website, the filter sheet's Reset and the recent searches' swipe.
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/browse/browse_prefs.dart';
import 'package:yorin/features/browse/filter_sheet.dart';
import 'package:yorin/features/browse/modern_browse.dart' show modernQuickTiles;
import 'package:yorin/features/browse/modern_shelves.dart' show SourceTileItem;
import 'package:yorin/features/browse/source_listing_screen.dart' show SearchSuggestionsList;
import 'package:yorin/features/browse/swipe_actions.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/settings/browse_layout.dart';
import 'package:yorin/features/settings/customize_browse_screen.dart';
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart' show mihonSupportedProvider;
import 'package:yorin/sources/runtime/suwayomi/suwayomi_client.dart';

import '../../parity/parity_harness.dart';

void main() {
  group('Modern pinned strip (iOS ModernMediaSources.quick)', () {
    const tiles = [
      SourceTileItem(id: 'a', name: 'A'),
      SourceTileItem(id: 'b', name: 'B'),
      SourceTileItem(id: 'c', name: 'C'),
      SourceTileItem(id: 'd', name: 'D'),
    ];

    test('every source shows: the pinned first in pin order, marked pinned, then the others', () {
      final quick = modernQuickTiles(tiles, const ['c', 'a']);
      expect([for (final t in quick) t.id], ['c', 'a', 'b', 'd']);
      expect([for (final t in quick) t.pinned], [true, true, false, false]);
    });

    test('nothing pinned: all of them, unlimited, none with the pin badge', () {
      final many = [for (var i = 0; i < 9; i++) SourceTileItem(id: '$i', name: '$i')];
      final quick = modernQuickTiles(many, const []);
      expect(quick, hasLength(9));
      expect(quick.any((t) => t.pinned), isFalse);
    });
  });

  group('Customize Browse catalog (iOS CustomizeBrowseSheet)', () {
    test('Books holds only Continue, Pinned sources and All sources', () {
      expect(BrowseSection.defaultOrder(LibraryMode.novels), [
        BrowseSection.continueReading,
        BrowseSection.pinnedSources,
        BrowseSection.allSources,
      ]);
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
      );
      addTearDown(container.dispose);
      expect(container.read(browseCatalogProvider(LibraryMode.novels)).available, [
        BrowseSection.continueReading,
        BrowseSection.pinnedSources,
        BrowseSection.allSources,
      ]);
    });

    test('Continue reads "Continue watching" in every mode but manga', () {
      expect(BrowseSection.title(BrowseSection.continueReading, LibraryMode.manga), 'Continue reading');
      for (final mode in [LibraryMode.anime, LibraryMode.moviesTV, LibraryMode.novels]) {
        expect(BrowseSection.title(BrowseSection.continueReading, mode), 'Continue watching');
      }
    });

    test('the sections carry the native symbols', () {
      expect(BrowseSection.symbol(BrowseSection.continueReading), 'clock.arrow.circlepath');
      expect(BrowseSection.symbol('season'), 'leaf');
      expect(BrowseSection.symbol('top_rated'), 'trophy');
      expect(BrowseSection.symbol('source:12'), 'rectangle.stack');
    });
  });

  group('Try the new Browse hint (iOS BrowseStyleStore.style.didSet)', () {
    test('picking Modern answers the hint; going back to Traditional keeps it answered', () async {
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
      );
      addTearDown(container.dispose);
      final actions = container.read(browseLayoutActionsProvider);
      expect(container.read(boolPrefProvider(BrowseHintKeys.dismissed)), isFalse);
      await actions.setStyle(BrowseStyle.traditional);
      expect(container.read(boolPrefProvider(BrowseHintKeys.dismissed)), isFalse);
      await actions.setStyle(BrowseStyle.modern);
      await actions.setStyle(BrowseStyle.traditional);
      expect(container.read(browseStyleProvider), BrowseStyle.traditional);
      expect(container.read(boolPrefProvider(BrowseHintKeys.dismissed)), isTrue);
    });
  });

  test('a Suwayomi source opens its server in WebView (iOS SuwayomiSource.baseURL)', () {
    final source = SuwayomiSource(
      serverId: 1,
      serverName: 'Mac',
      info: const SuwayomiSourceInfo(id: '7', name: 'Site', lang: 'en', displayName: 'Site'),
      client: SuwayomiClient(base: 'http://mac.local:4567'),
    );
    expect(sourceWebsite(source), Uri.parse('http://mac.local:4567'));
  });

  group('widgets', () {
    setUpAll(loadParityFonts);

    testWidgets('Sections draw no drag handle; reordering is off under Traditional', (tester) async {
      setUpParityView(tester, dark: false);
      await tester.pumpWidget(
        parityApp(
          dark: false,
          tab: ParityTab.browse,
          overrides: [mihonSupportedProvider.overrideWithValue(false)],
          child: const CupertinoPageScaffold(child: CustomizeBrowseForm(mode: LibraryMode.manga)),
        ),
      );
      await paritySettle(tester);
      // iOS shows no handles in the running app (simulator check); a long press picks a row up.
      expect(find.byIcon(CupertinoIcons.line_horizontal_3), findsNothing);
      final listener = tester.widget<ReorderableDelayedDragStartListener>(find.byType(ReorderableDelayedDragStartListener).first);
      expect(listener.enabled, isFalse);
    });

    testWidgets("Reset redraws a text filter from the new state", (tester) async {
      var filter = <String, Object?>{'type': 'Text', 'name': 'Author', 'state': 'Oda'};
      late StateSetter setOuter;
      await tester.pumpWidget(
        CupertinoApp(
          home: CupertinoPageScaffold(
            child: StatefulBuilder(
              builder: (context, setState) {
                setOuter = setState;
                return FilterRow(filter: filter, onChanged: () {});
              },
            ),
          ),
        ),
      );
      expect(find.text('Oda'), findsOneWidget);
      setOuter(() => filter = <String, Object?>{'type': 'Text', 'name': 'Author', 'state': ''});
      await tester.pump();
      expect(find.text('Oda'), findsNothing);
    });

    testWidgets('a recent search can be swiped away (Remove)', (tester) async {
      final removed = <String>[];
      await tester.pumpWidget(
        CupertinoApp(
          home: CupertinoPageScaffold(
            child: ProviderScope(
              child: SearchSuggestionsList(
                suggestions: const ['one piece'],
                showClear: false,
                onSearch: (_) {},
                onRemove: removed.add,
                onClear: () {},
              ),
            ),
          ),
        ),
      );
      final row = find.byType(SwipeActionsRow);
      expect(row, findsOneWidget);
      expect(tester.widget<SwipeActionsRow>(row).actions.single.label, 'Remove');
      tester.widget<SwipeActionsRow>(row).actions.single.onTap();
      expect(removed, ['one piece']);
    });
  });
}

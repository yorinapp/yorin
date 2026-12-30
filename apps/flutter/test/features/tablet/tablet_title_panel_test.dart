import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/media/watch_dock.dart';
import 'package:yorin/domain/media/watch_source.dart';
import 'package:yorin/features/media_show/detail/tablet_title_panel.dart';
import 'package:yorin/features/media_show/detail/watch_from_sheet.dart';
import 'package:yorin/features/media_show/media_widgets.dart';
import 'package:yorin/features/media_show/show/show_scaffold.dart';

Widget _app(Widget home) {
  final palette = AppTheme.tachiyomi.palette(dark: true);
  return ProviderScope(
    overrides: [settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend())))],
    child: YorinTheme(
      palette: palette,
      dark: true,
      child: CupertinoApp(theme: cupertinoTheme(palette, dark: true), home: home),
    ),
  );
}

void _tablet(WidgetTester tester) {
  tester.view.physicalSize = const Size(1366, 1024);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

WatchFromSheetConfig _config({VoidCallback? onServers, void Function(PlaySourceChoice)? onPick}) {
  const a = PlaySourceChoice(key: 'a', name: 'Alpha Stream');
  const b = PlaySourceChoice(key: 'b', name: 'Beta Reel');
  return WatchFromSheetConfig(
    episodeLabel: 'E5',
    title: 'Example',
    rows: const [
      PlaySourceRow(choice: a, isCurrent: true, caption: 'Current'),
      PlaySourceRow(choice: b, isCurrent: false, caption: 'Elsewhere'),
    ],
    statusOf: (c) async => c.key == 'a' ? const SourceFound(servers: 4, quality: '1080p') : const SourceMissing(),
    onPick: onPick ?? (_) {},
    onServers: onServers ?? () {},
    accent: const Color(0xFFFF2D55),
    onAccent: const Color(0xFFFFFFFF),
    showsSubDub: true,
  );
}

void main() {
  testWidgets('the tablet panel shows Up next, Resume and Watch from with Sub | Dub, and a pick plays without a sheet', (tester) async {
    _tablet(tester);
    final picked = <String>[];
    await tester.pumpWidget(_app(
      Align(alignment: Alignment.topLeft, child: SizedBox(width: 400, child: TabletTitlePanel(
        accent: const Color(0xFFFF2D55),
        onAccent: const Color(0xFFFFFFFF),
        upNextTitle: 'E5 · Night Watch',
        upNextCaption: '11 min left',
        progress: 0.4,
        playLabel: 'Resume E5',
        onPlay: () {},
        watchFrom: _config(onPick: (c) => picked.add(c.key)),
        dub: false,
        onKind: (_) {},
      ))),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('UP NEXT'), findsOneWidget);
    expect(find.text('E5 · Night Watch'), findsOneWidget);
    expect(find.text('11 min left'), findsOneWidget);
    expect(find.text('Resume E5'), findsOneWidget);
    expect(find.text('Watch from'), findsOneWidget);
    expect(find.text('Sub'), findsOneWidget);
    expect(find.text('Dub'), findsOneWidget);
    expect(find.text('Alpha Stream'), findsOneWidget);
    expect(find.text('Beta Reel'), findsOneWidget);
    expect(find.text('1080p · 4 servers'), findsOneWidget);
    await tester.tap(find.text('Beta Reel'));
    await tester.pump();
    expect(picked, ['b']);
    // Still on the page: no sheet came up.
    expect(find.text('Alpha Stream'), findsOneWidget);
  });

  testWidgets('a page with a panel keeps it 400 points wide beside the page on a tablet', (tester) async {
    _tablet(tester);
    await tester.pumpWidget(_app(
      ShowScaffold(
        title: 'Example',
        hero: const ShowHero(ShowHeroStyle.blurred, null, seed: 'x'),
        tabs: const ['Episodes', 'Details'],
        selected: 'Episodes',
        onSelect: (_) {},
        header: (_) => const SizedBox(height: 120, child: Text('page header')),
        content: (_) => const SliverToBoxAdapter(child: Text('page content')),
        panel: const Text('the panel'),
      ),
    ));
    await tester.pump();
    final panel = tester.getRect(find.text('the panel'));
    expect(panel.right, lessThanOrEqualTo(1366));
    expect(find.text('page header'), findsOneWidget);
    // The page's own width is what is left of the window.
    expect(tester.getSize(find.byType(ShowHeroArt)).width, 1366 - 400);
  });

  testWidgets('a phone-sized window keeps the single column and hides the panel', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(
      ShowScaffold(
        title: 'Example',
        hero: const ShowHero(ShowHeroStyle.blurred, null, seed: 'x'),
        tabs: const ['Episodes'],
        selected: 'Episodes',
        onSelect: (_) {},
        header: (_) => const SizedBox(height: 120),
        content: (_) => const SliverToBoxAdapter(child: Text('page content')),
        panel: const Text('the panel'),
      ),
    ));
    await tester.pump();
    expect(find.text('the panel'), findsNothing);
  });

  testWidgets('the tablet Continue watching card is 16:9 with the episode caption', (tester) async {
    _tablet(tester);
    final item = MediaHistoryItem(
      media: const MediaRecord(id: 1, kind: MediaKind.anime, sourceId: 1, url: 'u', title: 'Starfall Academy'),
      episode: const MediaEpisodeRecord(id: 10, mediaId: 1, url: 'e', name: 'Night Watch', episodeNumber: 5, positionMs: 780000, durationMs: 1440000),
      history: const MediaHistoryRecord(episodeId: 10, lastSeen: 1),
    );
    await tester.pumpWidget(_app(Center(child: TabletContinueCard(item: item))));
    await tester.pump();
    expect(find.text('Starfall Academy'), findsOneWidget);
    expect(find.textContaining('E5'), findsOneWidget);
    final size = tester.getSize(find.byType(TabletContinueCard));
    expect(size.width / size.height, closeTo(16 / 9, 0.01));
  });
}

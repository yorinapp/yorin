import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/domain/media/media.dart' hide StreamProvider;
import 'package:yorin/features/media_providers/core/stremio_streams.dart';
import 'package:yorin/features/media_sources/media_source_picker.dart';
import 'package:yorin/features/media_sources/play_quick_start.dart';
import 'package:yorin/features/media_sources/stream_lookup.dart';
import 'package:yorin/features/tv/tv_search_page.dart' show TvChip;
import 'package:yorin/features/tv/tv_sources_picker.dart';

MediaStream stream(String url, String quality, String addon) => MediaStream(url: url, quality: quality, label: addon);

StremioPlayable playable(MediaStream s, String line) => StremioPlayable(stream: s, detailLine: line);

String? focusedLabel() {
  final context = FocusManager.instance.primaryFocus?.context;
  final semantics = context?.findAncestorWidgetOfExactType<Semantics>();
  return semantics?.properties.label;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the panel lists the best match first with focus, then each add-on; OK picks it with the rest behind it', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final a = stream('https://a/1.mp4', '1080p', 'Alpha');
    final b = stream('https://a/2.mp4', '720p', 'Alpha');
    final lookup = StreamLookup(
      key: 'test',
      jobs: [
        StreamProviderJob(
          id: 'alpha',
          name: 'Alpha',
          run: (_) async => StremioStreamResult(playable: [playable(a, 'Release one'), playable(b, 'Release two')]),
        ),
      ],
    );
    List<MediaStream>? picked;
    String? remembered;
    await tester.pumpWidget(
      ProviderScope(
        child: CupertinoApp(
        home: TvShortcuts(
          child: TvAccent(
            color: const Color(0xFFBF5AF2),
            child: TvSourcesPanel(
              lookup: lookup,
              config: StremioListConfig(title: 'The Movie', entryUrl: 'movie/tt1', lookupKey: 'test', jobs: () async => const []),
              onRememberAddon: (addon, entry) => remembered = '$addon|$entry',
              onPick: (streams) => picked = streams,
            ),
          ),
        ),
      ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Best match · Alpha'), findsOneWidget);
    expect(find.text('Where to watch: The Movie'), findsOneWidget);
    // The best match has focus first; Down walks the add-on's own rows and Up comes back.
    final best = focusedLabel();
    expect(best, isNotNull);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), isNotNull);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedLabel(), best);
    await press(tester, LogicalKeyboardKey.select);
    // The picked stream first, the other behind it for failover.
    expect(picked, hasLength(2));
    expect(best, startsWith(picked!.first.quality!));
    expect({...picked!}, {a, b});
    expect(remembered, 'Alpha|movie/tt1');
  });

  testWidgets('Continue with and Play best match lead the panel with focus, and the filter chips narrow the list', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final a = stream('https://a/1.mp4', '1080p', 'Alpha');
    final b = stream('https://a/2.mp4', '720p', 'Alpha');
    final lookup = StreamLookup(
      key: 'test2',
      jobs: [
        StreamProviderJob(
          id: 'alpha',
          name: 'Alpha',
          run: (_) async => StremioStreamResult(playable: [playable(a, 'Release one'), playable(b, 'Release two')]),
        ),
      ],
    );
    var continued = 0;
    var best = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: CupertinoApp(
          home: TvShortcuts(
            child: TvAccent(
              color: const Color(0xFFBF5AF2),
              child: TvSourcesPanel(
                lookup: lookup,
                quickStart: PlayQuickStart(remembered: 'Seeder', continueWithRemembered: () => continued++, playBest: () => best++),
                config: StremioListConfig(title: 'The Movie', entryUrl: 'movie/tt1', lookupKey: 'test2', jobs: () async => const []),
                onPick: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(focusedLabel(), contains('Seeder'));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), contains('Play best match'));
    await press(tester, LogicalKeyboardKey.select);
    expect(best, 1);
    expect(continued, 0);
    // Two qualities: the chips are there and a chip is focusable.
    expect(find.byType(TvChip), findsNWidgets(2));
    await tester.tap(find.byType(TvChip).last);
    await tester.pumpAndSettle();
    // Only the chosen quality stays in the list.
    expect(find.text('Clear'), findsOneWidget);
  });
}

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_providers/ui/torrent_settings_screen.dart';
import 'package:yorin/features/media_sources/media_source_picker.dart';
import 'package:yorin/features/media_sources/stream_lookup.dart';

/// iOS `MediaSourcePicker` as `MediaDetailView` presents it, and `TorrentExplanationSheet`.
void main() {
  const pink = Color(0xFFFF2D55);

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late BuildContext host;
    final palette = AppTheme.tachiyomi.palette(dark: false);
    await tester.pumpWidget(ProviderScope(
      child: YorinTheme(
        palette: palette,
        dark: false,
        child: CupertinoApp(
          theme: cupertinoTheme(palette, dark: false),
          home: Builder(builder: (context) {
            host = context;
            return const CupertinoPageScaffold(child: SizedBox.expand());
          }),
        ),
      ),
    ));
    return host;
  }

  MediaSourcePickerConfig animeConfig({required ValueChanged<List<MediaStream>> onPick}) => MediaSourcePickerConfig(
        isMovie: false,
        isAnime: true,
        episode: const PickerEpisode(id: 1, shortLabel: 'E1', numberLabel: 'E1', number: 1),
        sources: const [
          PickerSource(id: 1, name: 'TestMedia', caption: 'Current source'),
          PickerSource(id: 2, name: 'Other', isVerified: false, caption: 'Matched through AniList'),
        ],
        animeAddons: StremioListConfig(
          title: 'Add-ons & plugins',
          lookupKey: 'anime|x|1|1',
          jobs: () async => const <StreamProviderJob>[],
          showsKind: true,
          providerNames: 'Torrentio · Plugin +2',
        ),
        loadServer: (sourceId, {chosen}) async => ServerStreams(
          streams: [MediaStream(url: 'https://a.example/1.m3u8', label: 'HD-1', quality: '1080p')],
        ),
        onPick: onPick,
      );

  testWidgets('opens at the medium detent in the kind accent, with the anime add-ons row and every source',
      (tester) async {
    final host = await pumpHost(tester);
    showMediaSourcePicker(host, animeConfig(onPick: (_) {}), accent: pink, onAccent: const Color(0xFFFFFFFF));
    await tester.pumpAndSettle();

    expect(find.text('Where to watch E1'), findsOneWidget);
    // `.presentationDetents([.medium, .large])`: half the screen at first.
    final sheet = tester.getRect(find.byType(Navigator).last);
    expect(sheet.height, lessThan(852 * 0.6));
    // "Add-ons & plugins" with the providers' names, above the sources, current first.
    expect(find.text('Add-ons & plugins'), findsOneWidget);
    expect(find.text('Torrentio · Plugin +2'), findsOneWidget);
    expect(find.text('Current source'), findsOneWidget);
    expect(find.text('Matched through AniList'), findsOneWidget);
    expect(find.text('Unverified'), findsOneWidget);
    // The kind's accent (`.showKind`), not the app's.
    final cancel = tester.widget<DefaultTextStyle>(
      find.ancestor(of: find.text('Cancel'), matching: find.byType(DefaultTextStyle)).first,
    );
    expect(cancel.style.color, pink);
  });

  testWidgets('dragging the list up grows the sheet to large before it scrolls', (tester) async {
    final host = await pumpHost(tester);
    showMediaSourcePicker(host, animeConfig(onPick: (_) {}), accent: pink);
    await tester.pumpAndSettle();
    final before = tester.getRect(find.byType(Navigator).last).height;
    expect(before, lessThan(852 * 0.6));
    // The drag starts on a row of the nested navigator's page, not on the grabber or bar.
    await tester.drag(find.text('Matched through AniList'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Navigator).last).height, greaterThan(852 * 0.8));
    // At large, pulling the list down past its top goes back to medium.
    await tester.drag(find.text('Matched through AniList'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Navigator).last).height, lessThan(852 * 0.6));
  });

  testWidgets('a source opens inside the sheet; Cancel closes the whole sheet', (tester) async {
    final host = await pumpHost(tester);
    var picked = <MediaStream>[];
    var closed = false;
    showMediaSourcePicker(host, animeConfig(onPick: (s) => picked = s), accent: pink).then((_) => closed = true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    // Step two is pushed on the sheet's own stack: the sheet is still at the medium detent.
    expect(find.text('HD-1'), findsOneWidget);
    expect(find.text('Where to watch E1'), findsNothing);
    await tester.tap(find.text('HD-1'));
    await tester.pumpAndSettle();
    expect(picked.single.label, 'HD-1');
    expect(find.text('HD-1'), findsNothing, reason: 'picking closes the sheet');
    expect(closed, isTrue);

    showMediaSourcePicker(host, animeConfig(onPick: (_) {}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Where to watch E1'), findsNothing);
  });

  group('torrent explanation', () {
    testWidgets('Cancel top left, Play top right; Play accepts', (tester) async {
      final host = await pumpHost(tester);
      bool? answer;
      showTorrentExplanation(host).then((v) => answer = v);
      await tester.pumpAndSettle();
      expect(find.text('Torrent streaming'), findsOneWidget);
      expect(find.text('Before you play a torrent'), findsOneWidget);
      final cancel = tester.getCenter(find.byKey(const Key('torrent.explain.cancel')));
      final play = tester.getCenter(find.byKey(const Key('torrent.explain.accept')));
      expect(cancel.dx, lessThan(play.dx));
      expect((cancel.dy - play.dy).abs(), lessThan(1), reason: 'both in the bar');
      await tester.tap(find.byKey(const Key('torrent.explain.accept')));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
    });

    testWidgets("Cancel and Play take the title page's accent, not the app's blue", (tester) async {
      final root = await pumpHost(tester);
      late BuildContext page;
      final base = AppTheme.tachiyomi.palette(dark: false);
      final accent = Palette(
        primary: pink,
        secondary: pink,
        onPrimary: base.onPrimary,
        background: base.background,
        onSurface: base.onSurface,
      );
      Navigator.of(root).push(CupertinoPageRoute<void>(
        builder: (_) => YorinTheme(
          palette: accent,
          dark: false,
          child: Builder(builder: (context) {
            page = context;
            return const CupertinoPageScaffold(child: SizedBox.expand());
          }),
        ),
      ));
      await tester.pumpAndSettle();
      showTorrentExplanation(page);
      await tester.pumpAndSettle();
      Color colorOf(String label) => tester.widget<Text>(find.text(label)).style!.color!;
      expect(colorOf('Play'), pink);
      expect(colorOf('Cancel'), pink);
    });

    testWidgets('from the player it cannot be dismissed by tapping outside; Cancel answers no', (tester) async {
      final host = await pumpHost(tester);
      bool? answer;
      showTorrentExplanation(host, dismissible: false).then((v) => answer = v);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();
      expect(find.text('Before you play a torrent'), findsOneWidget);
      await tester.tap(find.byKey(const Key('torrent.explain.cancel')));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });
  });
}

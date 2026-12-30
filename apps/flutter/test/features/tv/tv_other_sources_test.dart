import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/tv/tv.dart';
import 'package:yorin/domain/media/media.dart' hide StreamProvider;
import 'package:yorin/features/media_sources/media_source_picker.dart';
import 'package:yorin/features/tv/tv_other_sources.dart';

String? focusedLabel() {
  final context = FocusManager.instance.primaryFocus?.context;
  return context?.findAncestorWidgetOfExactType<Semantics>()?.properties.label;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> open(WidgetTester tester, MediaSourcePickerConfig config, List<List<MediaStream>> picks) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: CupertinoApp(
      home: TvShortcuts(child: TvAccent(color: const Color(0xFFBF5AF2), child: TvOtherSources(config: config, onPick: picks.add))),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

MediaSourcePickerConfig config(List<List<MediaStream>> picks, {ServerStreams? answer}) => MediaSourcePickerConfig(
      isMovie: false,
      isAnime: true,
      episode: const PickerEpisode(id: 1, shortLabel: 'E1', numberLabel: 'E1', season: 1, number: 1),
      onPick: picks.add,
      sources: const [
        PickerSource(id: 1, name: 'Source One', caption: 'Current source'),
        PickerSource(id: 2, name: 'Source Two', caption: 'Matched through AniList'),
      ],
      loadServer: (id, {chosen}) async =>
          answer ?? ServerStreams(streams: [MediaStream(url: 'https://a/$id.mp4', quality: '1080p', label: 'Server $id')]),
    );

void main() {
  testWidgets('the sources are rows the D-pad reaches; OK opens one and OK on a stream picks it; Back returns', (tester) async {
    final picks = <List<MediaStream>>[];
    await open(tester, config(picks), picks);
    expect(focusedLabel(), contains('Source One'));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), contains('Source Two'));
    await press(tester, LogicalKeyboardKey.select);
    expect(find.textContaining('1080p'), findsOneWidget);
    expect(focusedLabel(), contains('1080p'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Source Two'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.select);
    expect(picks.single.single.url, 'https://a/2.mp4');
  });

  testWidgets('a source without its entry offers Choose manually, focused', (tester) async {
    final picks = <List<MediaStream>>[];
    final c = MediaSourcePickerConfig(
      isMovie: false,
      isAnime: true,
      episode: const PickerEpisode(id: 1, shortLabel: 'E1', numberLabel: 'E1', season: 1, number: 1),
      onPick: picks.add,
      sources: const [PickerSource(id: 2, name: 'Source Two')],
      chooseEntryManually: (id) async => null,
      loadServer: (id, {chosen}) async => const ServerStreams(entry: ServerEntryNotFound(title: 'Show', source: 'Source Two')),
    );
    await open(tester, c, picks);
    await press(tester, LogicalKeyboardKey.select);
    expect(focusedLabel(), contains('manually'));
  });
}

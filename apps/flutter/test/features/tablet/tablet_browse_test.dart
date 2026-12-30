import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/settings/setting_keys.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/features/browse/tablet_browse.dart';
import 'package:yorin/sources/js/js_sources_provider.dart' show jsStorageDirectoryProvider;
import 'package:yorin/sources/manga_source.dart';
import 'package:yorin/sources/runtime/runtime_providers.dart' show sourceRuntimeDirectoryProvider;

class _Source implements MangaSource {
  _Source(this.id, this.name, {this.hasLatest = false});
  @override
  final int id;
  @override
  final String name;
  final bool hasLatest;
  @override
  String get lang => 'en';
  @override
  SourceKind get kind => SourceKind.js;
  @override
  bool get supportsLatest => hasLatest;
  @override
  Map<String, String> get headers => const {};
  @override
  Future<MangasPage> popular(int page) async => MangasPage([for (var i = 1; i <= 6; i++) SourceManga(url: '/$name/$i', title: '$name title $i')], hasNextPage: false);
  @override
  @override
  Future<MangasPage> search(String query, int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<MangasPage> latest(int page) async => const MangasPage([], hasNextPage: false);
  @override
  Future<SourceManga> details(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => throw UnimplementedError();
  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) => throw UnimplementedError();
  @override
  Future<String> imageUrl(ReaderPage page) => throw UnimplementedError();
}

Future<void> _pump(WidgetTester tester, Size size, {List<Override> overrides = const []}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final palette = AppTheme.tachiyomi.palette(dark: true);
  final store = SettingsStore(MemorySettingsBackend());
  await store.set(SettingKeys.pinnedSources, ['2']);
  final sources = <MangaSource>[_Source(1, 'Alpha Reader'), _Source(2, 'Beta Pages', hasLatest: true), _Source(3, 'Gamma Scans')];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(AsyncData(store)),
        jsStorageDirectoryProvider.overrideWithValue(AsyncData(Directory.systemTemp)),
        sourceRuntimeDirectoryProvider.overrideWithValue(AsyncData(Directory.systemTemp)),
        libraryProvider.overrideWith((ref) => Stream.value(const [])),
        sourceFamiliesProvider.overrideWithValue([Provider<List<MangaSource>>((ref) => sources)]),
        ...overrides,
      ],
      child: YorinTheme(
        palette: palette,
        dark: true,
        child: CupertinoApp(theme: cupertinoTheme(palette, dark: true), home: const BrowseRoot()),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('on a tablet Browse is the source list beside the picked source\'s catalogue', (tester) async {
    await _pump(tester, const Size(1106, 1024));
    // The list: pinned first, then the rest, with the language line.
    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('Manga sources'), findsOneWidget);
    expect(find.text('Filter sources'), findsOneWidget);
    expect(find.text('PINNED'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Beta Pages').first).dy, lessThan(tester.getTopLeft(find.text('Alpha Reader')).dy));
    expect(find.text('Gamma Scans'), findsOneWidget);
    // The first pinned source's catalogue is on the right: Popular | Latest, search, and its titles.
    expect(find.text('Popular'), findsOneWidget);
    expect(find.text('Latest'), findsOneWidget);
    expect(find.text('Search Beta Pages'), findsOneWidget);
    expect(find.text('Beta Pages title 1'), findsOneWidget);
  });

  testWidgets('picking another source swaps the catalogue, and the filter field narrows the list', (tester) async {
    await _pump(tester, const Size(1106, 1024));
    await tester.tap(find.text('Gamma Scans'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Gamma Scans title 1'), findsOneWidget);
    expect(find.text('Beta Pages title 1'), findsNothing);
    await tester.enterText(find.byType(CupertinoSearchTextField).first, 'alpha');
    await tester.pump();
    expect(find.text('Alpha Reader'), findsOneWidget);
    expect(find.text('Beta Pages'), findsNothing);
  });

  testWidgets('the sources column collapses to its toggle, gives the width to the catalogue and remembers it', (tester) async {
    await _pump(tester, const Size(1366, 1024));
    final before = tester.getTopLeft(find.text('Popular')).dx;
    expect(find.text('Filter sources'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Hide sources'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Filter sources'), findsNothing);
    expect(find.bySemanticsLabel('Show sources'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Popular')).dx, lessThan(before));
    expect(find.text('Beta Pages title 1'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Show sources'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Filter sources'), findsOneWidget);
  });

  testWidgets('a phone keeps Browse as it was', (tester) async {
    await _pump(tester, const Size(402, 874));
    expect(find.text('Manga sources'), findsNothing);
    expect(find.text('Filter sources'), findsNothing);
  });
}

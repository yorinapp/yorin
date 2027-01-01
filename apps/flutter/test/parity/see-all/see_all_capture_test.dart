// Captures of the See all grid and its states at 390x844, as the boards in `docs/design/see-all/i-iphone-seeall-*`.
// Writes to the folder in YORIN_SHOTS (a temp folder without it); asserts the states' texts, not pixels.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_show/catalog/catalog_models.dart';
import 'package:yorin/features/media_show/discover/discover_grid_screen.dart';
import 'package:yorin/features/media_show/discover/see_all/see_all_feed.dart';
import 'package:yorin/features/media_show/discover/see_all/see_all_model.dart';

import '../parity_harness.dart';

const _size = Size(390, 844);
final _out = Platform.environment['YORIN_SHOTS'] ?? Directory.systemTemp.createTempSync('yorin_see_all').path;

const _names = ['Glass Harbor', 'The Long Orbit', 'Quiet Engines', 'Saltwater Kings', 'Paper Lanterns of the North'];

List<SeeAllEntry> _entries(int count) => [
      for (var i = 0; i < count; i++)
        SeeAllCatalogEntry(CatalogMedia(
          id: i + 1,
          english: _names[i % _names.length],
          format: 'MOVIE',
          year: 2026,
          seasonYear: 2026,
          averageScore: 66 + i,
        )),
    ];

class _Fixed extends SeeAllNotifier {
  _Fixed(super.feed, this.fixed);
  final SeeAllState fixed;

  @override
  SeeAllState build() => fixed;

  @override
  Future<void> loadMore() async {}
}

const _plain = AniListFeed('Trending now', CatalogQuery(sort: CatalogSort.trending));
const _filtered = AniListFeed('Trending now', CatalogQuery(sort: CatalogSort.trending, year: 2026, genre: 'Sci-Fi'));

Future<void> _show(WidgetTester tester, bool dark, SeeAllFeed feed, SeeAllState state) async {
  setUpParityView(tester, dark: dark);
  tester.view.physicalSize = _size * parityPixelRatio;
  tester.view.display.size = _size * parityPixelRatio;
  tester.view.padding = const FakeViewPadding(top: 150, bottom: 102);
  tester.view.viewPadding = const FakeViewPadding(top: 150, bottom: 102);
  final List<Override> overrides = [
    ...parityEmptyDatabase(dark),
    seeAllProvider(feed).overrideWith(() => _Fixed(feed, state)),
  ];
  await tester.pumpWidget(parityApp(dark: dark, pushed: true, overrides: overrides, child: DiscoverGridScreen(feed: feed)));
  await paritySettle(tester);
}

Future<void> _save(WidgetTester tester, String name) async {
  final boundary = parityBoundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(loadParityFonts);

  for (final dark in const [false, true]) {
    final suffix = dark ? 'dark' : 'light';
    void shot(String name, SeeAllFeed feed, SeeAllState state, Future<void> Function(WidgetTester) check) {
      testWidgets('see all $name ($suffix)', (tester) async {
        await _show(tester, dark, feed, state);
        await check(tester);
        await _save(tester, 'see-all-$name-$suffix');
      }, variant: parityVariant);
    }

    shot('grid', _plain, SeeAllState(entries: _entries(15), page: 1), (tester) async {
      final posters = find.text('Glass Harbor');
      expect(posters, findsWidgets);
      final row = [for (final n in _names.take(3)) tester.getTopLeft(find.text(n).first).dy];
      expect(row.toSet(), hasLength(1), reason: 'three columns');
      expect(tester.getTopLeft(find.text(_names[3]).first).dy, greaterThan(row.first));
      expect(find.bySemanticsLabel('Clear filters'), findsNothing);
    });

    shot('filtered', _filtered, SeeAllState(entries: _entries(9), page: 1), (tester) async {
      final xs = [
        tester.getTopLeft(find.bySemanticsLabel('Clear filters')).dx,
        for (final label in ['Trending', '2026']) tester.getTopLeft(find.text(label)).dx,
      ];
      expect(xs, [...xs]..sort(), reason: 'Clear, Sort, Year');
    });

    shot('menu', _filtered, SeeAllState(entries: _entries(9), page: 1), (tester) async {
      await tester.drag(find.text('2026'), const Offset(-400, 0));
      await paritySettle(tester);
      await tester.tap(find.text('Sci-Fi'));
      await paritySettle(tester);
      expect(find.text('Any'), findsOneWidget);
      expect(find.text('Action'), findsOneWidget);
    });

    shot('loading', _plain, const SeeAllState(loading: true), (tester) async {});

    shot('empty', _filtered, const SeeAllState(page: 1, more: false), (tester) async {
      expect(find.text('No titles match these filters'), findsOneWidget);
      expect(find.text('Try another year or genre.'), findsOneWidget);
      expect(find.text('Clear filters'), findsOneWidget);
    });

    shot('empty-unfiltered', _plain, const SeeAllState(page: 1, more: false), (tester) async {
      expect(find.text("There's nothing in this list."), findsOneWidget);
      expect(find.text('Clear filters'), findsNothing);
    });

    shot('error', _plain, const SeeAllState(failed: true), (tester) async {
      expect(find.text("Couldn't load Trending now"), findsOneWidget);
      expect(find.text("AniList didn't answer. Check your connection and try again."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    shot('error-page', _plain, SeeAllState(entries: _entries(3), page: 1, failed: true), (tester) async {
      expect(find.text("Couldn't load Trending now"), findsOneWidget);
      expect(find.text('Glass Harbor'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    shot('end', _filtered, SeeAllState(entries: _entries(5), page: 2, more: false), (tester) async {
      expect(find.text('End of the list · 5 titles'), findsOneWidget);
    });
  }
}

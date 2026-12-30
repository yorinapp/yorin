// iPhone feedback, 17 Dec: the title page's pull to refresh, the "Usually updates" line and the glass bar.
import 'dart:async';


import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/glass.dart';
import 'package:yorin/design/widgets/refresh_control.dart';
import 'package:yorin/features/details/details_rows.dart';

Widget _themed(Widget child, {bool dark = false}) {
  final palette = AppTheme.tachiyomi.palette(dark: dark);
  return ProviderScope(
    child: YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: dark),
        home: MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: CupertinoPageScaffold(child: child),
        ),
      ),
    ),
  );
}

void main() {
  group('Pull to refresh under the bars (iOS .refreshable)', () {
    const inset = 120.0;

    Widget page(Future<void> Function() onRefresh) => CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            YorinRefreshControl(topInset: inset, onRefresh: onRefresh),
            const SliverToBoxAdapter(child: SizedBox(height: 2000, child: Text('Header'))),
          ],
        );

    testWidgets('the spinner fills in below the bars while pulling, then refreshes', (tester) async {
      var refreshed = 0;
      final done = Completer<void>();
      await tester.pumpWidget(_themed(page(() {
        refreshed++;
        return done.future;
      })));
      expect(find.byType(CupertinoActivityIndicator), findsNothing);

      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      final spinner = find.byType(CupertinoActivityIndicator);
      expect(spinner, findsOneWidget);
      // Partly drawn while pulling, and below the bars, not behind them.
      expect(tester.widget<CupertinoActivityIndicator>(spinner).progress, inExclusiveRange(0, 1));
      expect(tester.getTopLeft(spinner).dy, greaterThanOrEqualTo(inset));
      expect(refreshed, 0);

      await gesture.moveBy(const Offset(0, 160));
      await tester.pump();
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(refreshed, 1);
      // Spinning, held under the bars while the refresh runs.
      expect(tester.widget<CupertinoActivityIndicator>(spinner).progress, 1);
      expect(tester.getTopLeft(spinner).dy, greaterThanOrEqualTo(inset));

      done.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
    });

    test('the spinner centres in a small gap, then stays a margin under the bar', () {
      expect(YorinRefreshControl.spinnerTop(10), 0);
      expect(YorinRefreshControl.spinnerTop(40), 6);
      expect(YorinRefreshControl.spinnerTop(200), YorinRefreshControl.margin);
    });
  });

  group('"Usually updates" (ReleaseRhythmRow)', () {
    testWidgets('is a 40-point list row with the label centred, clear of the row above', (tester) async {
      final now = DateTime.now();
      final chapters = [
        for (var i = 0; i < 8; i++)
          ChapterRecord(
            mangaId: 1,
            url: '/c$i',
            name: 'Chapter $i',
            dateUpload: now.subtract(Duration(days: 7 * i + 1)).millisecondsSinceEpoch,
          ),
      ];
      const manga = MangaRecord(id: 1, source: 1, url: '/m', title: 'Moon', status: 1);
      await tester.pumpWidget(_themed(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(key: Key('above'), height: 100),
          ReleaseRhythmRow(manga: manga, chapters: chapters),
        ],
      )));
      final row = find.byType(ReleaseRhythmRow);
      final label = find.descendant(of: row, matching: find.byType(Text));
      expect(label, findsOneWidget);
      expect(tester.getSize(row).height, greaterThanOrEqualTo(FootnoteRows.minRowHeight));
      final above = tester.getBottomLeft(find.byKey(const Key('above'))).dy;
      expect(tester.getTopLeft(label).dy - above, greaterThanOrEqualTo(6));
    });
  });

  group('Toolbar glass (the title bar strip, the bar buttons)', () {
    testWidgets('has a specular rim and a clear wash; thick glass keeps its hairline', (tester) async {
      await tester.pumpWidget(_themed(
        const Column(children: [
          LiquidGlass(key: Key('toolbar'), child: SizedBox(width: 200, height: 52)),
          LiquidGlass(key: Key('menu'), blurSigma: GlassTokens.menuBlurSigma, child: SizedBox(width: 200, height: 52)),
        ]),
        dark: true,
      ));
      CustomPaint? rim(String key) => tester
          .widgetList<CustomPaint>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(CustomPaint)))
          .where((p) => p.foregroundPainter != null)
          .firstOrNull;
      expect(rim('toolbar'), isNotNull);
      expect(rim('menu'), isNull);
      // A light wash that keeps the backdrop's hue, not a heavy grey.
      expect(GlassTokens.fill(dark: true).a, lessThan(0.4));
    });
  });
}

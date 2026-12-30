import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/theme.dart';
import 'package:yorin/design/tokens.dart';
import 'package:yorin/design/widgets/detent_sheet.dart';
import 'package:yorin/design/widgets/page_sheet.dart';
import 'package:yorin/design/widgets/sheet_insets.dart';
import 'package:yorin/design/widgets/yorin_nav_bar.dart';
import 'package:yorin/features/sources/sheet_frame.dart';
import 'package:yorin/features/tracking/tracking_widgets.dart';

/// iOS 26 sheets put their toolbar's buttons 16 points below the sheet's top edge (the title's centre about 37-38
/// points down), whatever presents them (`design-reference/ios-sim/browse-add-light.png`,
/// `lib-display-sheet-light.png`), and close with a downward swipe.
Future<BuildContext> _host(WidgetTester tester) async {
  late BuildContext host;
  final palette = AppTheme.tachiyomi.palette(dark: false);
  await tester.pumpWidget(
    YorinTheme(
      palette: palette,
      dark: false,
      child: CupertinoApp(
        theme: cupertinoTheme(palette, dark: false),
        // A phone's status bar: the sheet must not keep it as its own top inset.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 59, bottom: 34)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            host = context;
            return const CupertinoPageScaffold(child: SizedBox.expand());
          },
        ),
      ),
    ),
  );
  return host;
}

Widget _page() => CupertinoPageScaffold(
  navigationBar: YorinNavigationBar(
    automaticallyImplyLeading: false,
    middle: const Text('Sheet title'),
    trailing: CupertinoButton(onPressed: () {}, child: const Text('Done')),
  ),
  child: const SizedBox.expand(),
);

/// The title's centre below the top of the sheet's page.
double _titleCentre(WidgetTester tester) =>
    tester.getCenter(find.text('Sheet title')).dy - tester.getTopLeft(find.byType(CupertinoPageScaffold).last).dy;

void main() {
  testWidgets('a detent sheet gives its bar the sheet toolbar inset, not zero', (tester) async {
    final host = await _host(tester);
    unawaited(showDetentSheet<void>(host, builder: (_) => _page()));
    await tester.pumpAndSettle();
    expect(_titleCentre(tester), closeTo(SheetInsets.barTop + NavBarMetrics.button / 2, 1));
    expect(DetentSheetMetrics.radius, SheetInsets.radius);
  });

  testWidgets('a page sheet gives its bar the sheet toolbar inset and iOS 26 corners', (tester) async {
    final host = await _host(tester);
    unawaited(showPageSheet<void>(host, (_) => _page()));
    await tester.pumpAndSettle();
    expect(_titleCentre(tester), closeTo(SheetInsets.barTop + NavBarMetrics.button / 2, 1));
    expect(pageSheetRoute<void>((_) => const SizedBox()), isA<PageSheetRoute<void>>());
    final clip = tester.widget<ClipRSuperellipse>(
      find.ancestor(of: find.text('Sheet title'), matching: find.byType(ClipRSuperellipse)).last,
    );
    expect(clip.borderRadius, const BorderRadius.vertical(top: Radius.circular(SheetInsets.radius)));
  });

  testWidgets('the shared sheet toolbar sits 16 points down and in, the title centred', (tester) async {
    final host = await _host(tester);
    unawaited(
      showTrackerSheet<void>(
        host,
        (_) => Column(
          children: [
            TrackerSheetBar(
              title: 'Tracking',
              leading: TrackerTextButton('Cancel', () {}),
              trailing: TrackerTextButton('A long confirm label', () {}),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(SheetToolbar));
    expect(bar.height, SheetToolbar.height);
    final cancel = tester.getRect(find.ancestor(of: find.text('Cancel'), matching: find.byType(SizedBox)).first);
    expect(cancel.top - bar.top, closeTo(SheetInsets.barTop, 0.5));
    expect(cancel.left - bar.left, closeTo(NavBarMetrics.edge, 0.5));
    // The trailing label is not clipped to a fixed slot.
    expect(find.text('A long confirm label'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sources sheet closes with a downward swipe on its bar', (tester) async {
    final host = await _host(tester);
    unawaited(showSourcesSheet<void>(host, title: 'Add', builder: (_) => ListView(children: const [Text('Row')])));
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsOneWidget);
    // A short drag springs back.
    await tester.drag(find.text('Add'), const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsOneWidget);
    await tester.fling(find.text('Add'), const Offset(0, 300), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Add'), findsNothing);
  });

  testWidgets('a tracker page sheet closes with a downward swipe from its list at the top', (tester) async {
    final host = await _host(tester);
    unawaited(
      showTrackerSheet<void>(
        host,
        (_) => ListView(children: [for (var i = 0; i < 40; i++) SizedBox(height: 44, child: Text('Row $i'))]),
      ),
    );
    await tester.pumpAndSettle();
    await tester.fling(find.text('Row 2'), const Offset(0, 400), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Row 2'), findsNothing);
  });
}

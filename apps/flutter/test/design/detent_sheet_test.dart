import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/widgets/detent_sheet.dart';

/// `.presentationDetents([.medium, .large])`: opens at medium floating inset, drags to large and down to close;
/// with background interaction up through medium the page behind takes taps at medium.
void main() {
  test('the detents and how far between them a size is', () {
    expect(DetentSheetMetrics.large(800, 50), closeTo((800 - 60) / 800, 1e-9));
    expect(DetentSheetMetrics.progress(0.5, 0.9), 0);
    expect(DetentSheetMetrics.progress(0.9, 0.9), 1);
    expect(DetentSheetMetrics.progress(0.7, 0.9), closeTo(0.5, 1e-9));
  });

  Future<(BuildContext, List<String>)> pumpHost(WidgetTester tester) async {
    late BuildContext host;
    final taps = <String>[];
    await tester.pumpWidget(CupertinoApp(
      home: Builder(builder: (context) {
        host = context;
        return CupertinoPageScaffold(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 80),
              child: CupertinoButton(onPressed: () => taps.add('behind'), child: const Text('Behind')),
            ),
          ),
        );
      }),
    ));
    return (host, taps);
  }

  Widget content() => ListView(children: [for (var i = 0; i < 40; i++) SizedBox(height: 44, child: Text('Row $i'))]);

  testWidgets('opens at medium, floating inset, and the page behind stays interactive', (tester) async {
    final (host, taps) = await pumpHost(tester);
    unawaited(showDetentSheet<void>(host, backgroundInteraction: true, builder: (_) => content()));
    await tester.pumpAndSettle();
    final screen = tester.getSize(find.byType(CupertinoApp));
    final sheet = tester.getRect(find.byType(ListView));
    expect(sheet.top, closeTo(screen.height * DetentSheetMetrics.medium, 1));
    expect(sheet.left, closeTo(DetentSheetMetrics.inset, 0.5));
    expect(sheet.bottom, closeTo(screen.height - DetentSheetMetrics.inset, 0.5));

    await tester.tap(find.text('Behind'));
    expect(taps, ['behind']);
    expect(find.text('Row 0'), findsOneWidget);
  });

  testWidgets('dragged up it rests at large, edge to edge; dragged down from medium it closes', (tester) async {
    final (host, _) = await pumpHost(tester);
    unawaited(showDetentSheet<void>(host, builder: (_) => content()));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Row 1'), const Offset(0, -300), 1500);
    await tester.pumpAndSettle();
    final screen = tester.getSize(find.byType(CupertinoApp));
    final large = tester.getRect(find.byType(ListView));
    expect(large.left, 0);
    expect(large.bottom, screen.height);
    expect(large.top, lessThan(screen.height * 0.2));

    await tester.fling(find.text('Row 1'), const Offset(0, 250), 1500);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ListView)).top, closeTo(screen.height * DetentSheetMetrics.medium, 1));
    await tester.fling(find.text('Row 1'), const Offset(0, 400), 2000);
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsNothing);
  });
}

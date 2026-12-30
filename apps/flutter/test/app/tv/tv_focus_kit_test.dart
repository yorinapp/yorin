import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/tv/tv.dart';

/// A TV-sized surface (960 × 540, Android TV's logical size) with the D-pad shortcuts, and an outer action that
/// records arrows leaving the widget under test.
Future<List<TraversalDirection>> pumpTv(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final escaped = <TraversalDirection>[];
  await tester.pumpWidget(
    CupertinoApp(
      home: TvShortcuts(
        child: Actions(
          actions: {
            DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
              onInvoke: (intent) => escaped.add(intent.direction),
            ),
          },
          child: child,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return escaped;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

/// The label of the focused card.
String? focusedLabel() =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvFocusable>()?.semanticLabel;

Future<void> focusCard(WidgetTester tester, String label) async {
  Focus.of(tester.element(find.text(label))).requestFocus();
  await tester.pumpAndSettle();
}

Widget card(String label, {VoidCallback? onSelect}) => TvFocusable(
      semanticLabel: label,
      onSelect: onSelect,
      child: ColoredBox(color: const Color(0xFF333333), child: Center(child: Text(label))),
    );

void main() {
  testWidgets('TvFocusable lifts to 1.06 on focus and selects with the centre button', (tester) async {
    var selected = 0;
    await pumpTv(tester, Center(child: SizedBox(width: 150, height: 225, child: card('a', onSelect: () => selected++))));
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);

    await focusCard(tester, 'a');
    expect(focusedLabel(), 'a');
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.06);

    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.enter);
    expect(selected, 2);
  });

  testWidgets('TvGrid moves by cell, lands on a short last row, and hands edges up', (tester) async {
    final escaped = await pumpTv(
      tester,
      TvGrid(itemCount: 12, columns: 5, itemBuilder: (context, i) => card('g$i')),
    );
    await focusCard(tester, 'g0');
    expect(focusedLabel(), 'g0');

    await press(tester, LogicalKeyboardKey.arrowRight, 2);
    expect(focusedLabel(), 'g2');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), 'g7');
    await press(tester, LogicalKeyboardKey.arrowDown); // the last row holds g10 and g11 only
    expect(focusedLabel(), 'g11');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedLabel(), 'g11');
    expect(escaped, [TraversalDirection.down]);

    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft); // g10 is the first column: Left leaves the grid
    expect(focusedLabel(), 'g10');
    expect(escaped, [TraversalDirection.down, TraversalDirection.left]);

    await press(tester, LogicalKeyboardKey.arrowUp, 2);
    expect(focusedLabel(), 'g0');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(escaped.last, TraversalDirection.up);
  });

  testWidgets('TvRow walks past the screen edge, scrolling cards in, and hands Left at the start up', (tester) async {
    final escaped = await pumpTv(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: TvRow(
          itemCount: 30,
          itemWidth: 150,
          height: 280,
          itemBuilder: (context, i) => card('r$i'),
        ),
      ),
    );
    await focusCard(tester, 'r0');
    expect(focusedLabel(), 'r0');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(escaped, [TraversalDirection.left]);

    await press(tester, LogicalKeyboardKey.arrowRight, 12);
    expect(focusedLabel(), 'r12');
    final list = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(list.position.pixels, greaterThan(0));
    // The focused card is fully on screen.
    final rect = tester.getRect(find.text('r12'));
    expect(rect.right, lessThanOrEqualTo(960));

    await press(tester, LogicalKeyboardKey.arrowRight, 40);
    expect(focusedLabel(), 'r29');
    expect(escaped.last, TraversalDirection.right);
  });

  test('Back walks out one level at a time', () {
    expect(tvBackStep(pageCanPop: true, inMenu: false, atHome: false), TvBackStep.popPage);
    expect(tvBackStep(pageCanPop: false, inMenu: false, atHome: true), TvBackStep.toMenu);
    expect(tvBackStep(pageCanPop: false, inMenu: true, atHome: false), TvBackStep.toHome);
    expect(tvBackStep(pageCanPop: false, inMenu: true, atHome: true), TvBackStep.exit);
  });

  testWidgets('TvLayout scales tvOS points to the screen', (tester) async {
    late TvLayout layout;
    await pumpTv(tester, Builder(builder: (context) {
      layout = TvLayout.of(context);
      return const SizedBox();
    }));
    expect(layout.scale, 0.5);
    expect(layout.safeArea, const EdgeInsets.symmetric(horizontal: 40, vertical: 30));
    expect(layout.contentInset, 68);
  });
}
